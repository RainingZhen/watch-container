import Foundation

/// v8 仍可用通用行显示。按来源的北京时间判断新鲜度，不能用手表拉取时间代替。
struct WeatherSnapshot {
    let city, condition, temperature, range, rain, advice: String
    let updatedAt: Date

    private static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.dateFormat = pattern
        f.isLenient = false
        return f
    }

    init?(page: PageConfig) {
        guard page.type == "weather", let summary = page.subtitle, let rows = page.rows else { return nil }
        let parts = summary.components(separatedBy: " · ")
        func field(_ label: String) -> String? {
            rows.first { $0.label == label }?.value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let format = Self.formatter("yyyy-MM-dd HH:mm")
        guard parts.count == 3, !parts[0].isEmpty, parts[1].hasSuffix("°C"),
              Int(parts[1].dropLast(2)) != nil, parts[2].hasSuffix("°C"),
              let rain = field("降雨"), !rain.isEmpty, let advice = field("AI 建议"), !advice.isEmpty,
              let time = field("更新"), let timestamp = format.date(from: time),
              format.string(from: timestamp) == time else { return nil }
        let temps = parts[2].dropLast(2).split(separator: "~", omittingEmptySubsequences: false)
        guard temps.count == 2, let low = Int(temps[0]), let high = Int(temps[1]), low <= high else { return nil }
        city = page.title
        condition = parts[0]
        temperature = parts[1]
        range = "\(low)° ~ \(high)°"
        self.rain = rain
        self.advice = advice
        updatedAt = timestamp
    }

    func isStale(at now: Date) -> Bool {
        let age = now.timeIntervalSince(updatedAt)
        // 超过两个小时或跨北京时间零点，昨日的预报不再适用。
        return age < -300 || age >= 7200 || !Self.calendar.isDate(now, inSameDayAs: updatedAt)
    }

    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }()

    func timeLabel(at now: Date) -> String {
        if updatedAt.timeIntervalSince(now) > 300 { return "时间异常" }
        if Self.calendar.isDate(now, inSameDayAs: updatedAt) {
            return Self.formatter("HH:mm").string(from: updatedAt) + " 更新"
        }
        return Self.formatter("M月d日 HH:mm").string(from: updatedAt)
    }
}
