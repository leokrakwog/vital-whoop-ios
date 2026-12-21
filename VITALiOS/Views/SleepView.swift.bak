import SwiftUI

struct SleepView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScreenBackground {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    screenTitle
                    Panel {
                        SectionHeading(title: "Durata totale")
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(model.today.sleep?.durationText ?? "—")
                                .font(.system(size: 38, weight: .bold, design: .rounded))
                            Spacer()
                            Text("\(Int(model.today.sleep?.efficiencyPercent ?? 0))%")
                                .font(.system(size: 25, weight: .bold, design: .rounded))
                                .foregroundStyle(VITALTheme.accent)
                        }
                        Text("efficienza del sonno")
                            .font(.system(size: 11)).foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(title: "Architettura del sonno", subtitle: "Segmenti dimostrativi, non misurati dal sensore")
                        SleepStageBar(stages: model.today.sleep?.stages ?? [])
                            .frame(height: 18)
                        ForEach(model.today.sleep?.stages ?? []) { stage in
                            HStack {
                                Circle().fill(color(for: stage.stage)).frame(width: 8, height: 8)
                                Text(stage.stage.rawValue.capitalized)
                                Spacer()
                                Text("\(Int(stage.durationMinutes)) min")
                                    .monospacedDigit().foregroundStyle(VITALTheme.muted)
                            }
                            .font(.system(size: 13, weight: .medium))
                        }
                    }
                    Panel {
                        SectionHeading(title: "Cosa misureremo")
                        Text("Finestre di sonno, risvegli, regolarità, distribuzione degli stadi e qualità del segnale. La classificazione degli stadi verrà attivata solo dopo aver verificato i dati grezzi realmente disponibili sul WHOOP 5.0.")
                            .font(.system(size: 13)).foregroundStyle(VITALTheme.muted)
                    }
                }
                .padding(18)
            }
        }
    }

    private var screenTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("SONNO").font(.system(size: 28, weight: .black, design: .rounded)).tracking(2)
            Text("Durata, fasi e regolarità").font(.system(size: 12)).foregroundStyle(VITALTheme.muted)
        }
    }

    private func color(for stage: VITALCore.SleepStage) -> Color {
        switch stage {
        case .deep: return Color(red: 0.38, green: 0.48, blue: 0.98)
        case .light: return VITALTheme.secondaryAccent
        case .rem: return VITALTheme.accent
        case .awake: return VITALTheme.warning
        }
    }
}
