import AppKit

@MainActor
@main
struct AppMain {
    static func main() {
        let application = NSApplication.shared
        ApplicationMenu.install()
        if Redesign.enabled, let index = CommandLine.arguments.firstIndex(of: "--snapshot-dir"),
           CommandLine.arguments.indices.contains(index + 1) {
            do { try RedesignSnapshots.write(directory: URL(fileURLWithPath: CommandLine.arguments[index + 1])) }
            catch { fputs("Snapshot failure: \(error)\n", stderr); exit(1) }
            return
        }
        guard let instanceLock = SingleInstanceLock(file: AppStoragePaths.file("instance.lock")) else {
            let current = ProcessInfo.processInfo.processIdentifier
            if let running = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "local.rebeccai.app")
                .first(where: { $0.processIdentifier != current }) {
                running.activate(options: [.activateIgnoringOtherApps])
                exit(0)
            }
            let alert = NSAlert()
            alert.messageText = "RebeccAI уже запущена"
            alert.informativeText = "Закройте другой экземпляр приложения или завершите его через строку меню."
            alert.runModal()
            exit(1)
        }
        defer { instanceLock.release() }
        if CommandLine.arguments.contains("--ui-gallery") || CommandLine.arguments.contains("--ui-gallery-typography") {
            let gallery = InterfaceGalleryController()
            application.delegate = gallery
            application.setActivationPolicy(.regular)
            application.run()
            return
        }
        let controller = ApplicationController()
        application.delegate = controller
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
