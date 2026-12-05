import Foundation

enum AttachmentMediaKind {
    case image, video, audio, file

    static func detect(mimeType: String?, filename: String) -> AttachmentMediaKind {
        let mime = (mimeType ?? "").split(separator: ";").first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "";
        if mime.hasPrefix("image/") { return .image };
        if mime.hasPrefix("video/") { return .video };
        if mime.hasPrefix("audio/") { return .audio };
        let ext = URL(fileURLWithPath: filename).pathExtension.lowercased();
        if ["jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "tiff", "tif", "bmp", "avif", "dng"].contains(ext) { return .image };
        if ["mp4", "mov", "m4v", "webm", "mkv", "3gp", "avi", "mpeg", "mpg"].contains(ext) { return .video };
        if ["m4a", "aac", "mp3", "ogg", "oga", "opus", "wav", "aiff", "aif", "caf", "flac", "amr"].contains(ext) { return .audio };
        return .file;
    }
}
