import SwiftUI

struct LoadView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScreenBackground {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("CARICO").font(.system(size: 28, weight: .black, design: .rounded)).tracking(2)
                        Text("Attività cardiovascolare e sforzo").font(.system(size: 12)).foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(title: model.isDemoMode ? "Stima dimostrativa" : "Carico registrato")
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(model.today.estimatedStrain.map { String(format: "%.1f", $0) } ?? "—")
                                .font(.system(size: 54, weight: .bold, design: .rounded))
                            Text(model.isDemoMode ? "/ 21 · placeholder" : "non ancora calcolato")
                                .font(.system(size: 12)).foregroundStyle(VITALTheme.muted)
                        }
                        Text(model.isDemoMode
                             ? "Questo valore è un dato dimostrativo usato soltanto per sviluppare l'interfaccia. Non è calcolato dal sensore e non replica lo Strain WHOOP."
                             : "Il carico non è ancora calcolato dai dati WHOOP disponibili. VITAL non replica lo Strain proprietario.")
                            .font(.system(size: 12)).foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(title: "Motore di carico")
                        Text("Il primo algoritmo implementato calcola un carico a zone ponderate (Edwards). In seguito confronteremo TRIMP, carico giornaliero e cronico, recupero e risposta individuale prima di scegliere una metrica definitiva.")
                            .font(.system(size: 13)).foregroundStyle(VITALTheme.muted)
                    }
                }
                .padding(18)
            }
        }
    }
}
