import Foundation

public enum Format {
    static let months = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля",
                         "августа", "сентября", "октября", "ноября", "декабря"]

    public static func time(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return two(c.hour ?? 0) + ":" + two(c.minute ?? 0)
    }

    public static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Сегодня" }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) {
            return "Вчера"
        }
        let c = calendar.dateComponents([.day, .month, .year], from: date)
        var result = "\(c.day ?? 1) \(months[(c.month ?? 1) - 1])"
        if c.year != calendar.component(.year, from: now) { result += " \(c.year ?? 0)" }
        return result
    }

    public static func listDate(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return time(date, calendar: calendar) }
        let c = calendar.dateComponents([.day, .month, .year], from: date)
        return two(c.day ?? 1) + "." + two(c.month ?? 1) + "." + two((c.year ?? 0) % 100)
    }

    public static func size(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) Б" }
        let kb = Double(bytes) / 1024
        if kb < 1023.95 { return decimal(kb) + " КБ" }
        return decimal(kb / 1024) + " МБ"
    }

    public static func initials(_ name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    /// Stable across launches, unlike `hashValue`.
    public static func colorIndex(_ id: String, count: Int) -> Int {
        id.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 10007 } % max(count, 1)
    }

    private static func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }

    private static func decimal(_ value: Double) -> String {
        let tenths = Int((value * 10).rounded())
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10),\(tenths % 10)"
    }
}
