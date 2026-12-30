import SwiftUI
import Charts
import VITALCore

struct TrendsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScreenBackground {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("TREND").font(.system(size: 28, weight: .black, design: .rounded)).tracking(2)
                        Text("Come cambiano le tue metriche").font(.system(size: 12)).foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(
                            title: "HRV · RMSSD",
                            subtitle: model.isHistoryDemo ? "Ultimi 8 giorni · dati dimostrativi" : "Storico locale · record non dimostrativi"
                        )
                        Chart(model.history) { item in
                            if let value = item.hrvRMSSDMilliseconds {
                                LineMark(x: .value("Giorno", item.date), y: .value("HRV", value))
                                    .interpolationMethod(.catmullRom)
                                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                                PointMark(x: .value("Giorno", item.date), y: .value("HRV", value))
                                    .symbolSize(25)
                            }
                        }
                        .chartYAxis { AxisMarks(position: .leading) }
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
                        .frame(height: 190)
                        .foregroundStyle(VITALTheme.accent)
                    }
                    Panel {
                        SectionHeading(
                            title: "HRV breve termine",
                            subtitle: "RMSSD calcolata sui campioni RR recenti · finestra mobile di 120 secondi"
                        )
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(model.shortTermHRV.map { String(format: "%.1f", $0.rmssdMilliseconds) } ?? "—")
                                .font(.system(size: 42, weight: .bold, design: .rounded))
                            Text("ms RMSSD")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(VITALTheme.muted)
                            Spacer()
                            if let result = model.shortTermHRV {
                                Text("\(result.intervalCount) RR")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundStyle(VITALTheme.accent)
                            }
                        }
                        Text(model.shortTermHRVStatus)
                            .font(.system(size: 11))
                            .foregroundStyle(VITALTheme.muted)
                        Text("Indicatore sperimentale di breve periodo. Non viene usato come HRV notturna, non aggiorna la readiness e non sostituisce le finestre di recupero validate.")
                            .font(.system(size: 10))
                            .foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(
                            title: "PRV · time domain (5 min)",
                            subtitle: "Statistiche sui soli intervalli RR accettati · finestra di 5 minuti"
                        )
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                            timeDomainMetric(
                                title: "RMSSD",
                                value: model.fiveMinuteHRV.map { String(format: "%.1f", $0.rmssdMilliseconds) } ?? "—",
                                unit: "ms"
                            )
                            timeDomainMetric(
                                title: "SDRR",
                                value: model.fiveMinuteHRV.map { String(format: "%.1f", $0.sdrrMilliseconds) } ?? "—",
                                unit: "ms"
                            )
                            timeDomainMetric(
                                title: "pRR20",
                                value: model.fiveMinuteHRV.map { String(format: "%.1f", $0.pRR20Percent) } ?? "—",
                                unit: "%"
                            )
                            timeDomainMetric(
                                title: "pRR50",
                                value: model.fiveMinuteHRV.map { String(format: "%.1f", $0.pRR50Percent) } ?? "—",
                                unit: "%"
                            )
                            timeDomainMetric(
                                title: "RR medio",
                                value: model.fiveMinuteHRV.map { String(format: "%.0f", $0.meanRRMilliseconds) } ?? "—",
                                unit: "ms"
                            )
                            timeDomainMetric(
                                title: "CVRR",
                                value: model.fiveMinuteHRV.map { String(format: "%.2f", $0.coefficientOfVariationPercent) } ?? "—",
                                unit: "%"
                            )
                            timeDomainMetric(
                                title: "Poincaré SD2",
                                value: model.fiveMinuteHRV.map { String(format: "%.1f", $0.sd2Milliseconds) } ?? "—",
                                unit: "ms"
                            )
                            timeDomainMetric(
                                title: "SD1/SD2",
                                value: model.fiveMinuteHRV.flatMap { $0.sd1Sd2Ratio.map { String(format: "%.2f", $0) } } ?? "—",
                                unit: "×"
                            )
                        }
                        Text(model.fiveMinuteHRVStatus)
                            .font(.system(size: 11))
                            .foregroundStyle(VITALTheme.muted)
                        Text("PRV da intervalli periferici PPG, non HRV derivata da ECG. SD2 e SD1/SD2 derivano dalle coppie RR accettate e continue; SD1 è mantenuto internamente ma non ripetuto perché strettamente collegato a RMSSD. Non è applicata la correzione degli ectopici e queste metriche non alimentano Recovery o Readiness.")
                            .font(.system(size: 10))
                            .foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(
                            title: "Continuità del segnale RR",
                            subtitle: "Diagnostica del flusso · gap massimo 5 secondi"
                        )
                        if let continuity = model.rrContinuityDiagnostics {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(continuity.acceptedIntervalCount)")
                                        .font(.system(size: 24, weight: .bold, design: .rounded))
                                    Text("RR accettati")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(VITALTheme.muted)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(continuity.latestWindowAcceptedIntervalCount)")
                                        .font(.system(size: 24, weight: .bold, design: .rounded))
                                    Text("ultimi 5 min")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(VITALTheme.muted)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(continuity.longestContinuousIntervalCount)")
                                        .font(.system(size: 24, weight: .bold, design: .rounded))
                                    Text("miglior sequenza")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(VITALTheme.muted)
                                }
                            }
                            Text("Sequenza più lunga · \(Int(continuity.longestContinuousDurationSeconds.rounded())) s / \(continuity.longestContinuousIntervalCount) RR")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(VITALTheme.muted)
                            Text("Ultimi 5 min · sequenza continua migliore: \(Int(continuity.latestWindowLongestContinuousDurationSeconds.rounded())) s / \(continuity.latestWindowLongestContinuousIntervalCount) RR · \(continuity.latestWindowIntervalCount) intervalli presenti, \(continuity.rejectedIntervalCount) scartati nell'archivio.")
                                .font(.system(size: 10))
                                .foregroundStyle(VITALTheme.muted)
                        } else {
                            Text("Nessun flusso RR reale disponibile per calcolare la continuità.")
                                .font(.system(size: 11))
                                .foregroundStyle(VITALTheme.muted)
                        }
                        Text("Il PRV a 5 minuti richiede almeno 100 RR accettati, 80 coppie successive e 240 secondi di copertura continua. Questa sezione mostra la copertura osservata: non corregge, interpola o inventa intervalli.")
                            .font(.system(size: 10))
                            .foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(
                            title: "Screening qualità RR",
                            subtitle: "Ricerca non correttiva di intervalli lontani dalla mediana locale"
                        )
                        if let assessment = model.rrQualityAssessment {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(assessment.localOutlierCandidateCount)")
                                    .font(.system(size: 34, weight: .bold, design: .rounded))
                                    .foregroundStyle(assessment.localOutlierCandidateCount > 0 ? VITALTheme.warning : VITALTheme.accent)
                                Text("candidati su \(assessment.assessedIntervalCount) RR valutabili")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(VITALTheme.muted)
                                Spacer()
                            }
                            Text("Intervalli RR accettati: \(assessment.acceptedIntervalCount) · scartati prima dello screening: \(assessment.rejectedIntervalCount) · soglia: \(Int(assessment.thresholdMilliseconds)) ms")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(VITALTheme.muted)
                        } else {
                            Text("Servono almeno 6 intervalli RR accettati e un contesto locale continuo per eseguire lo screening.")
                                .font(.system(size: 11))
                                .foregroundStyle(VITALTheme.muted)
                        }
                        Text("I candidati sono soltanto anomalie statistiche da revisionare: non identificano battiti ectopici o aritmie. VITAL non modifica né interpola i campioni e questo screening non alimenta PRV, Readiness o carico.")
                            .font(.system(size: 10))
                            .foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(
                            title: "Baseline personale",
                            subtitle: "Finestra mobile · ultimi 28 giorni completati"
                        )
                        let coverage = BaselineCalculator.assess(
                            from: model.history,
                            endingBefore: .now
                        )
                        baselineCoverageRow(title: "HRV · RMSSD", coverage: coverage.hrvRMSSD)
                        baselineCoverageRow(title: "FC a riposo", coverage: coverage.restingHeartRate)
                        baselineCoverageRow(title: "Frequenza respiratoria", coverage: coverage.respiratoryRate)
                        Text("Ogni metrica usa soltanto giornate reali e valide. Servono almeno 7 giorni per costruire una baseline; 14 e 21 giorni aumentano il livello di confidenza dichiarato. La confidenza descrive la copertura, non la precisione clinica del sensore.")
                            .font(.system(size: 10))
                            .foregroundStyle(VITALTheme.muted)
                    }
                }
                .padding(18)
            }
        }
    }

    private func baselineCoverageRow(title: String, coverage: MetricBaselineCoverage) -> some View {
        let status = coverage.isReady
            ? "\(coverage.sampleCount)/\(coverage.windowDays) giorni · baseline disponibile"
            : "\(coverage.sampleCount)/\(coverage.windowDays) giorni · ne servono almeno 7"
        let confidenceLabel: String
        switch coverage.confidence {
        case .low: confidenceLabel = "Iniziale"
        case .medium: confidenceLabel = "Media"
        case .high: confidenceLabel = "Alta"
        }

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(status)
                    .font(.system(size: 10))
                    .foregroundStyle(VITALTheme.muted)
            }
            Spacer()
            Text(coverage.isReady ? confidenceLabel : "Calibrazione")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(coverage.isReady ? VITALTheme.accent : VITALTheme.warning)
        }
        .padding(.vertical, 5)
    }

    private func timeDomainMetric(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(VITALTheme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                Text(unit)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(VITALTheme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
