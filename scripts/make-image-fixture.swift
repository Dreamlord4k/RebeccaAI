import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: make-image-fixture.swift OUTPUT.png TEXT\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1])
let text = CommandLine.arguments[2]
let size = NSSize(width: 900, height: 320)
let image = NSImage(size: size)
image.lockFocus()
NSColor.white.setFill()
NSRect(origin: .zero, size: size).fill()
NSColor(calibratedRed: 0.05, green: 0.75, blue: 0.65, alpha: 1).setFill()
NSRect(x: 24, y: 24, width: 16, height: size.height - 48).fill()
let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 92, weight: .bold),
    .foregroundColor: NSColor.black,
    .paragraphStyle: paragraph,
]
let string = NSAttributedString(string: text, attributes: attributes)
let bounds = string.boundingRect(with: NSSize(width: size.width - 80, height: 200), options: [.usesLineFragmentOrigin])
string.draw(in: NSRect(x: 40, y: (size.height - bounds.height) / 2, width: size.width - 80, height: bounds.height))
image.unlockFocus()
guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
      let data = bitmap.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("could not encode PNG\n".utf8))
    exit(1)
}
do {
    try data.write(to: output, options: .atomic)
    print("PASS: wrote \(data.count) bytes to \(output.path)")
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
