import AppKit
import MacStatusCore
import Observation
import SwiftUI

@MainActor
final class StatusBarController {
    private let store: MonitorStore
    private let popover: NSPopover
    private let exportPicker: ExportDestinationPicker
    private var statusItem: NSStatusItem?
    private var isObserving = true

    var isStatusItemInitialized: Bool {
        statusItem?.button != nil
    }

    init(store: MonitorStore) {
        self.store = store
        let popover = NSPopover()
        popover.contentSize = NSSize(width: 400, height: 560)
        popover.behavior = .transient
        popover.animates = true

        let exportPicker = ExportDestinationPicker(popover: popover)
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(store: store, exportPicker: exportPicker)
        )

        self.popover = popover
        self.exportPicker = exportPicker

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "thermometer.medium",
                accessibilityDescription: String(localized: "MacStatus Sistem İzleyici")
            )
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        self.statusItem = item

        observeAndRefreshStatusItem()
    }

    func teardown() {
        isObserving = false
        if popover.isShown {
            popover.performClose(nil)
        }
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func observeAndRefreshStatusItem() {
        guard isObserving else { return }

        let title = withObservationTracking {
            store.statusBarTitle
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeAndRefreshStatusItem()
            }
        }

        if let button = statusItem?.button {
            button.title = title
            button.toolTip = title
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button else { return }

        if popover.isShown {
            popover.performClose(sender)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}
