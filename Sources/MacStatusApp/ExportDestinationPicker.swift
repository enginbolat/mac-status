import AppKit
import MacStatusCore
import UniformTypeIdentifiers

@MainActor
final class ExportDestinationPicker {
    private weak var popover: NSPopover?

    init(popover: NSPopover? = nil) {
        self.popover = popover
    }

    func pickAndExportCSV(using store: MonitorStore) async {
        let previousBehavior = popover?.behavior
        popover?.behavior = .applicationDefined
        defer {
            popover?.behavior = previousBehavior ?? .transient
        }

        NSApp.activate(ignoringOtherApps: true)

        let dateStamp = Date.now.formatted(.iso8601.year().month().day())
        let panel = NSSavePanel()
        panel.title = String(localized: "7 Günlük Sıcaklık Geçmişini Dışa Aktar")
        panel.prompt = String(localized: "Dışa Aktar")
        panel.nameFieldStringValue = "mac-status-sicaklik-7gun-\(dateStamp).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        let response = await panel.begin()
        guard response == .OK, let destinationURL = panel.url else {
            return
        }

        await store.exportHistory(to: destinationURL, format: .csv)
    }
}
