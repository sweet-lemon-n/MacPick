import SwiftUI
import AppKit
import MacPickCore

enum Palette {
    /// One ink color does all the emphasis. No brand teal, no ornamental hues.
    static let ink = Color(nsColor: .labelColor)
    static let onInk = Color(nsColor: .windowBackgroundColor)
    static let accent = ink
    static let accentDeep = Color(nsColor: .secondaryLabelColor)
    static let warm = Color(nsColor: .secondaryLabelColor)
    static let indigo = Color(nsColor: .secondaryLabelColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let subtle = Color(nsColor: .tertiaryLabelColor)
    static let hairline = Color(nsColor: .separatorColor)
    static let page = Color(nsColor: .windowBackgroundColor)
    static let sidebar = Color(nsColor: .underPageBackgroundColor)
}

struct SoftButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(prominent ? Palette.onInk : Color.primary)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        prominent
                            ? Palette.ink.opacity(configuration.isPressed ? 0.78 : 1)
                            : Color.primary.opacity(configuration.isPressed ? 0.1 : 0.055)
                    )
            )
            .contentShape(Rectangle())
    }
}

extension Int64 {
    var byteString: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

extension Date {
    var relativeString: String {
        if abs(timeIntervalSinceNow) < 60 { return "刚刚" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        return formatter.localizedString(for: self, relativeTo: Date())
    }

    var shortString: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "yyyy/M/d HH:mm"
        return formatter.string(from: self)
    }
}

func fileSymbol(for entry: ArchiveEntry) -> String {
    if entry.isDirectory { return "folder" }
    switch entry.fileExtension {
    case "png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "svg", "psd":
        return "photo"
    case "mov", "mp4", "m4v", "avi", "mkv", "webm":
        return "play.rectangle"
    case "mp3", "wav", "flac", "aac", "m4a":
        return "waveform"
    case "pdf":
        return "doc.richtext"
    case "txt", "md", "rtf", "doc", "docx", "pages":
        return "doc.text"
    case "xls", "xlsx", "csv", "numbers":
        return "tablecells"
    case "zip", "7z", "rar", "tar", "gz", "bz2", "xz", "zst":
        return "archivebox"
    case "app":
        return "app"
    case "swift", "js", "ts", "py", "sh", "json", "html", "css":
        return "chevron.left.forwardslash.chevron.right"
    default:
        return "doc"
    }
}
