import SwiftUI
import VITALCore

struct TodayView: View {
    @EnvironmentObject private var model: AppModel

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScreenBackground {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if model.isDemoMode {
                        demoNotice
                    }
                    readinessPanel
                    metricsGrid
                    sleepPreview
                    footer
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 30)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("VITAL")
                    .font(.system(size: 28, weight: .black, design: .rounded))
                    .tracking(3)
                Spacer()
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(VITALTheme.accent)
            }
            Text(Date.now.formatted(date: .complete, time: .omitted).uppercased())
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(VITALTheme.muted)
        }
    }

    private var demoNotice: some View {
        HStack(spacing: 9) {
            Image(systemName: "testtube.2")
            Text("MODALITÀ DEMO · DATI NON PROVENIENTI DAL TUO WHOOP")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.5)
            Spacer(minLength: 0)
        }
        .foregroundStyle(VITALTheme.warning)
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(VITALTheme.warning.opacity(0.10), in: Capsule())
    }

    private var readinessPanel: some View {
        Panel {
            HStack {
                SectionHeading(title: "Readiness", subtitle: "Rispetto alla tua baseline personale")
                Spacer()
                Text(model.readiness.confidence.rawValue.uppercased())
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(VITALTheme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(VITALTheme.accent.opacity(0.12), in: Capsule())
            }
            HStack(alignment: .center, spacing: 16) {
                ReadinessRing(score: model.readiness.score)
                    .frame(width: 116, height: 116)
                    .layoutPriority(1)

                VStack(alignment: .leading, spacing: 8) {
                    Text(readinessLabel)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                    Text(model.readiness.explanation)
                        .font(.system(size: 11))
                        .foregroundStyle(VITALTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("SCORE PROVVISORIO VITAL")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(VITALTheme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 5)
        }
    }

    private var readinessLabel: String {
        guard let score = model.readiness.score else { return "In calibrazione" }
        switch score {
        case 75...: return "Pronto"
        case 55..<75: return "Moderato"
        default: return "Recupera"
        }
    }

    private var metricsGrid: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            MetricCard(title: "HRV", value: formatted(model.today.hrvRMSSDMilliseconds, suffix: "ms"),
                       caption: "RMSSD", symbol: "waveform.path", tint: VITALTheme.accent)
            MetricCard(title: "RHR", value: formatted(model.today.restingHeartRateBPM, suffix: "bpm"),
                       caption: "A riposo", symbol: "heart.fill", tint: Color(red: 1, green: 0.40, blue: 0.43))
            MetricCard(title: "Respirazione", value: formatted(model.today.respiratoryRatePerMinute, suffix: "/min"),
                       caption: "Frequenza", symbol: "lungs.fill", tint: VITALTheme.secondaryAccent)
            MetricCard(title: "Carico", value: formatted(model.today.estimatedStrain, suffix: ""),
                       caption: model.isDemoMode ? "Stima dimostrativa" : "Non ancora calcolato", symbol: "flame.fill", tint: VITALTheme.warning)
            if let heartRate = model.today.latestHeartRateBPM {
                MetricCard(title: "HR live", value: formatted(heartRate, suffix: "bpm"),
                           caption: "Ultima lettura BLE", symbol: "heart.fill", tint: Color(red: 1, green: 0.40, blue: 0.43))
            }
        }
    }

    private var sleepPreview: some View {
        Panel {
            HStack {
                SectionHeading(title: "Ultimo sonno")
                Spacer()
                Image(systemName: "moon.stars.fill").foregroundStyle(VITALTheme.secondaryAccent)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.today.sleep?.durationText ?? "—")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("di sonno")
                    .font(.system(size: 12))
                    .foregroundStyle(VITALTheme.muted)
                Spacer()
                Text(model.today.sleep.map { "\(Int($0.efficiencyPercent))%" } ?? "—")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(VITALTheme.accent)
            }
            SleepStageBar(stages: model.today.sleep?.stages ?? [])
            HStack {
                StageLegend(name: "Profondo", color: Color(red: 0.38, green: 0.48, blue: 0.98))
                StageLegend(name: "Leggero", color: VITALTheme.secondaryAccent)
                StageLegend(name: "REM", color: VITALTheme.accent)
                StageLegend(name: "Sveglio", color: VITALTheme.warning)
            }
        }
    }

    private var footer: some View {
        Text("Le metriche e gli score sono sperimentali. VITAL non è un dispositivo medico e non fornisce diagnosi.")
            .font(.system(size: 10))
            .foregroundStyle(VITALTheme.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
    }

    private func formatted(_ value: Double?, suffix: String) -> String {
        guard let value else { return "—" }
        let number = value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
        return suffix.isEmpty ? number : "\(number) \(suffix)"
    }
}

private struct ReadinessRing: View {
    let score: Int?

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.07), lineWidth: 10)
            Circle()
                .trim(from: 0, to: CGFloat(score ?? 0) / 100)
                .stroke(AngularGradient(colors: [VITALTheme.accent.opacity(0.55), VITALTheme.accent], center: .center),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 1) {
                Text(score.map(String.init) ?? "—")
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                Text("/ 100")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(VITALTheme.muted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Readiness \(score.map(String.init) ?? "non disponibile") su 100")
    }
}
