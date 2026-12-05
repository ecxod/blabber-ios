import Foundation

@main
struct AttachmentPreviewTests {
    static func main() throws {
        precondition(AttachmentMediaKind.detect(mimeType: "IMAGE/HEIC; charset=binary", filename: "upload") == .image);
        precondition(AttachmentMediaKind.detect(mimeType: "application/octet-stream", filename: "clip.MOV") == .video);
        precondition(AttachmentMediaKind.detect(mimeType: nil, filename: "voice.m4a") == .audio);
        precondition(AttachmentMediaKind.detect(mimeType: "audio/ogg", filename: "download") == .audio);
        precondition(AttachmentMediaKind.detect(mimeType: nil, filename: "report.pdf") == .file);
        let folder = URL(fileURLWithPath: "Tests/fixtures/chat-media");
        let photoURL = folder.appendingPathComponent("rotated-photo.jpg");
        guard let photo = AttachmentPreviewLoader.generate(url: photoURL, kind: .image)?.image else {
            fatalError("Photo preview missing");
        };
        precondition(photo.height > photo.width, "Honor EXIF orientation");
        precondition(photo.width <= 1024 && photo.height <= 1024, "Bound decoded thumbnail memory");
        guard let video = AttachmentPreviewLoader.generate(url: folder.appendingPathComponent("test-video.mp4"), kind: .video), let frame = video.image else {
            fatalError("Video standstill frame missing");
        };
        precondition(frame.width > 0 && frame.height > 0);
        precondition((video.duration ?? 0) > 1);
        for name in ["quiet-loud.wav", "quiet-loud.m4a"] {
            guard let audio = AttachmentPreviewLoader.generate(url: folder.appendingPathComponent(name), kind: .audio) else {
                fatalError("Audio preview missing: \(name)");
            };
            precondition(audio.waveform.count == 48);
            precondition(abs((audio.duration ?? 0) - 1) < 0.15);
            precondition(audio.waveform.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 });
            let quiet = audio.waveform[4..<18].reduce(0, +) / 14;
            let loud = audio.waveform[28..<42].reduce(0, +) / 14;
            precondition(quiet < loud * 0.6, "Waveform must reflect the actual quiet/loud signal, not decoration: \(name)");
        }
        precondition(AttachmentPreviewLoader.generate(url: URL(string: "https://example.invalid/photo.jpg")!, kind: .image) == nil);
        precondition(AttachmentPreviewLoader.generate(url: photoURL, kind: .image, isCancelled: { true }) == nil);
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);
        try Data("broken media".utf8).write(to: broken);
        defer { try? FileManager.default.removeItem(at: broken) };
        for kind in [AttachmentMediaKind.image, .video, .audio] {
            precondition(AttachmentPreviewLoader.generate(url: broken, kind: kind) == nil, "Malformed media must fail safely");
        }
        print("Attachment previews passed: rotated/downsampled photo, real H.264 frame, PCM/AAC waveform signal, local-only reads, cancellation and corrupt input");
    }
}
