import AppKit
import MacStatusCore
import SwiftUI

struct TemperatureHistorySectionView: View {
    let store: MonitorStore
    let exportPicker: ExportDestinationPicker

    @State private var isExporting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("7 Günlük Sıcaklık Geçmişi", systemImage: "clock.arrow.circlepath")
                .font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Kayıtlı ölçüm:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(store.historyCount) kayıt")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                }

                HStack {
                    Text("Zaman aralığı:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let oldest = store.oldestHistoryDate, let newest = store.newestHistoryDate {
                        Text("\(oldest.formatted(date: .abbreviated, time: .shortened)) – \(newest.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    } else {
                        Text("Henüz kayıt yok")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(8)
            .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 8))

            Button("7 Günlük Sıcaklığı Dışa Aktar", systemImage: "square.and.arrow.up", action: exportAction)
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
                .disabled(isExporting)

            if let status = store.lastExportStatus {
                exportFeedbackBanner(status)
            }
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 10))
    }

    private func exportFeedbackBanner(_ status: ExportStatus) -> some View {
        let icon: String
        let color: Color
        let text: String
        let revealURL: URL?

        switch status {
        case .succeeded(let url, let recordCount, let byteCount, _):
            icon = "checkmark.circle.fill"
            color = .green
            text = String(localized: "\(recordCount) kayıt (\(Int64(clamping: byteCount).formatted(.byteCount(style: .file)))) kaydedildi: \(url.lastPathComponent)")
            revealURL = url
        case .failed(let message):
            icon = "xmark.octagon.fill"
            color = .red
            text = String(localized: "Dışa aktarım başarısız: \(message)")
            revealURL = nil
        }

        return HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .accessibilityHidden(true)

            Text(text)
                .font(.caption2)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let revealURL {
                Button("Göster") {
                    revealInFinder(revealURL)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(8)
        .background(color.opacity(0.12), in: .rect(cornerRadius: 8))
    }

    private func exportAction() {
        isExporting = true
        Task {
            defer { isExporting = false }
            await exportPicker.pickAndExportCSV(using: store)
        }
    }

    private func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
