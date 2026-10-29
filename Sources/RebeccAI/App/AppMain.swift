import AppKit

@MainActor
@main
struct AppMain {
    static func main() {
        let application = NSApplication.shared
        let controller = ApplicationController()
        application.delegate = controller
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
