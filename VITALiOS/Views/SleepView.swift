import SwiftUI
import VITALCore

struct SleepView: View {
    @EnvironmentObject private var model: AppModel

    private var currentSleep: SleepSummary? {
        model.today.sleep
    }

    private var stageSegments: [SleepStageSegment] {
        currentSleep?.stages ?? []
    }

    var body: some View {
        ScreenBackground {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    screenTitle
                    durationPanel
                    architecturePanel
                    methodologyPanel
                }
                .padding(18)
            }
        }
    }

    private var screenTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("SONNO")
                .font(.system(size: 28, weight: .black, design: .rounded))
                .tracking(2)
            Text("Durata, fasi e regolarità")
                .font(.system(size: 12))
                .foregroundStyle(VITALTheme.muted)
        }
    }

    private var durationPanel: some View {
        Panel {
            SectionHeading(title: "Durata totale")

            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(currentSleep?.durationText ?? "—")
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                Spacer()
                Text(currentSleep.map { "\(Int($0.efficiencyPercent))%" } ?? "—")
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .foregroundStyle(VITALTheme.accent)
            }

            Text("efficienza del sonno")
                .font(.system(size: 11))
                .foregroundStyle(VITALTheme.muted)
        }
    }

    private var architecturePanel: some View {
        Panel {
            SectionHeading(
                title: "Architettura del sonno",
                subtitle: model.isDemoMode
                    ? "Segmenti dimostrativi, non misurati dal sensore"
                    : "Dati effettivamente disponibili nel record"
            )

            SleepStageBar(stages: stageSegments)
                .frame(height: 18)

            stageRows
        }
    }

    @ViewBuilder
    private var stageRows: some View {
        if stageSegments.isEmpty {
            Text("Nessun segmento del sonno disponibile.")
                .font(.system(size: 13))
                .foregroundStyle(VITALTheme.muted)
        } else {
            ForEach(stageSegments) { segment in
                stageRow(segment)
            }
        }
    }

    private func stageRow(_ segment: SleepStageSegment) -> some View {
        HStack {
            Circle()
                .fill(color(for: segment.stage))
                .frame(width: 8, height: 8)
            Text(segment.stage.rawValue.capitalized)
            Spacer()
            Text("\(Int(segment.durationMinutes.rounded())) min")
                .monospacedDigit()
                .foregroundStyle(VITALTheme.muted)
        }
        .font(.system(size: 13, weight: .medium))
    }

    private var methodologyPanel: some View {
        Panel {
            SectionHeading(title: "Cosa misureremo")
            Text("Finestre di sonno, risvegli, regolarità, distribuzione degli stadi e qualità del segnale. La classificazione degli stadi verrà attivata solo dopo aver verificato i dati grezzi realmente disponibili sul WHOOP 5.0.")
                .font(.system(size: 13))
                .foregroundStyle(VITALTheme.muted)
        }
    }

    private func color(for stage: SleepStage) -> Color {
        switch stage {
        case .deep:
            return Color(red: 0.38, green: 0.48, blue: 0.98)
        case .light:
            return VITALTheme.secondaryAccent
        case .rem:
            return VITALTheme.accent
        case .awake:
            return VITALTheme.warning
        }
    }
}
