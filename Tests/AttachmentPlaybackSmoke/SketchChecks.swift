import UIKit
import PencilKit

enum SketchChecks {
    static func run() throws {
        func check(_ value: Bool, _ message: String) throws {
            if !value { throw NSError(domain: "SketchChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        }
        try check(SketchViewController.image(drawing: PKDrawing()) == nil, "An empty canvas must not send an empty attachment")
        if #available(iOS 14.0, *) {
            let points = [CGPoint(x: 10, y: 10), CGPoint(x: 4000, y: 1000)].enumerated().map { index, point in
                PKStrokePoint(location: point, timeOffset: Double(index), size: CGSize(width: 8, height: 8), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 0))
            let drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path)])
            guard let image = SketchViewController.image(drawing: drawing), let data = image.pngData(), let restored = UIImage(data: data), let cg = restored.cgImage else {
                throw NSError(domain: "SketchChecks", code: 2, userInfo: [NSLocalizedDescriptionKey: "PencilKit sketch must export as a readable PNG"])
            }
            try check(cg.width <= 2048 && cg.height <= 2048 && cg.width > 0 && cg.height > 0, "Bound the image dimensions for large drawings")
            let pixel = CGColorSpaceCreateDeviceRGB()
            var bytes = [UInt8](repeating: 0, count: 4)
            let sampled = bytes.withUnsafeMutableBytes { raw -> Bool in
                guard let context = CGContext(data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: pixel, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                guard let corner = cg.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)) else { return false }
                context.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                return true
            }
            try check(sampled && bytes[0] > 240 && bytes[1] > 240 && bytes[2] > 240 && bytes[3] == 255, "Exported drawing margin must be white")
        }
        let controller = SketchViewController()
        controller.loadViewIfNeeded()
        try check(!controller.navigationItem.rightBarButtonItem!.isEnabled, "Disable Send until a sketch exists")
        if #available(iOS 14.0, *) { try check(controller.canvas.drawingPolicy == .anyInput, "Allow finger drawing without an Apple Pencil") }
        print("PencilKit sketch passed: empty canvas, bounded PNG, opaque white background, finger input and Send state")
    }
}
