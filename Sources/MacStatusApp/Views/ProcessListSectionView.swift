import MacStatusCore
import SwiftUI

struct ProcessListSectionView: View {
    @Bindable var store: MonitorStore
    @State private var pendingTarget: ProcessMetric?
    @State private var showTerminationBanner = false

    private var displayedProcesses: [ProcessMetric] {
        Array(store.processes.prefix(12))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("En Çok Tüketen Süreçler", systemImage: "bolt.batteryblock")
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }

            Picker("Sıralama Ölçütü", selection: $store.selectedSort) {
                Text("Pil / Enerji")
                    .tag(ProcessSortMetric.energyImpact)
                Text("RAM")
                    .tag(ProcessSortMetric.memory)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Süreç sıralama ölçütü")

            if let target = pendingTarget {
                confirmationBanner(for: target)
            }

            if showTerminationBanner, let status = store.lastTerminationStatus {
                terminationFeedbackBanner(status)
            }

            if displayedProcesses.isEmpty {
                Text("Çalışan süreç bilgileri bekleniyor...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 8))
            } else {
                LazyVStack(spacing: 6) {
                    ForEach(displayedProcesses) { process in
                        processRow(process)
                    }
                }
            }
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 10))
        .onChange(of: store.lastTerminationStatus) { _, newValue in
            showTerminationBanner = (newValue != nil)
        }
    }

    private func processRow(_ process: ProcessMetric) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(process.name)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)

                    if process.isProtectedSystemProcess {
                        Label("Korunan", systemImage: "lock.shield.fill")
                            .labelStyle(.iconOnly)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .help("Korunan sistem süreci kapatılamaz")
                    }
                }

                HStack(spacing: 8) {
                    Text("PID \(process.pid)")
                    Text(Int64(clamping: process.residentMemoryBytes), format: .byteCount(style: .memory))
                    Text("CPU \(process.cpuPercent / 100.0, format: .percent.precision(.fractionLength(1)))")
                    Text("Enerji \(process.energyImpactScore, format: .number.precision(.fractionLength(1)))")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }

            Spacer()

            Button("Kapat") {
                prepareTermination(for: process)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(process.isProtectedSystemProcess)
            .accessibilityLabel("\(process.name) sürecini kapat")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 8))
    }

    private func confirmationBanner(for target: ProcessMetric) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("\(target.name) (PID \(target.pid)) sonlandırılsın mı?", systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)

            HStack(spacing: 8) {
                Button("Süreci Kapat", role: .destructive) {
                    executeTermination(target, force: false)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Zorla Kapat", role: .destructive) {
                    executeTermination(target, force: true)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("Vazgeç", action: cancelTermination)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 8))
    }

    private func terminationFeedbackBanner(_ status: TerminationResult) -> some View {
        let message: String
        let icon: String
        let color: Color

        switch status {
        case .terminatedGracefully(let pid):
            message = String(localized: "PID \(pid) başarıyla sonlandırıldı.")
            icon = "checkmark.circle.fill"
            color = .green
        case .terminatedForcefully(let pid):
            message = String(localized: "PID \(pid) zorla sonlandırıldı.")
            icon = "checkmark.circle.fill"
            color = .green
        case .notFound(let pid):
            message = String(localized: "PID \(pid) artık çalışmıyor.")
            icon = "info.circle.fill"
            color = .secondary
        case .protectedProcess(let pid, let reason):
            message = String(localized: "PID \(pid) korunan sistem süreci: \(reason)")
            icon = "lock.shield.fill"
            color = .orange
        case .permissionDenied(let pid):
            message = String(localized: "PID \(pid) için kapatma yetkisi reddedildi.")
            icon = "xmark.octagon.fill"
            color = .red
        case .failed(let pid, let code, let detail):
            message = String(localized: "PID \(pid) kapatılamadı (\(code)): \(detail)")
            icon = "xmark.octagon.fill"
            color = .red
        }

        return HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .accessibilityHidden(true)

            Text(message)
                .font(.caption2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("Bildirimi kapat", systemImage: "xmark", action: dismissTerminationBanner)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .help("Bildirimi kapat")
        }
        .padding(8)
        .background(color.opacity(0.12), in: .rect(cornerRadius: 8))
    }

    private func prepareTermination(for process: ProcessMetric) {
        pendingTarget = process
    }

    private func cancelTermination() {
        pendingTarget = nil
    }

    private func dismissTerminationBanner() {
        showTerminationBanner = false
    }

    private func executeTermination(_ target: ProcessMetric, force: Bool) {
        pendingTarget = nil
        Task {
            await store.terminateProcess(pid: target.pid, force: force)
        }
    }
}
