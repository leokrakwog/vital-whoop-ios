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
