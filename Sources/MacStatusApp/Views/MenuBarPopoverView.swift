import AppKit
import MacStatusCore
import SwiftUI

struct MenuBarPopoverView: View {
    let store: MonitorStore
    let exportPicker: ExportDestinationPicker

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "thermometer.medium")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("MacStatus")
                        .font(.headline)

                    if let timestamp = store.latestSnapshot?.timestamp {
                        Text("Son güncelleme: \(timestamp.formatted(date: .omitted, time: .standard))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else {
                        Text("İlk ölçüm bekleniyor...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if store.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Veriler güncelleniyor")
                }

                Button("Yenile", systemImage: "arrow.clockwise", action: refreshAction)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.isRefreshing)
                    .help("Sistem verilerini şimdi yenile")

                Button("Çıkış", systemImage: "power", action: quitAction)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("MacStatus uygulamasını kapat")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    SystemMetricsSectionView(snapshot: store.latestSnapshot)
                    ProcessListSectionView(store: store)
                    TemperatureHistorySectionView(store: store, exportPicker: exportPicker)
                }
                .padding(12)
            }
        }
        .frame(width: 400, height: 560)
    }

    private func refreshAction() {
        Task {
            await store.refreshNow()
        }
    }

    private func quitAction() {
        NSApp.terminate(nil)
    }
}
