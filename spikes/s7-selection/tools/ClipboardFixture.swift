import AppKit
import CryptoKit

// Test scaffolding: writes a rich clipboard and reports type/hash fingerprints
// so the spike's snapshot/restore can be verified without printing content.

func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

let pasteboard = NSPasteboard.general
let mode = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "check"

switch mode {
case "write":
    let text = "ORIGINAL rich clipboard 123"
    let rtf = Data("{\\rtf1\\ansi ORIGINAL rich clipboard 123}".utf8)
    let sentinel = Data((0..<256).map { UInt8($0) })
    let item = NSPasteboardItem()
    item.setString(text, forType: .string)
    item.setData(rtf, forType: .rtf)
    item.setData(sentinel, forType: NSPasteboard.PasteboardType("local.rebeccai.s7.sentinel"))
    pasteboard.clearContents()
    _ = pasteboard.writeObjects([item])
    print("write changeCount=\(pasteboard.changeCount)")
    for type in pasteboard.types ?? [] {
        if let data = pasteboard.data(forType: type) {
            print("type=\(type.rawValue) bytes=\(data.count) sha256=\(digest(data))")
        }
    }
case "check":
    print("check changeCount=\(pasteboard.changeCount)")
    for type in pasteboard.types ?? [] {
        if let data = pasteboard.data(forType: type) {
            print("type=\(type.rawValue) bytes=\(data.count) sha256=\(digest(data))")
        } else {
            print("type=\(type.rawValue) unreadable")
        }
    }
case "user":
    let text = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "USER COPY RACE"
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
    print("user changeCount=\(pasteboard.changeCount)")
case "copyback":
    let items = pasteboard.pasteboardItems ?? []
    pasteboard.clearContents()
    _ = pasteboard.writeObjects(items)
    print("copyback changeCount=\(pasteboard.changeCount)")
    for type in pasteboard.types ?? [] {
        if let data = pasteboard.data(forType: type) {
            print("type=\(type.rawValue) bytes=\(data.count) sha256=\(digest(data))")
        } else {
            print("type=\(type.rawValue) unreadable")
        }
    }
default:
    print("usage: ClipboardFixture write|check|user [text]")
}
