import Foundation

/// Holding types — the same numbers the Android app saves, so backups move between the two.
enum AT {
    static let ulip = 0, mf = 1, stock = 2, index = 3, other = 4, loan = 5
}

let OTHER_KINDS = ["Fixed deposit", "Recurring deposit", "PPF", "EPF", "NPS", "Gold / SGB", "Real estate",
                   "Savings / cash", "Bonds", "Other"]
let LOAN_KINDS = ["Home loan", "Car loan", "Personal loan", "Education loan", "Credit card", "Other loan"]

/// Dates are stored as "epoch days" (days since 1 Jan 1970), exactly like the Android app.
enum Day {
    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }()

    /// The calendar date of `date` in a time zone, as an epoch day.
    static func of(_ date: Date, in tz: TimeZone = .current) -> Int {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        let k = c.dateComponents([.year, .month, .day], from: date)
        let u = utc.date(from: DateComponents(year: k.year, month: k.month, day: k.day)) ?? date
        return Int((u.timeIntervalSince1970 / 86400).rounded(.down))
    }

    static var today: Int { of(Date()) }

    static func date(_ d: Int) -> Date { Date(timeIntervalSince1970: Double(d) * 86400) }

    /// "2026-11-26" → epoch day
    static func parse(_ s: String) -> Int? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let u = utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return nil }
        return Int((u.timeIntervalSince1970 / 86400).rounded(.down))
    }

    /// "26-11-2026" (mfapi.in) → epoch day
    static func parseDMY(_ s: String) -> Int? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let u = utc.date(from: DateComponents(year: p[2], month: p[1], day: p[0])) else { return nil }
        return Int((u.timeIntervalSince1970 / 86400).rounded(.down))
    }

    static func iso(_ d: Int) -> String {
        let k = utc.dateComponents([.year, .month, .day], from: date(d))
        return String(format: "%04d-%02d-%02d", k.year ?? 1970, k.month ?? 1, k.day ?? 1)
    }

    static func addMonths(_ d: Int, _ m: Int) -> Int {
        guard let x = utc.date(byAdding: .month, value: m, to: date(d)) else { return d }
        return Int((x.timeIntervalSince1970 / 86400).rounded(.down))
    }

    /// Whole months from a to b (like Java's ChronoUnit.MONTHS.between).
    static func monthsBetween(_ a: Int, _ b: Int) -> Int {
        let x = utc.dateComponents([.year, .month, .day], from: date(a))
        let y = utc.dateComponents([.year, .month, .day], from: date(b))
        var m = ((y.year ?? 0) * 12 + (y.month ?? 0)) - ((x.year ?? 0) * 12 + (x.month ?? 0))
        if m > 0 && (y.day ?? 0) < (x.day ?? 0) { m -= 1 } else if m < 0 && (y.day ?? 0) > (x.day ?? 0) { m += 1 }
        return m
    }

    private static let labelFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d MMM yyyy"
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.locale = Locale(identifier: "en_GB")
        return f
    }()

    static func label(_ d: Int) -> String { labelFmt.string(from: date(d)) }
}

struct Txn {
    static let buy = 0, sell = 1, div = 2
    var day: Int
    var kind: Int
    var units: Double
    var price: Double
    var amount: Double
    var sip: Bool
    var note: String
}

struct Sip {
    var amount: Double
    var dom: Int
    var start: Int
    var end: Int
    var lastApplied: Int
}

/// One holding (or index / watchlist item). A class, so screens and the refresher share the same object.
final class Asset: Identifiable {
    let id = UUID()
    var type: Int
    var name: String
    var code = ""          // MF scheme code or Yahoo symbol (RELIANCE.NS)
    var platform = ""      // Zerodha, Groww, SBI Life …
    var owner = ""         // family member ("" = Me)
    var category = ""
    var kind = ""          // Fixed deposit, PPF, Home loan …
    var currency = ""      // trading currency of a quoted stock
    var navSymbol = ""     // ULIP: Yahoo symbol for online NAVs
    var navUrl = ""        // ULIP: web page with the NAV (read by the Android app)
    var principal = 0.0, rate = 0.0, baseValue = 0.0
    var start = 0, maturity = 0, baseDay = 0
    var units = 0.0
    var invested = 0.0
    var hidden = false
    var watch = false
    var targetAbove = 0.0, targetBelow = 0.0
    var fetchedAt = 0
    var error: String?
    var txns: [Txn] = []
    var sips: [Sip] = []
    var realised = 0.0, dividends = 0.0
    /// Fields this version doesn't know about, kept so a round trip through the iPhone loses nothing.
    var extra: [String: Any] = [:]

    private(set) var days: [Int] = []
    private(set) var vals: [Double] = []

    init(type: Int, name: String) {
        self.type = type
        self.name = name
    }

    // ---------------------------------------------------------------- prices
    /// Index of the last price on or before `d`.
    func floorIndex(_ d: Int) -> Int? {
        var lo = 0, hi = days.count - 1, ans: Int? = nil
        while lo <= hi {
            let mid = (lo + hi) / 2
            if days[mid] <= d { ans = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return ans
    }

    func put(_ d: Int, _ v: Double) {
        if let i = floorIndex(d) {
            if days[i] == d { vals[i] = v; return }
            days.insert(d, at: i + 1); vals.insert(v, at: i + 1)
        } else {
            days.insert(d, at: 0); vals.insert(v, at: 0)
        }
    }

    func hasPrice(on d: Int) -> Bool {
        if let i = floorIndex(d) { return days[i] == d }
        return false
    }

    var priceCount: Int { days.count }
    var firstPrice: Double? { vals.first }
    var latest: (day: Int, v: Double)? { days.isEmpty ? nil : (days[days.count - 1], vals[vals.count - 1]) }
    var previous: (day: Int, v: Double)? { days.count < 2 ? nil : (days[days.count - 2], vals[vals.count - 2]) }

    func priceOn(_ d: Int) -> Double? {
        guard let i = floorIndex(d) else { return nil }
        return vals[i]
    }

    /// Prices from `from` (epoch day) onwards.
    func points(from: Int) -> [(Int, Double)] {
        var out: [(Int, Double)] = []
        for i in 0..<days.count where days[i] >= from { out.append((days[i], vals[i])) }
        return out
    }

    var allDays: [Int] { days }
    var pricePairs: [(Int, Double)] { Array(zip(days, vals)) }

    func changeOver(_ n: Int) -> Double? {
        guard let l = latest, let i = floorIndex(l.day - n), days[i] != l.day, vals[i] > 0 else { return nil }
        return (l.v / vals[i] - 1) * 100
    }

    var lastChangePct: Double? {
        guard let l = latest, let p = previous, p.v > 0 else { return nil }
        return (l.v / p.v - 1) * 100
    }

    var value: Double { (latest?.v ?? 0) * units }

    var lastChangeValue: Double {
        guard let l = latest, let p = previous else { return 0 }
        return (l.v - p.v) * units
    }

    var held: Bool { units > 0 && latest != nil }
    var manual: Bool { type == AT.other || type == AT.loan }
    var isRd: Bool { type == AT.other && kind == "Recurring deposit" }
    var isDeposit: Bool { type == AT.other && (kind == "Fixed deposit" || kind == "Recurring deposit") }
    var hasLedger: Bool { !txns.isEmpty }

    var fetchCode: String { type == AT.ulip ? (!navSymbol.isEmpty ? navSymbol : navUrl) : code }

    var ownerOrDefault: String {
        let o = owner.trimmingCharacters(in: .whitespaces)
        return o.isEmpty ? "Me" : o
    }

    var platformOrDefault: String {
        let p = platform.trimmingCharacters(in: .whitespaces)
        if !p.isEmpty { return p }
        return type == AT.ulip ? "SBI Life" : manual ? (kind.isEmpty ? "Other" : kind) : "Unassigned"
    }

    // ---------------------------------------------------------------- transactions (FIFO, as on Android)
    func recompute() {
        if txns.isEmpty { realised = 0; dividends = 0; return }
        let l = txns.sorted { $0.day != $1.day ? $0.day < $1.day : $0.kind < $1.kind }
        var lots: [(u: Double, cpu: Double)] = []
        var real = 0.0, div = 0.0
        for t in l {
            if t.kind == Txn.buy {
                lots.append((t.units, t.units > 0 ? t.amount / t.units : 0))
            } else if t.kind == Txn.sell {
                var left = t.units, costOut = 0.0
                while left > 1e-9 && !lots.isEmpty {
                    let take = min(left, lots[0].u)
                    costOut += take * lots[0].cpu
                    lots[0].u -= take
                    left -= take
                    if lots[0].u <= 1e-9 { lots.removeFirst() }
                }
                real += t.amount - costOut
            } else if t.kind == Txn.div {
                div += t.amount
            }
        }
        var u = 0.0, c = 0.0
        for lot in lots { u += lot.u; c += lot.u * lot.cpu }
        units = (u * 1e6).rounded() / 1e6
        invested = c
        realised = real
        dividends = div
    }

    func unitsOn(_ d: Int) -> Double {
        if txns.isEmpty { return units }
        var u = 0.0
        for t in txns where t.day <= d {
            if t.kind == Txn.buy { u += t.units } else if t.kind == Txn.sell { u -= t.units }
        }
        return max(0, u)
    }

    // ---------------------------------------------------------------- deposits and other assets
    func rdMonths(_ day: Int) -> Int {
        if start <= 0 { return 0 }
        let total = maturity > start ? Day.monthsBetween(start, maturity) : Int.max
        if day < start { return 0 }
        let k = Day.monthsBetween(start, day) + 1
        return max(0, min(k, total))
    }

    /// Value of an FD (quarterly compounding), an RD, or a balance growing at `rate` since the last update.
    func accruedOn(_ day: Int) -> Double {
        if isRd && principal > 0 && start > 0 {
            let end = maturity > 0 ? min(day, maturity) : day
            let k = rdMonths(end == maturity ? maturity - 1 : end)
            var v = 0.0
            for i in 0..<max(0, k) {
                let paid = Day.addMonths(start, i)
                let months = Day.monthsBetween(paid, end)
                let extra = Double(max(0, end - Day.addMonths(paid, months))) / 30.4375
                v += principal * pow(1 + rate / 400.0, (Double(max(0, months)) + extra) / 3.0)
            }
            return v
        }
        if type == AT.other && kind == "Fixed deposit" && principal > 0 && start > 0 {
            let end = maturity > 0 ? min(day, maturity) : day
            let yrs = Double(max(0, end - start)) / 365.0
            return principal * pow(1 + rate / 400.0, 4 * yrs)
        }
        if baseDay > 0 && rate > 0 && type == AT.other {
            return baseValue * pow(1 + rate / 100.0, Double(max(0, day - baseDay)) / 365.0)
        }
        return baseValue
    }

    /// Fills the value series of an FD / PPF / loan style holding up to today (monthly points).
    func accrue(_ today: Int) {
        if !manual { return }
        let from = isDeposit && start > 0 ? start : baseDay
        if from <= 0 { return }
        if !isDeposit && rate <= 0 {
            if baseDay > 0 { put(baseDay, baseValue) }
            return
        }
        if isRd { invested = principal * Double(rdMonths(maturity > 0 ? min(today, maturity - 1) : today)) }
        var d = from
        var guardN = 0
        while d < today && guardN < 1200 {
            if !hasPrice(on: d) { put(d, accruedOn(d)) }
            d = Day.addMonths(d, 1)
            guardN += 1
        }
        put(today, accruedOn(today))
        if units <= 0 { units = 1 }
    }
}
