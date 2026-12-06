import Foundation

public enum DateTimeEvaluator {
    private static let cities = Dictionary(TimeZone.knownTimeZoneIdentifiers.compactMap { id -> (String, String)? in
        guard let city = id.split(separator: "/").last else { return nil }
        return (city.lowercased().replacingOccurrences(of: "_", with: " "), id)
    }, uniquingKeysWith: { first, _ in first })

    private static func zone(_ text: Substring) -> TimeZone? {
        let name = String(text)
        let offsets = ["est": -5, "edt": -4, "cst": -6, "cdt": -5, "mst": -7, "mdt": -6,
                       "pst": -8, "pdt": -7, "cet": 1, "cest": 2, "utc": 0, "gmt": 0]
        if let hours = offsets[name] { return TimeZone(secondsFromGMT: hours * 3600) }
        return cities[name].flatMap(TimeZone.init(identifier:))
    }

    public static func evaluate(_ input: String, now: Date = .now, localZone: TimeZone = .current) -> String? {
        guard input.utf8.prefix(257).count <= 256, input.contains(" "),
              let first = input.first, first.isLetter || first.isNumber else { return nil }
        let text = input.lowercased()
        guard text.hasPrefix("now in ") || text.hasPrefix("time in ") || text.hasPrefix("unix ")
                || text.hasPrefix("today ") || text.hasPrefix("days until ")
                || (first.isNumber && (text.contains("am ") || text.contains("pm "))) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = localZone
        func format(_ date: Date, timeZone: TimeZone, pattern: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = pattern
            return formatter.string(from: date)
        }
        if text.hasPrefix("now in ") || text.hasPrefix("time in ") {
            let city = text.dropFirst(text.hasPrefix("now") ? 7 : 8)
            guard let tz = zone(city) else { return nil }
            return format(now, timeZone: tz, pattern: "HH:mm zzz")
        }
        if text.hasPrefix("unix "), let seconds = Int64(text.dropFirst(5)), (-62135596800...253402300799).contains(seconds) {
            return format(Date(timeIntervalSince1970: Double(seconds)), timeZone: .gmt, pattern: "yyyy-MM-dd HH:mm 'UTC'")
        }
        if text.hasPrefix("today "), let m = text.wholeMatch(of: /today ([+-]) ([0-9]{1,6}) days?/),
           let n = Int(m.2), let date = calendar.date(byAdding: .day, value: m.1 == "+" ? n : -n, to: now) {
            return format(date, timeZone: localZone, pattern: "yyyy-MM-dd")
        }
        if text.hasPrefix("days until "), let match = text.wholeMatch(of: /days until ([a-z]{3,9}) ([0-9]{1,2})/),
           let day = Int(match.2), (1...31).contains(day) {
            let months = ["january","february","march","april","may","june","july","august","september","october","november","december"]
            guard let i = months.firstIndex(where: { $0 == match.1 || $0.prefix(3) == match.1 }) else { return nil }
            let today = calendar.startOfDay(for: now)
            let year = calendar.component(.year, from: today)
            for offset in 0...8 {
                guard let date = calendar.date(from: DateComponents(year: year + offset, month: i + 1, day: day)),
                      calendar.component(.month, from: date) == i + 1, date >= today else { continue }
                if let days = calendar.dateComponents([.day], from: today, to: date).day { return "\(days) days" }
            }
        }
        if first.isNumber, text.contains(" in "),
           let match = text.wholeMatch(of: /([0-9]{1,2})(?::([0-9]{2}))?(am|pm) ([a-z ]+) in ([a-z ]+)/),
           let hour = Int(match.1), (1...12).contains(hour), let source = zone(match.4), let target = zone(match.5) {
            let minute = match.2.flatMap { Int($0) } ?? 0
            guard minute < 60 else { return nil }
            calendar.timeZone = source
            let h = hour % 12 + (match.3 == "pm" ? 12 : 0)
            var components = calendar.dateComponents([.year, .month, .day], from: now)
            components.hour = h
            components.minute = minute
            components.second = 0
            guard let date = calendar.date(from: components) else { return nil }
            return format(date, timeZone: target, pattern: "HH:mm zzz")
        }
        return nil
    }
}
