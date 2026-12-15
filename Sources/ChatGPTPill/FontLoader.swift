import AppKit
import CoreText

enum FontLoader {
    static func registerBundledFonts() {
        guard let resourceURL = Bundle.main.resourceURL else { return }
        let fontsURL = resourceURL.appendingPathComponent("Fonts", isDirectory: true)

        guard let files = try? FileManager.default.contentsOfDirectory(
            at: fontsURL,
            includingPropertiesForKeys: nil
        ) else { return }

        for fontURL in files where fontURL.pathExtension.lowercased() == "ttf" {
            var error: Unmanaged<CFError>?
            CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, &error)
        }
    }
}

enum PillAssets {
    static func url(_ relativePath: String) -> URL? {
        #if PILL_CHECKS
        let root = URL(fileURLWithPath: "Resources", isDirectory: true)
        #else
        guard let root = Bundle.main.resourceURL else { return nil }
        #endif
        let url = root.appendingPathComponent(relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

enum PillTypography {
    static let size: CGFloat = 20
    static func inter(bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "Inter-Bold" : "Inter-Regular", size: size)
            ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }
}
