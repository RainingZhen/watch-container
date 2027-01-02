import SwiftUI

/// 只显示有时间戳的天气。旧版内置的演示行和过期的相对时间都不能当作预报。
struct WeatherView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig
    let isVisible: Bool

    var body: some View {
        let snapshot = WeatherSnapshot(page: page)
        if isVisible, snapshot != nil {
            TimelineView(.everyMinute) { tick in
                content(snapshot, at: tick.date)
            }
        } else {
            content(snapshot, at: .now)
        }
    }

    private func content(_ snapshot: WeatherSnapshot?, at now: Date) -> some View {
        let stale = snapshot?.isStale(at: now) ?? true
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(snapshot?.city ?? "天气").font(layout.titleFont(16))
                if let snapshot {
                    Text(snapshot.timeLabel(at: now))
                        .font(layout.font(10, .medium)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.76))
                }
            }
            .watchHeading()
            if let snapshot, !stale {
                forecast(snapshot)
            } else {
                unavailable(expired: snapshot != nil)
            }
        }
        .foregroundStyle(.white)
        .padding(.top, 11)
        .padding(.horizontal, 8)
        .padding(.bottom, layout.capsuleClearanceValue)
        .background {
            LinearGradient(colors: [stale ? Color(white: 0.18) : Color(red: 0.11, green: 0.36, blue: 0.59),
                                    Color(red: 0.025, green: 0.09, blue: 0.17), .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func forecast(_ weather: WeatherSnapshot) -> some View {
        GeometryReader { area in
            let height = area.size.height
            let gap = min(layout.spacingValue, height * 0.045)
            let compact = height < 145
            VStack(spacing: gap) {
                HStack(spacing: 4) {
                    Text(weather.temperature.replacingOccurrences(of: "°C", with: "°"))
                        .font(layout.titleFont(47, .light))
                        .lineLimit(1).minimumScaleFactor(0.44)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 1) {
                        HStack(spacing: 4) {
                            Image(systemName: symbol(for: weather.condition))
                                .symbolRenderingMode(.multicolor)
                                .accessibilityHidden(true)
                            Text(weather.condition)
                        }
                        .font(layout.font(compact ? 13 : 16, .semibold))
                        Text(weather.range).font(layout.font(compact ? 10 : 12, .medium))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .frame(width: area.size.width * 0.45, alignment: .trailing)
                }
                .padding(.horizontal, 8)
                .frame(height: height * 0.31)
                .accessibilityElement(children: .combine)

                HStack(spacing: 6) {
                    Text("降雨").font(layout.font(12, .semibold))
                        .foregroundStyle(Color(red: 0.59, green: 0.87, blue: 1))
                        .fixedSize()
                    Text(weather.rain).font(layout.font(13, .medium))
                        .lineLimit(2).minimumScaleFactor(0.72)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.horizontal, 9)
                .frame(height: height * 0.2)
                .background(.cyan.opacity(0.15), in: RoundedRectangle(cornerRadius: layout.radius(12)))
                .accessibilityElement(children: .combine)

                VStack(alignment: .leading, spacing: gap * 0.4) {
                    Text("AI 建议").font(layout.font(compact ? 10 : 12, .semibold))
                        .foregroundStyle(Color(red: 0.72, green: 0.81, blue: 1))
                    Text(weather.advice)
                        .font(layout.font(compact ? 12 : 13, .medium))
                        .lineLimit(3).minimumScaleFactor(0.68)
                }
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: layout.radius(14)))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func unavailable(expired: Bool) -> some View {
        VStack(spacing: min(7, layout.spacingValue)) {
            Image(systemName: expired ? "clock.arrow.circlepath" : "cloud.sun.fill")
                .font(layout.font(32)).symbolRenderingMode(.multicolor)
                .accessibilityHidden(true)
            Text(expired ? "天气已过期" : "等待天气更新").font(layout.titleFont(16))
            Text("在总览轻点「更新」").font(layout.font(12)).foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func symbol(for condition: String) -> String {
        if condition.contains("雷") { return "cloud.bolt.rain.fill" }
        if condition.contains("雨夹雪") { return "cloud.sleet.fill" }
        if condition.contains("雪") { return "cloud.snow.fill" }
        if condition.contains("雨") { return "cloud.rain.fill" }
        if condition.contains("雾") || condition.contains("霾") { return "cloud.fog.fill" }
        if condition.contains("多云") { return "cloud.sun.fill" }
        if condition.contains("晴") { return "sun.max.fill" }
        return "cloud.fill"
    }
}
