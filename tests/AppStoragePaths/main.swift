import Foundation

if CommandLine.arguments.contains("--probe") {
    print(AppStoragePaths.native.path)
    exit(0)
}

let child = Process()
child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
child.arguments = ["--ui-gallery", "--probe"]
let pipe = Pipe()
child.standardOutput = pipe
try child.run()
let data = pipe.fileHandleForReading.availableData
let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
precondition(path.contains("RebeccAI/Gallery"))
precondition(!path.contains("Application Support"))
print("PASS: gallery uses isolated storage instead of production state")
