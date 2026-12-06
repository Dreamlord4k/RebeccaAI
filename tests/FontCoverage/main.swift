import CoreText
import Foundation

private let fonts: [(family: String, file: String)] = [
    ("Russo One", "RussoOne-Regular.ttf"),
    ("Rubik", "Rubik[wght].ttf"),
    ("Rubik Mono One", "RubikMonoOne-Regular.ttf"),
    ("Golos Text", "GolosText[wght].ttf"),
    ("JetBrains Mono", "JetBrainsMono[wght].ttf"),
]

private let sample = "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ"
    + "абвгдеёжзийклмнопрстуфхцчшщъыьэюя"
    + "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
    + "0123456789№—°«»…–%+/,.:;()[]{}@#?&=https"

private func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
    exit(1)
}

private func fontDirectory() -> URL {
    if let path = ProcessInfo.processInfo.environment["REBECCAI_FONT_DIR"], !path.isEmpty {
        return URL(fileURLWithPath: path, isDirectory: true)
    }
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let local = root.appendingPathComponent("resources/fonts", isDirectory: true)
    if FileManager.default.fileExists(atPath: local.path) { return local }
    let source = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("resources/fonts", isDirectory: true)
    return source
}

let directory = fontDirectory()
var utf16 = Array(sample.utf16)
for item in fonts {
    let url = directory.appendingPathComponent(item.file)
    guard FileManager.default.fileExists(atPath: url.path) else { fail("missing \(url.path)") }
    var error: Unmanaged<CFError>?
    _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
    guard let list = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
          let descriptor = list.first else { fail("cannot read \(item.file)") }
    let font = CTFontCreateWithFontDescriptor(descriptor, 16, nil)
    let family = CTFontCopyFamilyName(font) as String
    guard family == item.family else { fail("\(item.file) family is \(family), expected \(item.family)") }
    var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
    let covered = CTFontGetGlyphsForCharacters(font, &utf16, &glyphs, utf16.count)
    let missing = zip(utf16, glyphs).filter { $0.1 == 0 }.map { String(format: "U+%04X", $0.0) }
    guard covered, missing.isEmpty else {
        fail("\(item.family) missing \(missing.joined(separator: ", "))")
    }
    print("PASS: \(item.family) covers Russian, punctuation and URL characters without fallback")
}
print("PASS: 5 bundled fonts verified with CoreText")

let displayURL = directory.appendingPathComponent("Cyberpunk_RUS_BY_LYAJKA.ttf")
guard let displayList = CTFontManagerCreateFontDescriptorsFromURL(displayURL as CFURL) as? [CTFontDescriptor],
      let displayDescriptor = displayList.first else { fail("cannot read Cyberpunk display font") }
let displayFont = CTFontCreateWithFontDescriptor(displayDescriptor, 18, nil)
guard CTFontCopyFamilyName(displayFont) as String == "Cyberpunk" else { fail("unexpected Cyberpunk family") }
var displayCharacters = Array("Центр управления АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдеёжзийклмнопрстуфхцчшщъыьэюя0123456789".utf16)
var displayGlyphs = [CGGlyph](repeating: 0, count: displayCharacters.count)
guard CTFontGetGlyphsForCharacters(displayFont, &displayCharacters, &displayGlyphs, displayCharacters.count),
      !displayGlyphs.contains(0) else { fail("Cyberpunk display glyphs missing") }
print("PASS: Cyberpunk fixed heading, Cyrillic and digits without fallback")
