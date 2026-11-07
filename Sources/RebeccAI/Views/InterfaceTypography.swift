import AppKit
import CoreText
import SwiftUI

enum InterfaceTypographyVariant: String, CaseIterable, Identifiable {
    case a, b
    var id: String { rawValue }
    var title: String {
        switch self {
        case .a: "Вариант A · Russo One"
        case .b: "Вариант B · Rubik Mono One"
        }
    }
    var shortTitle: String {
        switch self {
        case .a: "A · Russo One"
        case .b: "B · Rubik Mono One"
        }
    }
    var headerFamily: String {
        switch self {
        case .a: "Russo One"
        case .b: "Rubik Mono One"
        }
    }
}

enum InterfaceTypeScale {
    static let chat: CGFloat = 16
    static let input: CGFloat = 16
    static let heading: CGFloat = 18
    static let subheading: CGFloat = 16
    static let service: CGFloat = 13
    static let label: CGFloat = 14
}

/// App-local fonts. The Rubik variable file is instantiated at 400 for body
/// text; headers use the static Russo One or Rubik Mono One files. Missing
/// files are reported instead of silently presenting a system fallback.
@MainActor
final class InterfaceTypography {
    static let shared = InterfaceTypography()
    static let selectedVariant: InterfaceTypographyVariant = .b
    private(set) var loadErrors: [String] = []
    private var bodyDescriptor: CTFontDescriptor?
    private var displayDescriptor: CTFontDescriptor?
    private var headerDescriptors: [InterfaceTypographyVariant: CTFontDescriptor] = [:]

    var isReady: Bool {
        bodyDescriptor != nil && InterfaceTypographyVariant.allCases.allSatisfy { headerDescriptors[$0] != nil }
    }

    private init() {
        guard let directory = Self.fontDirectory() else {
            loadErrors = ["Каталог шрифтов не найден."]
            return
        }
        let files: [String: String] = [
            "Rubik": "Rubik[wght].ttf",
            "Russo One": "RussoOne-Regular.ttf",
            "Rubik Mono One": "RubikMonoOne-Regular.ttf",
            "Cyberpunk": "Cyberpunk_RUS_BY_LYAJKA.ttf",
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
        bodyDescriptor = descriptors["Rubik"].map { Self.weighted($0, weight: 400) }
        displayDescriptor = descriptors["Cyberpunk"]
        for variant in InterfaceTypographyVariant.allCases {
            headerDescriptors[variant] = descriptors[variant.headerFamily]
        }
        if bodyDescriptor == nil { loadErrors.append("Rubik Regular недоступен.") }
        for variant in InterfaceTypographyVariant.allCases where headerDescriptors[variant] == nil {
            loadErrors.append("\(variant.headerFamily) недоступен.")
        }
    }

    func header(_ size: CGFloat) -> Font {
        header(size, variant: Self.selectedVariant)
    }

    /// Reserved for fixed short labels whose glyph coverage is verified.
    func display(_ size: CGFloat) -> Font {
        guard let descriptor = displayDescriptor else { return header(size) }
        return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    }

    func header(_ size: CGFloat, variant: InterfaceTypographyVariant) -> Font {
        guard let descriptor = headerDescriptors[variant] else {
            return .system(size: size, weight: .bold)
        }
        return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    }

    func body(_ size: CGFloat, weight: CGFloat = 400) -> Font {
        guard let descriptor = bodyDescriptor else { return .system(size: size) }
        return Font(CTFontCreateWithFontDescriptor(Self.weighted(descriptor, weight: weight), size, nil))
    }

    func nsFont(_ size: CGFloat, weight: CGFloat = 400) -> NSFont {
        guard let descriptor = bodyDescriptor else { return .systemFont(ofSize: size) }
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
