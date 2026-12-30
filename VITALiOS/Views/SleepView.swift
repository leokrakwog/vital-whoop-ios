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
                    bandStatePanel
                    r18SensorPanel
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

    private var bandStatePanel: some View {
        Panel {
            SectionHeading(title: "Segnale di sonno del cinturino",
                           subtitle: "WHOOP 5 · byte di stato R18 · diagnostica")
            if let diagnostics = model.whoopBandStateDiagnostics {
                Text("\(diagnostics.recordCount) record R18 analizzati")
                    .font(.system(size: 12, weight: .semibold))
                HStack(spacing: 0) {
                    bandStateValue("Wake", count: diagnostics.wakeCount)
                    bandStateValue("Still", count: diagnostics.stillCount)
                    bandStateValue("Asleep", count: diagnostics.asleepCount)
                    bandStateValue("Up", count: diagnostics.upCount)
                }
                Text("Flag on-wrist/validità non-zero: \(diagnostics.nonzeroOnWristValidityCount) campioni. I codici restano grezzi: non deduciamo da questo flag se il cinturino fosse indossato.")
                    .font(.system(size: 11)).foregroundStyle(VITALTheme.muted)
                if let first = diagnostics.firstSampleAt, let last = diagnostics.lastSampleAt {
                    Text("Intervallo registrato: \(first.formatted(date: .abbreviated, time: .shortened)) – \(last.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 11)).foregroundStyle(VITALTheme.muted)
                }
                if !diagnostics.hasAsleepSamples {
                    Text("In questo archivio non risultano campioni R18 con stato “asleep”. Questo non dimostra che il cinturino non abbia mai registrato il sonno: indica soltanto che i campioni sincronizzati finora non lo contengono.")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(VITALTheme.warning)
                }
                Text("Wake / Still / Asleep / Up è lo stato sintetico del cinturino, non una classificazione REM, leggero o profondo. Non alimenta ancora durata del sonno o Readiness.")
                    .font(.system(size: 11)).foregroundStyle(VITALTheme.muted)
            } else {
                Text("Nessun record WHOOP 5 R18 con byte di stato disponibile. La sezione si popolerà quando lo storico verrà sincronizzato.")
                    .font(.system(size: 12)).foregroundStyle(VITALTheme.muted)
            }
        }
    }

    private func bandStateValue(_ title: String, count: Int) -> some View {
        VStack(spacing: 3) {
            Text("\(count)").font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(VITALTheme.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private var r18SensorPanel: some View {
        Panel {
            SectionHeading(
                title: "Sensori storici WHOOP 5",
                subtitle: "R18 · valori descrittivi del periodo sincronizzato"
            )
            if let diagnostics = model.whoopR18SensorDiagnostics {
                Text("\\(diagnostics.recordCount) record · \\(diagnostics.skinTemperatureCount) campioni con temperatura cutanea valida")
                    .font(.system(size: 12, weight: .semibold))
                if let value = diagnostics.medianSkinTemperatureCelsius {
                    diagnosticMetric("Temperatura cutanea mediana", value: value, suffix: "°C")
                }
                HStack(spacing: 10) {
                    if let value = diagnostics.medianAuxiliaryTemperature1Celsius {
                        diagnosticMetric("Aux 1", value: value, suffix: "°C")
                    }
                    if let value = diagnostics.medianAuxiliaryTemperature2Celsius {
                        diagnosticMetric("Aux 2", value: value, suffix: "°C")
                    }
                }
                HStack(spacing: 10) {
                    if let value = diagnostics.medianDynamicAccelerationG {
                        diagnosticMetric("Accel. dinamica", value: value, suffix: "g")
                    }
                    if let value = diagnostics.medianGravityMagnitudeG {
                        diagnosticMetric("Modulo gravity", value: value, suffix: "g")
                    }
                }
                HStack(spacing: 10) {
                    diagnosticRawMetric("Contatore", value: diagnostics.latestStepCounterRaw)
                    diagnosticRawMetric("HW counter", value: diagnostics.latestHardwareStepCounterRaw)
                    diagnosticRawMetric("Cadence", value: diagnostics.latestCadenceRaw)
                }
                Text("I contatori e la cadenza sono mostrati come valori raw, non come passi/minuto già validati. La temperatura cutanea non è temperatura corporea interna e non diagnostica la febbre.")
                    .font(.system(size: 11)).foregroundStyle(VITALTheme.muted)
                Text("Byte 82 non-zero: \\(diagnostics.nonzeroByte82Count) record. Campo sperimentale/status: VITAL non lo converte in SpO₂.")
                    .font(.system(size: 11)).foregroundStyle(VITALTheme.muted)
                if let first = diagnostics.firstSampleAt, let last = diagnostics.lastSampleAt {
                    Text("Intervallo: \\(first.formatted(date: .abbreviated, time: .shortened)) – \\(last.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 11)).foregroundStyle(VITALTheme.muted)
                }
            } else {
                Text("Nessun dato sensore R18 disponibile nello storico sincronizzato.")
                    .font(.system(size: 12)).foregroundStyle(VITALTheme.muted)
            }
        }
    }

    private func diagnosticMetric(_ title: String, value: Double, suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(VITALTheme.muted)
            Text(value.formatted(.number.precision(.fractionLength(2))) + " " + suffix)
                .font(.system(size: 16, weight: .bold, design: .rounded)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func diagnosticRawMetric(_ title: String, value: UInt16?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 9, weight: .medium)).foregroundStyle(VITALTheme.muted)
            Text(value.map(String.init) ?? "—")
                .font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
