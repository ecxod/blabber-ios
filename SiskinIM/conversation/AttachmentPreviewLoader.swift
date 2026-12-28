import Foundation
import AVFoundation
import ImageIO
import CoreGraphics

/// Decode downloaded/decrypted files locally, without fetching a link preview.
final class AttachmentPreviewLoader {
    static let shared = AttachmentPreviewLoader();
    final class Preview: NSObject {
        let image: CGImage?;
        let waveform: [Float];
        let duration: TimeInterval?;
        init(image: CGImage? = nil, waveform: [Float] = [], duration: TimeInterval? = nil) {
            self.image = image;
            self.waveform = waveform;
            self.duration = duration;
        }
        var cost: Int { (image.map { $0.bytesPerRow * $0.height } ?? 0) + waveform.count * 4 }
    }
    private let cache = NSCache<NSString, Preview>();
    private let pendingLock = NSLock()
    private var pending: [String: [(Operation, (Preview?) -> Void)]] = [:]
    private let queue: OperationQueue = {
        let queue = OperationQueue();
        queue.name = "Blabber local media previews";
        queue.maxConcurrentOperationCount = 2;
        queue.qualityOfService = .utility;
        return queue;
    }();
    private init() {
        cache.totalCostLimit = 32 * 1024 * 1024;
        cache.countLimit = 128;
    }

    @discardableResult
    func load(url: URL, kind: AttachmentMediaKind, completion: @escaping (Preview?) -> Void) -> Operation {
        let request = BlockOperation()
        guard url.isFileURL else {
            DispatchQueue.main.async { if !request.isCancelled { completion(nil) } }
            return request
        }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let key = "\(url.path)|\(values?.fileSize ?? -1)|\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)|\(kind)"
        pendingLock.lock()
        if let preview = cache.object(forKey: key as NSString) {
            pendingLock.unlock()
            DispatchQueue.main.async { if !request.isCancelled { completion(preview) } }
            return request
        }
        if pending[key] != nil {
            pending[key]!.append((request, completion))
            pendingLock.unlock()
            return request
        }
        pending[key] = [(request, completion)]
        pendingLock.unlock()
        // Composer, original attachment and reply bubble may all request the
        // same file at once. Decode it once and cancel each subscriber separately.
        queue.addOperation {
            let preview = Self.generate(url: url, kind: kind, isCancelled: {
                self.pendingLock.lock(); defer { self.pendingLock.unlock() }
                return self.pending[key]?.allSatisfy { $0.0.isCancelled } ?? true
            })
            self.pendingLock.lock()
            if let preview = preview { self.cache.setObject(preview, forKey: key as NSString, cost: preview.cost) }
            let subscribers = self.pending.removeValue(forKey: key) ?? []
            self.pendingLock.unlock()
            DispatchQueue.main.async {
                for (request, completion) in subscribers where !request.isCancelled { completion(preview) }
            }
        }
        return request
    }

    static func generate(url: URL, kind: AttachmentMediaKind, isCancelled: () -> Bool = { false }) -> Preview? {
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path), !isCancelled() else { return nil };
        switch kind {
        case .image:
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1024,
                    kCGImageSourceShouldCacheImmediately: true
                  ] as CFDictionary) else { return nil };
            return Preview(image: image);
        case .video:
            let asset = AVURLAsset(url: url);
            let duration = finiteDuration(asset.duration);
            let generator = AVAssetImageGenerator(asset: asset);
            generator.appliesPreferredTrackTransform = true;
            generator.maximumSize = CGSize(width: 1024, height: 1024);
            let position = CMTime(seconds: min((duration ?? 0) / 10, 0.5), preferredTimescale: 600);
            let image = (try? generator.copyCGImage(at: position, actualTime: nil))
                ?? (try? generator.copyCGImage(at: .zero, actualTime: nil));
            guard !isCancelled(), let image = image else { return nil };
            return Preview(image: image, duration: duration);
        case .audio:
            return audioPreview(url: url, isCancelled: isCancelled);
        case .file:
            return nil;
        }
    }

    private static func finiteDuration(_ time: CMTime) -> TimeInterval? {
        let value = CMTimeGetSeconds(time);
        return value.isFinite && value > 0 ? value : nil;
    }

    private static func audioPreview(url: URL, isCancelled: () -> Bool) -> Preview? {
        let asset = AVURLAsset(url: url);
        guard let duration = finiteDuration(asset.duration),
              let track = asset.tracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil };
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]);
        output.alwaysCopiesSampleData = false;
        guard reader.canAdd(output) else { return nil };
        reader.add(output);
        // Cold media-service startup can stall a background reader on current
        // Simulator runtimes. Only startup uses the main queue; PCM decoding
        // and waveform analysis remain on the bounded worker queue.
        let started = Thread.isMainThread ? reader.startReading() : DispatchQueue.main.sync { reader.startReading() }
        guard started else { return nil };
        let bins = 48;
        var squares = [Double](repeating: 0, count: bins);
        var counts = [Int](repeating: 0, count: bins);
        while let buffer = output.copyNextSampleBuffer() {
            if isCancelled() { reader.cancelReading(); return nil };
            guard let block = CMSampleBufferGetDataBuffer(buffer),
                  let format = CMSampleBufferGetFormatDescription(buffer),
                  let description = CMAudioFormatDescriptionGetStreamBasicDescription(format) else { continue };
            let channels = max(1, Int(description.pointee.mChannelsPerFrame));
            let rate = description.pointee.mSampleRate;
            guard rate > 0 else { continue };
            let bytes = CMBlockBufferGetDataLength(block);
            guard bytes > 0, bytes <= 8 * 1024 * 1024, bytes % MemoryLayout<Float>.size == 0 else { continue };
            var samples = [Float](repeating: 0, count: bytes / MemoryLayout<Float>.size);
            let status = samples.withUnsafeMutableBufferPointer { destination in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: UnsafeMutableRawPointer(destination.baseAddress!));
            };
            guard status == kCMBlockBufferNoErr else { continue };
            let timestamp = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(buffer));
            guard timestamp.isFinite else { continue };
            for (index, sample) in samples.enumerated() where sample.isFinite {
                let time = max(0, timestamp + Double(index / channels) / rate);
                let bucket = min(bins - 1, Int(min(1, time / duration) * Double(bins)));
                let value = Double(max(-1, min(1, sample)));
                squares[bucket] += value * value;
                counts[bucket] += 1;
            }
        }
        guard reader.status == .completed, !isCancelled() else { return nil };
        let rms = zip(squares, counts).map { $0.1 > 0 ? sqrt($0.0 / Double($0.1)) : 0 };
        let maximum = max(rms.max() ?? 0, 0.0001);
        return Preview(waveform: rms.map { Float(max(0.04, sqrt($0 / maximum))) }, duration: duration);
    }
}
