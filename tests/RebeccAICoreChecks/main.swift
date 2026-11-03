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
    (
        "restore on negative-coordinate display",
        MascotPositioning.restored(
            MascotPosition(displayID: 2, x: -1800, y: 50),
            on: [
                DisplayArea(id: 1, workArea: CGRect(x: 0, y: 0, width: 1440, height: 900)),
                DisplayArea(id: 2, workArea: CGRect(x: -1920, y: 0, width: 1920, height: 1080)),
            ], primaryID: 1, size: CGSize(width: 160, height: 200)
        ) == MascotPosition(displayID: 2, x: -1800, y: 50)
    ),
    (
        "removed display returns to primary work area",
        MascotPositioning.restored(
            MascotPosition(displayID: 2, x: -1800, y: 50),
            on: [DisplayArea(id: 1, workArea: CGRect(x: 0, y: 0, width: 1440, height: 900))],
            primaryID: 1, size: CGSize(width: 160, height: 200)
        ) == MascotPosition(displayID: 1, x: 0, y: 50)
    ),
    (
        "Retina position remains in points",
        MascotPositioning.restored(
            MascotPosition(displayID: 3, x: 2500, y: 400),
            on: [DisplayArea(id: 3, workArea: CGRect(x: 2000, y: 0, width: 1440, height: 900))],
            primaryID: 3, size: CGSize(width: 160, height: 200)
        ) == MascotPosition(displayID: 3, x: 2500, y: 400)
    ),
    (
        "legacy top-left coordinate converts to native bottom-left",
        MascotPositioning.fromLegacy(
            displayID: 2, x: 2400, topY: 477, primaryTopY: 1800, windowHeight: 200
        ) == MascotPosition(displayID: 2, x: 2400, y: 1123)
    ),
    (
        "small work area clamps to its origin",
        MascotPositioning.clamped(
            CGPoint(x: 500, y: 500),
            in: CGRect(x: -20, y: 40, width: 100, height: 100),
            size: CGSize(width: 160, height: 200)
        ) == CGPoint(x: -20, y: 40)
    ),
    (
        "inertia moves no farther than 30 points",
        MascotInertia.target(
            from: CGPoint(x: 200, y: 200), velocity: CGPoint(x: 1000, y: 0),
            in: CGRect(x: 0, y: 0, width: 1000, height: 800),
            size: CGSize(width: 160, height: 200), reduceMotion: false
        ) == CGPoint(x: 230, y: 200)
    ),
    (
        "inertia stops at screen edge",
        MascotInertia.target(
            from: CGPoint(x: 835, y: 200), velocity: CGPoint(x: 1000, y: 0),
            in: CGRect(x: 0, y: 0, width: 1000, height: 800),
            size: CGSize(width: 160, height: 200), reduceMotion: false
        ) == CGPoint(x: 840, y: 200)
    ),
    (
        "Reduce Motion disables inertia",
        MascotInertia.target(
            from: CGPoint(x: 200, y: 200), velocity: CGPoint(x: 1000, y: 0),
            in: CGRect(x: 0, y: 0, width: 1000, height: 800),
            size: CGSize(width: 160, height: 200), reduceMotion: true
        ) == CGPoint(x: 200, y: 200)
    ),
    (
        "faster release lasts longer within the limit",
        MascotInertia.duration(for: CGPoint(x: 1000, y: 0)) > MascotInertia.duration(for: CGPoint(x: 200, y: 0))
            && MascotInertia.duration(for: CGPoint(x: 10000, y: 0)) <= 0.18
    ),
    (
        "throw toward nearby corner snaps within distance limit",
        MascotInertia.target(
            from: CGPoint(x: 820, y: 580), velocity: CGPoint(x: 400, y: 400),
            in: CGRect(x: 0, y: 0, width: 1000, height: 800),
            size: CGSize(width: 160, height: 200), reduceMotion: false
        ) == CGPoint(x: 840, y: 600)
    ),
    (
        "menu stays within work area at both screen edges",
        [CGRect(x: -1000, y: 0, width: 160, height: 200), CGRect(x: -160, y: 600, width: 160, height: 200)].allSatisfy { mascot in
            let area = CGRect(x: -1000, y: 0, width: 1000, height: 800)
            let frame = MenuPlacement.frame(mascot: mascot, area: area, size: CGSize(width: 320, height: 260))
            return area.contains(frame) && !frame.intersects(mascot)
        }
    ),
    (
        "menu fits a small work area",
        MenuPlacement.frame(mascot: CGRect(x: 0, y: 0, width: 160, height: 200),
                            area: CGRect(x: 0, y: 0, width: 200, height: 180),
                            size: CGSize(width: 320, height: 260)) == CGRect(x: 0, y: 0, width: 200, height: 180)
    ),
]

let spriteCases: [(String, Bool)] = [
    ("sprite alpha threshold excludes transparent pixels", !SpriteHitTesting.isInteractive(alpha: 16.0 / 255.0) && SpriteHitTesting.isInteractive(alpha: 17.0 / 255.0)),
    ("sprite point maps to image pixel", SpriteHitTesting.pixel(at: CGPoint(x: 20, y: 30), in: CGRect(x: 10, y: 10, width: 20, height: 40), width: 100, height: 200).map { $0.x == 50 && $0.y == 100 } == true),
    ("sprite point outside image does not hit", SpriteHitTesting.pixel(at: .zero, in: CGRect(x: 10, y: 10, width: 20, height: 20), width: 100, height: 100) == nil),
    ("sprite vertical axis is not symmetric", SpriteHitTesting.pixel(at: CGPoint(x: 10, y: 39), in: CGRect(x: 0, y: 0, width: 20, height: 40), width: 100, height: 200)?.y == 5 &&
        SpriteHitTesting.pixel(at: CGPoint(x: 10, y: 1), in: CGRect(x: 0, y: 0, width: 20, height: 40), width: 100, height: 200)?.y == 195),
]

let menuScreenCases: [(String, Bool)] = {
    let screens = [CGRect(x: 0, y: 0, width: 1440, height: 900),
                   CGRect(x: 0, y: -1080, width: 1920, height: 1080)]
    let lower = CGRect(x: 1500, y: -800, width: 160, height: 200)
    let picked = MenuPlacement.screenIndex(mascot: lower, screens: screens)
    let frame = MenuPlacement.frame(mascot: lower, area: screens[1], size: CGSize(width: 340, height: 508))
    let crossed = CGRect(x: 100, y: -150, width: 160, height: 200)
    let detached = CGRect(x: 2200, y: -800, width: 160, height: 200)
    return [
        ("menu selects lower display and stays inside its visible area", picked == 1 && screens[1].contains(frame)),
        ("menu selects display containing mascot center", MenuPlacement.screenIndex(mascot: crossed, screens: screens) == 1),
        ("menu selects nearest display for offscreen mascot", MenuPlacement.screenIndex(mascot: detached, screens: screens) == 1),
        ("menu handles no displays", MenuPlacement.screenIndex(mascot: lower, screens: []) == nil),
    ]
}()

let allCases = cases + requestIntentChecks() + chatInputKeyPolicyChecks() + toolPlanChecks() + modelProcessChecks() + dailyTargetChecks() + targetResolutionChecks() + targetContractChecks() + (await openTargetChecks()) + conversationChecks() + (await dialogueOverlapChecks()) + (await provenanceChecks()) + menuScreenCases + spriteCases + networkRateChecks() + mascotMotionChecks() + stressChecks() + characterPackChecks() + settingsChecks() + (await settingsStoreChecks()) + (await registryChecks()) + (await targetExecutionChecks())
    + (await applicationCacheChecks()) + (await applicationCorpusChecks()) + (await browserHistoryChecks()) + (await websiteCorpusChecks()) + (await runnerChecks()) + (await toolMetadataChecks()) + (await toolLogChecks()) + (await systemChecks()) + (await fileSearchChecks()) + (await readToolsChecks())
    + (await desktopFileChecks()) + (await desktopLinkChecks()) + (await obsidianChecks()) + (await writeTextChecks()) + (await generalWriteChecks()) + (await shellChecks()) + (await shellCorpusChecks()) + (await shellPolicyChecks()) + (await toolAcceptanceChecks()) + (await ollamaClientChecks()) + (await toolLoopChecks()) + (await requestRoutingChecks()) + (await injectionCorpusChecks()) + (await recoveryChecks()) + (await dailyProgressChecks()) + (await dailyIntegrationChecks()) + (await dailyBoundaryChecks()) + (await localActionChecks()) + (await dailyCorpusChecks()) + (await staleCorpusChecks()) + (await processCorpusChecks()) + (await coordinatorChecks()) + activityChecks() + phraseChecks() + energyChecks()
let failed = allCases.filter { !$0.1 }
if let path = ProcessInfo.processInfo.environment["REBECCAI_CHECK_REPORT"] {
    let results = Dictionary(allCases, uniquingKeysWith: { $0 && $1 })
    do { try JSONEncoder().encode(results).write(to: URL(fileURLWithPath: path), options: .atomic) }
    catch { fputs("FAIL: cannot write check report\n", stderr); exit(EXIT_FAILURE) }
}
for (name, _) in failed { fputs("FAIL: \(name)\n", stderr) }
if !failed.isEmpty { exit(EXIT_FAILURE) }
print("PASS: \(allCases.count) core checks")
