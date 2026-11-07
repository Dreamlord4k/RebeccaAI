import AppKit
import Foundation
import SwiftMath

let examples: [(String, String)] = [
    ("inline", "E=mc^2"),
    ("fraction", "\\frac{1}{2}+\\sqrt{x}"),
    ("russian", "\\text{скорость} = 12"),
    ("incomplete", "\\frac{1}{"),
    ("invalid", "\\unknowncommand{x}"),
    ("large", Array(repeating: "x_i", count: 250).joined(separator: "+"))
]
for (name, latex) in examples {
    let start = ProcessInfo.processInfo.systemUptime
    let (error, image) = MTMathImage(latex: latex, fontSize: 20, textColor: .white).asImage()
    let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
    print("\(name): image=\(image != nil) size=\(String(describing: image?.size)) error=\(error?.localizedDescription ?? "none") ms=\(String(format: "%.1f", ms))")
    if name != "large", let image, let data = image.tiffRepresentation,
       let bitmap = NSBitmapImageRep(data: data), let png = bitmap.representation(using: .png, properties: [:]) {
        try png.write(to: URL(fileURLWithPath: ".build/u8-renderer-\(name).png"))
    }
}
