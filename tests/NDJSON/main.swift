import Foundation

let original = "{\"content\":\"Привет\"}\n{\"content\":\"мир\"}\n"
let bytes = Array(original.utf8)
var framer = NDJSONFramer(limit: bytes.count)
var lines: [Data] = []
for byte in bytes { if let line = try framer.append(byte) { lines.append(line) } }
precondition(lines.count == 2)
precondition(String(data: lines[0], encoding: .utf8)?.contains("Привет") == true)
precondition(String(data: lines[1], encoding: .utf8)?.contains("мир") == true)
precondition(framer.finish() == nil)
var truncated = NDJSONFramer(limit: 8)
for byte in Array("абв".utf8) { _ = try truncated.append(byte) }
precondition(String(data: truncated.finish()!, encoding: .utf8) == "абв")
var limited = NDJSONFramer(limit: 1)
_ = try limited.append(1)
do { _ = try limited.append(2); preconditionFailure("oversized stream accepted") }
catch NDJSONFramerError.limit {}
print("PASS: fragmented UTF-8, NDJSON boundaries, final partial line and size limit")
