import SwiftUI
import Charts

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
                        SectionHeading(title: "Baseline personale")
                        Text("VITAL userà una finestra mobile (inizialmente 28 giorni), con requisiti minimi di campionamento e indicazione esplicita della confidenza. Durante la calibrazione eviteremo di mostrare conclusioni troppo sicure.")
                            .font(.system(size: 13)).foregroundStyle(VITALTheme.muted)
                    }
                }
                .padding(18)
            }
        }
    }
}
