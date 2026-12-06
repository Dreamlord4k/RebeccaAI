import AppKit
import CoreText
import SwiftUI

enum InterfaceTypeScale {
    static let chat: CGFloat = 15
    static let input: CGFloat = 15
    static let heading: CGFloat = 18
    static let subheading: CGFloat = 16
    static let service: CGFloat = 13
    static let label: CGFloat = 14
}

/// App-local v8 fonts with system fallbacks at the same point sizes.
@MainActor
final class InterfaceTypography {
    static let shared = InterfaceTypography()
    private(set) var loadErrors: [String] = []
    private var golosDescriptor: CTFontDescriptor?
    private var monoDescriptor: CTFontDescriptor?

    var isReady: Bool { golosDescriptor != nil && monoDescriptor != nil }

    private init() {
        guard let directory = Self.fontDirectory() else {
            loadErrors = ["Каталог шрифтов не найден."]
            return
        }
        let files: [String: String] = [
            "Golos Text": "GolosText[wght].ttf",
            "JetBrains Mono": "JetBrainsMono[wght].ttf",
        ]
        var descriptors: [String: CTFontDescriptor] = [:]
        for (family, file) in files {
            let url = directory.appendingPathComponent(file)
            guard FileManager.default.fileExists(atPath: url.path) else {
                loadErrors.append("Нет файла \(file).")
                continue
            }
            var error: Unmanaged<CFError>?
            _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
            guard let list = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
                  let descriptor = list.first else {
                loadErrors.append("Не удалось прочитать \(file).")
                continue
            }
            descriptors[family] = descriptor
        }
        golosDescriptor = descriptors["Golos Text"]
        monoDescriptor = descriptors["JetBrains Mono"]
    }

    func header(_ size: CGFloat) -> Font { mono(max(10, size), weight: 500) }

    func display(_ size: CGFloat) -> Font { header(size) }

    func body(_ size: CGFloat, weight: CGFloat = 400) -> Font {
        guard let descriptor = golosDescriptor else { return .system(size: size) }
        return Font(CTFontCreateWithFontDescriptor(Self.weighted(descriptor, weight: weight), size, nil))
    }

    func nsFont(_ size: CGFloat, weight: CGFloat = 400) -> NSFont {
        guard let descriptor = golosDescriptor else { return .systemFont(ofSize: size) }
        return CTFontCreateWithFontDescriptor(Self.weighted(descriptor, weight: weight), size, nil) as NSFont
    }

    func mono(_ size: CGFloat, weight: CGFloat = 400) -> Font {
        Font(monoNSFont(size, weight: weight))
    }

    func monoNSFont(_ size: CGFloat, weight: CGFloat = 400) -> NSFont {
        guard let descriptor = monoDescriptor else { return .monospacedSystemFont(ofSize: size, weight: .regular) }
        return CTFontCreateWithFontDescriptor(Self.weighted(descriptor, weight: weight), size, nil) as NSFont
    }

    private static func weighted(_ descriptor: CTFontDescriptor, weight: CGFloat) -> CTFontDescriptor {
        let variation: [NSNumber: NSNumber] = [NSNumber(value: 0x77676874): NSNumber(value: Double(weight))]
        return CTFontDescriptorCreateCopyWithAttributes(
            descriptor, [kCTFontVariationAttribute: variation] as CFDictionary
        )
    }

    private static func fontDirectory() -> URL? {
        if let path = ProcessInfo.processInfo.environment["REBECCAI_FONT_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        var candidates: [URL] = []
        if let resources = Bundle.main.resourceURL {
            candidates.append(resources.appendingPathComponent("fonts", isDirectory: true))
        }
        candidates.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/fonts", isDirectory: true))
        // Development fallback for `swift run` and compiled UI checks.
        candidates.append(URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("resources/fonts", isDirectory: true))
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
