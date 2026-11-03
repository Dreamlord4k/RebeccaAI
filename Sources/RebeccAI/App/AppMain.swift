import AppKit

@MainActor
@main
struct AppMain {
    static func main() {
        let application = NSApplication.shared
        ApplicationMenu.install()
        if CommandLine.arguments.contains("--ui-gallery") {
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
