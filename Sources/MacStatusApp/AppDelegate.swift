import AppKit
import MacStatusCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var store: MonitorStore?
    private(set) var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)

        let monitorStore = MonitorStore()
        let controller = StatusBarController(store: monitorStore)

        store = monitorStore
        statusBarController = controller

        monitorStore.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.stop()
        statusBarController?.teardown()
    }

    func runSmokeTest() -> Bool {
        NSApplication.shared.setActivationPolicy(.accessory)

        let monitorStore = MonitorStore()
        let controller = StatusBarController(store: monitorStore)

        let initialized = controller.isStatusItemInitialized && !monitorStore.statusBarTitle.isEmpty
        controller.teardown()
        return initialized
    }
}
