import SwiftUI

struct LoadView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(VITALPreferenceKeys.maximumHeartRateBPM) private var savedMaximumHeartRateBPM = 0
    @State private var maximumHeartRateInput = ""
    @State private var profileMessage = "Non viene applicata una formula basata sull'età: inserisci un valore misurato o noto."

    private var parsedMaximumHeartRate: Int {
        Int(maximumHeartRateInput) ?? 0
    }

    var body: some View {
        ScreenBackground {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("CARICO")
                            .font(.system(size: 28, weight: .black, design: .rounded))
                            .tracking(2)
                        Text("Attività cardiovascolare e sforzo")
                            .font(.system(size: 12))
                            .foregroundStyle(VITALTheme.muted)
                    }

                    Panel {
                        SectionHeading(
                            title: "Frequenza cardiaca massima",
                            subtitle: "Impostazione personale usata per normalizzare le zone HR."
                        )
                        HStack(spacing: 10) {
                            TextField("Es. 190", text: $maximumHeartRateInput)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .padding(10)
                                .frame(width: 100)
                                .background(VITALTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 10))
                            Text("bpm")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(VITALTheme.muted)
                            Spacer()
                            Button("Salva") {
                                guard (100...240).contains(parsedMaximumHeartRate) else { return }
                                savedMaximumHeartRateBPM = parsedMaximumHeartRate
                                profileMessage = "FC massima salvata sul dispositivo."
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(VITALTheme.accent)
                            .foregroundStyle(.black)
                            .disabled(!(100...240).contains(parsedMaximumHeartRate))
                        }
                        Text(profileMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(VITALTheme.muted)
                    }

                    Panel {
                        SectionHeading(
                            title: "Carico cardiovascolare · Edwards",
                            subtitle: "Calcolato dai campioni HR reali con copertura sufficiente; non è lo Strain WHOOP."
                        )
                        if let result = model.trainingLoadAnalysis {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(String(format: "%.1f", result.edwardsPoints))
                                    .font(.system(size: 54, weight: .bold, design: .rounded))
                                Text("punti")
                                    .font(.system(size: 12))
                                    .foregroundStyle(VITALTheme.muted)
                            }
                            HStack(spacing: 14) {
                                Label("\(result.observedMinutes) minuti", systemImage: "clock")
                                Label("\(result.samplesUsed) campioni", systemImage: "waveform.path")
                            }
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(VITALTheme.accent)
                            Text("FC max usata: \(Int(result.maximumHeartRateBPM)) bpm · copertura dal \(result.firstObservedMinute.formatted(date: .omitted, time: .shortened)) al \(result.lastObservedMinute.formatted(date: .omitted, time: .shortened)).")
                                .font(.system(size: 10))
                                .foregroundStyle(VITALTheme.muted)
                        } else {
                            Text("—")
                                .font(.system(size: 42, weight: .bold, design: .rounded))
                            Text(model.trainingLoadStatus)
                                .font(.system(size: 12))
                                .foregroundStyle(VITALTheme.muted)
                        }
                    }

                    Panel {
                        SectionHeading(title: model.isDemoMode ? "Stima dimostrativa" : "Strain WHOOP")
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(model.today.estimatedStrain.map { String(format: "%.1f", $0) } ?? "—")
                                .font(.system(size: 42, weight: .bold, design: .rounded))
                            Text(model.isDemoMode ? "/ 21 · demo" : "non disponibile")
                                .font(.system(size: 12))
                                .foregroundStyle(VITALTheme.muted)
                        }
                        Text(model.isDemoMode
                             ? "Il valore dimostrativo serve soltanto a sviluppare l'interfaccia. Non è calcolato dal sensore e non replica lo Strain WHOOP."
                             : "VITAL non calcola né replica lo Strain proprietario WHOOP. Il carico Edwards sopra è una metrica indipendente.")
                            .font(.system(size: 12))
                            .foregroundStyle(VITALTheme.muted)
                    }

                    Panel {
                        SectionHeading(title: "Metodo e qualità dei dati")
                        Text("VITAL calcola un carico Edwards sommando il peso della zona cardiaca per ogni minuto osservato. Un minuto viene incluso soltanto con almeno 45 secondi di campioni HR accettati e senza gap superiori a 5 secondi. I minuti incompleti non vengono interpolati.")
                            .font(.system(size: 13))
                            .foregroundStyle(VITALTheme.muted)
                    }
                }
                .padding(18)
            }
        }
        .onAppear {
            maximumHeartRateInput = savedMaximumHeartRateBPM > 0 ? String(savedMaximumHeartRateBPM) : ""
        }
        .onChange(of: savedMaximumHeartRateBPM) { value in
            Task { await model.refreshTrainingLoad(maximumHeartRateBPM: value) }
        }
        .task(id: model.storedSampleCount) {
            await model.refreshTrainingLoad(maximumHeartRateBPM: savedMaximumHeartRateBPM)
        }
    }
}
