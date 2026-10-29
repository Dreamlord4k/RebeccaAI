import CoreGraphics
import Foundation
import RebeccAICore

let cases: [(String, Bool)] = [
    (
        "right bottom on shifted display",
        WindowPlacement.mascotOrigin(
            in: CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        ) == CGPoint(x: -176, y: 16)
    ),
    (
        "visible work area origin",
        WindowPlacement.mascotOrigin(
            in: CGRect(x: 500, y: 40, width: 1000, height: 700)
        ) == CGPoint(x: 1324, y: 56)
    ),
    (
        "click remains below drag threshold",
        !MascotDrag.hasStarted(from: .zero, to: CGPoint(x: 3, y: 4))
    ),
    (
        "drag starts at threshold",
        MascotDrag.hasStarted(from: .zero, to: CGPoint(x: -3.6, y: 4.8))
    ),
]

for (name, passed) in cases {
    guard passed else {
        fputs("FAIL: \(name)\n", stderr)
        exit(EXIT_FAILURE)
    }
}
print("PASS: \(cases.count) core checks")
