import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("Oggi", systemImage: "circle.grid.2x2.fill") }
            SleepView()
                .tabItem { Label("Sonno", systemImage: "moon.zzz.fill") }
            LoadView()
                .tabItem { Label("Carico", systemImage: "flame.fill") }
            TrendsView()
                .tabItem { Label("Trend", systemImage: "chart.xyaxis.line") }
            DeviceView()
                .tabItem { Label("Dispositivo", systemImage: "wave.3.right") }
        }
        .tint(VITALTheme.accent)
    }
}
