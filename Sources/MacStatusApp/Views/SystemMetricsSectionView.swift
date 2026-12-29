import MacStatusCore
import SwiftUI

struct SystemMetricsSectionView: View {
    let snapshot: SystemMetricsSnapshot?
    @State private var isThermalExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Sistem Metrikleri", systemImage: "gauge.with.dots.needle.33percent")
                .font(.subheadline.weight(.semibold))

            if let snapshot {
                thermalCard(snapshot.thermal)
                cpuCard(snapshot.cpuUsagePercent)
                memoryCard(snapshot.memory)
                fansCard(snapshot.fans)
                batteryCard(snapshot.battery)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Sistem sensörleri okunuyor...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 8))
            }
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 10))
    }

    private func thermalCard(_ thermal: ThermalSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Sıcaklık", systemImage: "thermometer.high")
                    .font(.caption.weight(.medium))
                Spacer()
                switch thermal.state {
                case .available(let readings):
                    if let avg = thermal.averageCelsius, let peak = thermal.peakCelsius {
                        HStack(spacing: 8) {
                            Text("Ort: \(avg, format: .number.precision(.fractionLength(1))) °C")
                            Text("Tepe: \(peak, format: .number.precision(.fractionLength(1))) °C")
                                .foregroundStyle(peak >= 85 ? .red : (peak >= 70 ? .orange : .secondary))
                        }
                        .font(.caption)
                        .monospacedDigit()
                    } else if readings.isEmpty {
                        Text("Sensör verisi yok")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                case .notEquipped:
                    Label("Sensör yok", systemImage: "minus.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .unavailable:
                    Label("Erişilemiyor", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            switch thermal.state {
            case .available(let readings) where !readings.isEmpty:
                DisclosureGroup(isExpanded: $isThermalExpanded) {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(readings) { reading in
                            HStack(spacing: 6) {
                                Text(reading.label)
                                    .font(.caption2)
                                    .lineLimit(1)
                                Spacer()
                                Text(reading.source)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                Text("\(reading.celsius, format: .number.precision(.fractionLength(1))) °C")
                                    .font(.caption2)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Text("Sensör detayı (\(readings.count))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            case .available:
                EmptyView()
            case .notEquipped(let reason), .unavailable(let reason):
                Text(reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 8))
    }

    private func cpuCard(_ cpuState: SensorState<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("CPU Kullanımı", systemImage: "cpu")
                    .font(.caption.weight(.medium))
                Spacer()
                switch cpuState {
                case .available(let cpu):
                    Text(cpu / 100.0, format: .percent.precision(.fractionLength(1)))
                        .font(.caption)
                        .monospacedDigit()
                case .notEquipped:
                    Label("Donanım yok", systemImage: "minus.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .unavailable:
                    Label("Erişilemiyor", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            switch cpuState {
            case .available(let cpu):
                ProgressView(value: min(max(cpu, 0), 100), total: 100)
                    .tint(cpu >= 85 ? .red : (cpu >= 60 ? .orange : .accentColor))
            case .notEquipped(let reason), .unavailable(let reason):
                Text(reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 8))
    }

    private func memoryCard(_ memoryState: SensorState<MemoryUsage>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Bellek (RAM)", systemImage: "memorychip")
                    .font(.caption.weight(.medium))
                Spacer()
                switch memoryState {
                case .available(let memory):
                    HStack(spacing: 6) {
                        Text("\(Int64(clamping: memory.usedBytes), format: .byteCount(style: .memory)) / \(Int64(clamping: memory.totalBytes), format: .byteCount(style: .memory))")
                            .font(.caption)
                            .monospacedDigit()
                        memoryPressureBadge(memory.pressure)
                    }
                case .notEquipped:
                    Label("Bellek bilgisi yok", systemImage: "minus.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .unavailable:
                    Label("Erişilemiyor", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            switch memoryState {
            case .available(let memory):
                ProgressView(value: min(max(memory.usedRatio, 0), 1), total: 1)
                    .tint(memoryTint(memory.pressure))
                if memory.compressedBytes > 0 {
                    Text("Sıkıştırılmış: \(Int64(clamping: memory.compressedBytes), format: .byteCount(style: .memory))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            case .notEquipped(let reason), .unavailable(let reason):
                Text(reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 8))
    }

    private func fansCard(_ fansState: SensorState<[FanReading]>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Fan Hızı", systemImage: "fan")
                    .font(.caption.weight(.medium))
                Spacer()
                switch fansState {
                case .available(let fans):
                    Text("\(fans.count) fan")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .notEquipped:
                    Label("Fan yok", systemImage: "minus.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .unavailable:
                    Label("Erişilemiyor", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            switch fansState {
            case .available(let fans):
                if fans.isEmpty {
                    Text("Etkin fan sensörü bildirimi yok")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(fans) { fan in
                        HStack {
                            Text("Fan \(fan.id + 1)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            if fan.actualRPM <= 0 {
                                Text("0 RPM (Boşta)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            } else {
                                Text("\(Int(fan.actualRPM.rounded())) RPM")
                                    .font(.caption2)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            case .notEquipped(let reason), .unavailable(let reason):
                Text(reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 8))
    }

    private func batteryCard(_ batteryState: SensorState<BatteryStatus>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Pil Durumu", systemImage: batterySymbol(batteryState))
                    .font(.caption.weight(.medium))
                Spacer()
                switch batteryState {
                case .available(let battery):
                    HStack(spacing: 6) {
                        Text(Double(battery.chargePercent) / 100.0, format: .percent.precision(.fractionLength(0)))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                        Text(batteryStatusText(battery))
                            .font(.caption)
                            .foregroundStyle(battery.isCharging ? .green : .secondary)
                    }
                case .notEquipped:
                    Label("Pil yok", systemImage: "minus.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .unavailable:
                    Label("Erişilemiyor", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            switch batteryState {
            case .available(let battery):
                HStack(spacing: 10) {
                    if let minutes = battery.timeRemainingMinutes, minutes > 0 {
                        Text("Kalan: \(minutes / 60)s \(minutes % 60)dk")
                    }
                    if let watts = battery.powerWatts {
                        Text("\(abs(watts), format: .number.precision(.fractionLength(1))) W")
                    }
                    if let cycles = battery.cycleCount {
                        Text("Döngü: \(cycles)")
                    }
                    if let health = battery.healthPercent {
                        Text("Sağlık: %\(health)")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()

                if let temp = battery.temperatureCelsius {
                    Text("Pil Sıcaklığı: \(temp, format: .number.precision(.fractionLength(1))) °C")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            case .notEquipped(let reason), .unavailable(let reason):
                Text(reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 8))
    }

    private func memoryPressureBadge(_ pressure: MemoryPressureLevel) -> some View {
        let label: String
        let icon: String
        let color: Color

        switch pressure {
        case .normal:
            label = String(localized: "Normal")
            icon = "checkmark.circle.fill"
            color = .green
        case .warning:
            label = String(localized: "Yüksek")
            icon = "exclamationmark.circle.fill"
            color = .orange
        case .critical:
            label = String(localized: "Kritik")
            icon = "xmark.octagon.fill"
            color = .red
        case .unknown:
            label = String(localized: "Bilinmiyor")
            icon = "questionmark.circle"
            color = .secondary
        }

        return Label(label, systemImage: icon)
            .font(.caption2)
            .foregroundStyle(color)
    }

    private func memoryTint(_ pressure: MemoryPressureLevel) -> Color {
        switch pressure {
        case .normal: .accentColor
        case .warning: .orange
        case .critical: .red
        case .unknown: .secondary
        }
    }

    private func batterySymbol(_ batteryState: SensorState<BatteryStatus>) -> String {
        guard case let .available(battery) = batteryState else {
            return "battery.0"
        }
        if battery.isCharging {
            return "battery.100percent.bolt"
        }
        switch battery.chargePercent {
        case 76...100: return "battery.100percent"
        case 51...75: return "battery.75percent"
        case 26...50: return "battery.50percent"
        default: return "battery.25percent"
        }
    }

    private func batteryStatusText(_ battery: BatteryStatus) -> String {
        if battery.isCharging {
            String(localized: "Şarj oluyor")
        } else if battery.powerSource == "AC Power" {
            String(localized: "Adaptörde")
        } else {
            String(localized: "Pilde")
        }
    }
}
