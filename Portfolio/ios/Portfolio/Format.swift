import Foundation

/// Money and number formatting. Amounts are shown in the currency of the profile on screen, never converted.
enum Fmt {
    static private(set) var ccy = "INR"
    static private(set) var sym = "₹"

    /// (code, symbol, flag, name) for common currencies; any other ISO code also works.
    static let currencies: [(code: String, sym: String, flag: String, name: String)] = [
        ("INR", "₹", "🇮🇳", "Indian rupee"), ("SGD", "S$", "🇸🇬", "Singapore dollar"), ("USD", "$", "🇺🇸", "US dollar"),
        ("AED", "AED ", "🇦🇪", "UAE dirham"), ("GBP", "£", "🇬🇧", "British pound"), ("EUR", "€", "🇪🇺", "Euro"),
        ("AUD", "A$", "🇦🇺", "Australian dollar"), ("CAD", "C$", "🇨🇦", "Canadian dollar"), ("NZD", "NZ$", "🇳🇿", "New Zealand dollar"),
        ("SAR", "SAR ", "🇸🇦", "Saudi riyal"), ("QAR", "QAR ", "🇶🇦", "Qatari riyal"), ("KWD", "KWD ", "🇰🇼", "Kuwaiti dinar"),
        ("OMR", "OMR ", "🇴🇲", "Omani rial"), ("BHD", "BHD ", "🇧🇭", "Bahraini dinar"), ("MYR", "RM", "🇲🇾", "Malaysian ringgit"),
        ("HKD", "HK$", "🇭🇰", "Hong Kong dollar"), ("JPY", "¥", "🇯🇵", "Japanese yen"), ("CHF", "CHF ", "🇨🇭", "Swiss franc"),
    ]

    static func symbol(_ code: String) -> String {
        if let c = currencies.first(where: { $0.code == code }) { return c.sym }
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = code
        f.locale = Locale(identifier: "en_US")
        let s = f.currencySymbol ?? code
        return s == code ? code + " " : s
    }

    static func flag(_ code: String) -> String { currencies.first(where: { $0.code == code })?.flag ?? "💱" }

    static func name(_ code: String) -> String {
        currencies.first(where: { $0.code == code })?.name ?? (Locale(identifier: "en_US").localizedString(forCurrencyCode: code) ?? code)
    }

    static func setCurrency(_ code: String) {
        ccy = code.isEmpty ? "INR" : code
        sym = symbol(ccy)
    }

    static var mask: String { sym.trimmingCharacters(in: .whitespaces) + " ••••••" }
    static var hidden: Bool { Settings.shared.privacy }

    /// "₹1,24,621" (Indian grouping) or "S$124,621.50" — or the mask in privacy mode.
    static func money(_ v: Double) -> String { hidden ? mask : moneyRaw(v) }

    static func moneyRaw(_ v: Double) -> String {
        let big = abs(v) >= 100000
        if ccy == "INR" { return (v < 0 ? "-" : "") + "₹" + indian(abs(v), decimals: big ? 0 : 2) }
        return (v < 0 ? "-" : "") + sym + grouped(abs(v), decimals: big ? 0 : 2)
    }

    /// Signed amount: "+₹1,234.00" / "-₹1,234.00".
    static func signed(_ v: Double) -> String {
        if hidden { return (v < 0 ? "-" : "+") + mask }
        return (v < 0 ? "-" : "+") + moneyRaw(abs(v))
    }

    /// Price per unit: always two decimals.
    static func price(_ v: Double) -> String {
        if ccy == "INR" { return "₹" + indian(v, decimals: 2) }
        return sym + grouped(v, decimals: 2)
    }

    /// Short amount for charts and tight spaces: ₹12.4L, ₹1.25Cr, S$1.2M.
    static func short(_ v: Double) -> String {
        if hidden { return sym.trimmingCharacters(in: .whitespaces) + "•••" }
        let a = abs(v)
        var s: String
        if ccy != "INR" {
            s = a >= 1e9 ? String(format: "%.2fB", a / 1e9) : a >= 1e6 ? String(format: "%.2fM", a / 1e6)
                : a >= 1e3 ? String(format: "%.1fK", a / 1e3) : String(format: "%.0f", a)
            s = s.replacingOccurrences(of: ".00B", with: "B").replacingOccurrences(of: ".00M", with: "M").replacingOccurrences(of: ".0K", with: "K")
            return (v < 0 ? "-" : "") + sym + s
        }
        s = a >= 1e7 ? String(format: "%.2fCr", a / 1e7) : a >= 1e5 ? String(format: "%.1fL", a / 1e5)
            : a >= 1e3 ? String(format: "%.0fk", a / 1e3) : String(format: "%.0f", a)
        s = s.replacingOccurrences(of: ".00Cr", with: "Cr").replacingOccurrences(of: ".0L", with: "L")
        return (v < 0 ? "-" : "") + "₹" + s
    }

    static func pct(_ v: Double?) -> String {
        guard let v = v, v.isFinite else { return "—" }
        return (v >= 0 ? "+" : "") + String(format: "%.2f", v) + "%"
    }

    static func units(_ v: Double) -> String {
        if hidden { return "•••" }
        if v == v.rounded() { return grouped(v, decimals: 0) }
        return grouped(v, decimals: v >= 100 ? 2 : 3)
    }

    /// 12,34,567.89
    static func indian(_ v: Double, decimals: Int) -> String {
        let s = String(format: "%.\(decimals)f", abs(v))
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        let intPart = String(parts[0])
        let frac = parts.count > 1 ? "." + parts[1] : ""
        var out = intPart
        if intPart.count > 3 {
            let last3 = String(intPart.suffix(3))
            var rest = String(intPart.dropLast(3))
            var groups: [String] = []
            while rest.count > 2 {
                groups.insert(String(rest.suffix(2)), at: 0)
                rest = String(rest.dropLast(2))
            }
            if !rest.isEmpty { groups.insert(rest, at: 0) }
            out = groups.joined(separator: ",") + "," + last3
        }
        return (v < 0 ? "-" : "") + out + frac
    }

    /// 1,234,567.89
    static func grouped(_ v: Double, decimals: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        return f.string(from: NSNumber(value: v)) ?? String(format: "%.\(decimals)f", v)
    }
}
