import SwiftUI
import VITALCore

struct MetricCard: View {
    let title: String
    let value: String
    let caption: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(title.uppercased())
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .foregroundStyle(VITALTheme.muted)
                Spacer(minLength: 0)
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(caption)
                .font(.system(size: 10))
                .foregroundStyle(VITALTheme.muted)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(VITALTheme.surface, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 2).fill(tint.opacity(0.9)).frame(width: 28, height: 3).padding(.leading, 15).padding(.top, 0)
        }
    }
}

struct SleepStageBar: View {
    let stages: [VITALCore.SleepStageSegment]
    private let stageColors: [VITALCore.SleepStage: Color] = [
        .deep: Color(red: 0.38, green: 0.48, blue: 0.98),
        .light: VITALTheme.secondaryAccent,
        .rem: VITALTheme.accent,
        .awake: VITALTheme.warning
    ]

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 3) {
                ForEach(stages) { segment in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(stageColors[segment.stage] ?? VITALTheme.muted)
                        .frame(width: geometry.size.width * segment.durationMinutes / max(totalDuration, 1))
                }
            }
        }
        .frame(height: 11)
        .clipShape(Capsule())
    }

    private var totalDuration: Double { stages.reduce(0) { $0 + $1.durationMinutes } }
}

struct StageLegend: View {
    let name: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(name).font(.system(size: 8, weight: .medium)).foregroundStyle(VITALTheme.muted)
        }
    }
}
