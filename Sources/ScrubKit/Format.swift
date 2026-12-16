import Foundation

public enum Format {
    /// 1536 → "1.5 KB", base 1000 like Finder.
    public static func bytes(_ n: Int64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = Double(n)
        var i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        return i == 0 ? "\(n) B" : String(format: v >= 100 ? "%.0f %@" : "%.1f %@", v, units[i])
    }

    /// "30d", "2w", "6m", "1y" → seconds. Plain numbers are days.
    public static func age(_ s: String) -> TimeInterval? {
        guard let last = s.last else { return nil }
        let unit: Double
        var digits = s
        switch last {
        case "d": unit = 86_400; digits.removeLast()
        case "w": unit = 7 * 86_400; digits.removeLast()
        case "m": unit = 30 * 86_400; digits.removeLast()
        case "y": unit = 365 * 86_400; digits.removeLast()
        default: unit = 86_400
        }
        guard let n = Double(digits), n >= 0 else { return nil }
        return n * unit
    }

    /// "/Users/ada/code/shop" → "~/code/shop".
    public static func path(_ p: String, home: String) -> String {
        p == home ? "~" : p.hasPrefix(home + "/") ? "~" + p.dropFirst(home.count) : p
    }

    public static func days(_ t: TimeInterval) -> String {
        let d = Int(t / 86_400)
        return d == 0 ? "today" : d == 1 ? "1 day" : "\(d) days"
    }
}
