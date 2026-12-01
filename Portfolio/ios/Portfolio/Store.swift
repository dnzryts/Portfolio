import Foundation
import SwiftUI

/// All holdings, saved as JSON in the same format as the Android app (so backups work both ways).
final class Store: ObservableObject {
    static let shared = Store()

    /// Bumped on every change so screens redraw.
    @Published var rev = 0
    @Published var busy = false
    @Published var done = 0
    @Published var total = 0
    /// Family member on screen: nil = everyone, "@SGD" = everyone using that currency.
    @Published var ownerFilter: String? {
        didSet {
            Settings.shared.owner = ownerFilter ?? ""
            Fmt.setCurrency(viewCcy)
            historyCache.removeAll()
        }
    }

    var assets: [Asset] = []
    var indices: [Asset] = []
    var ownerCcy: [String: String] = [:]
    var ulipInvested = 0.0
    var refreshedAt = 0          // milliseconds since 1970
    private var policies: [Any] = []
    private var extra: [String: Any] = [:]
    private var historyCache: [String: [(Int, Double)]] = [:]

    static let defaultIndices: [(String, String)] = [("^NSEI", "Nifty 50"), ("^BSESN", "Sensex"), ("^NSEBANK", "Nifty Bank"),
                                                     ("^CNXIT", "Nifty IT"), ("^NSMIDCP", "Nifty Next 50")]

    private var file: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("portfolio.json")
    }

    init() {
        if let d = try? Data(contentsOf: file), (try? load(json: d)) != nil {
            // loaded
        } else {
            addDefaultIndices()
        }
        let o = Settings.shared.owner
        ownerFilter = o.isEmpty ? nil : o
        if let f = ownerFilter, !f.hasPrefix("@"), !owners.contains(where: { $0.caseInsensitiveCompare(f) == .orderedSame }) {
            ownerFilter = nil
        }
        Fmt.setCurrency(viewCcy)
        accrueAll()
    }

    private func addDefaultIndices() {
        indices = Store.defaultIndices.map { d in
            let a = Asset(type: AT.index, name: d.1)
            a.code = d.0
            return a
        }
    }

    /// Call after any change: saves and redraws.
    func changed(save doSave: Bool = true) {
        historyCache.removeAll()
        if doSave { save() }
        rev += 1
    }

    // ---------------------------------------------------------------- JSON (Android-compatible)
    func save() {
        guard let d = try? toJSON() else { return }
        try? d.write(to: file, options: .atomic)
    }

    func toJSON() throws -> Data {
        var o = extra
        o["version"] = 2
        if !ownerCcy.isEmpty { o["ownerCcy"] = ownerCcy } else { o.removeValue(forKey: "ownerCcy") }
        o["ulipInvested"] = ulipInvested
        o["refreshedAt"] = refreshedAt
        o["assets"] = assets.map { Store.encode($0) }
        o["policies"] = policies
        o["indices"] = indices.map { Store.encode($0) }
        return try JSONSerialization.data(withJSONObject: o, options: [])
    }

    private static func encode(_ a: Asset) -> [String: Any] {
        var o = a.extra
        o["type"] = a.type
        o["name"] = a.name
        o["code"] = a.code
        o["platform"] = a.platform
        if !a.owner.isEmpty { o["owner"] = a.owner }
        if !a.currency.isEmpty { o["ccy"] = a.currency }
        if !a.navSymbol.isEmpty { o["nav"] = a.navSymbol }
        if !a.navUrl.isEmpty { o["navUrl"] = a.navUrl }
        if !a.category.isEmpty { o["cat"] = a.category }
        if a.manual {
            o["kind"] = a.kind; o["principal"] = a.principal; o["rate"] = a.rate
            o["start"] = a.start; o["maturity"] = a.maturity; o["baseValue"] = a.baseValue; o["baseDay"] = a.baseDay
        }
        o["units"] = a.units
        o["invested"] = a.invested
        o["hidden"] = a.hidden
        o["watch"] = a.watch
        o["tAbove"] = a.targetAbove
        o["tBelow"] = a.targetBelow
        o["fetchedAt"] = a.fetchedAt
        o["prices"] = a.pricePairs.map { p -> [Any] in [Day.iso(p.0), p.1] }
        if !a.txns.isEmpty {
            o["txns"] = a.txns.map { t -> [Any] in [Day.iso(t.day), t.kind, t.units, t.price, t.amount, t.sip, t.note] }
        } else { o.removeValue(forKey: "txns") }
        if !a.sips.isEmpty {
            o["sips"] = a.sips.map { s -> [Any] in [s.amount, s.dom, s.start, s.end, s.lastApplied] }
        } else { o.removeValue(forKey: "sips") }
        return o
    }

    /// Replaces everything with a backup (Android "Share backup" text, or a decrypted .ppbk file).
    func load(json: Data) throws {
        guard let o = try JSONSerialization.jsonObject(with: json) as? [String: Any] else { throw StoreError.notBackup }
        var list: [Asset] = []
        var idx: [Asset] = []
        if let arr = o["assets"] as? [[String: Any]] {
            for ao in arr { if let a = Store.decode(ao) { list.append(a) } }
            if let ia = o["indices"] as? [[String: Any]] { for ao in ia { if let a = Store.decode(ao) { idx.append(a) } } }
            ulipInvested = J.num(o["ulipInvested"])
            refreshedAt = J.int(o["refreshedAt"])
        } else if let arr = o["funds"] as? [[String: Any]] {      // ULIP Tracker 1.0 backups
            for fo in arr {
                let a = Asset(type: AT.ulip, name: J.str(fo["name"]))
                a.units = J.num(fo["units"])
                a.hidden = J.bool(fo["hidden"])
                Store.readPrices(a, fo["navs"])
                list.append(a)
            }
            ulipInvested = J.num(o["invested"])
        } else {
            throw StoreError.notBackup
        }
        ownerCcy = [:]
        if let oc = o["ownerCcy"] as? [String: Any] { for (k, v) in oc { ownerCcy[k] = J.str(v, "INR") } }
        policies = o["policies"] as? [Any] ?? []
        var rest = o
        for k in ["version", "ownerCcy", "ulipInvested", "refreshedAt", "assets", "policies", "indices", "funds", "invested"] { rest.removeValue(forKey: k) }
        extra = rest
        assets = list
        if !idx.isEmpty { indices = idx } else if indices.isEmpty { addDefaultIndices() }
        historyCache.removeAll()
    }

    private static func decode(_ ao: [String: Any]) -> Asset? {
        guard ao["type"] != nil else { return nil }
        let a = Asset(type: J.int(ao["type"]), name: J.str(ao["name"]))
        a.code = J.str(ao["code"])
        a.platform = J.str(ao["platform"])
        a.owner = J.str(ao["owner"])
        a.currency = J.str(ao["ccy"])
        a.navSymbol = J.str(ao["nav"])
        a.navUrl = J.str(ao["navUrl"])
        a.category = J.str(ao["cat"])
        a.kind = J.str(ao["kind"])
        a.principal = J.num(ao["principal"]); a.rate = J.num(ao["rate"])
        a.start = J.int(ao["start"]); a.maturity = J.int(ao["maturity"])
        a.baseValue = J.num(ao["baseValue"]); a.baseDay = J.int(ao["baseDay"])
        a.units = J.num(ao["units"])
        a.invested = J.num(ao["invested"])
        a.hidden = J.bool(ao["hidden"])
        a.watch = J.bool(ao["watch"])
        a.targetAbove = J.num(ao["tAbove"])
        a.targetBelow = J.num(ao["tBelow"])
        a.fetchedAt = J.int(ao["fetchedAt"])
        readPrices(a, ao["prices"])
        if let tx = ao["txns"] as? [[Any]] {
            for q in tx where q.count >= 5 {
                guard let d = Day.parse(J.str(q[0])) else { continue }
                let sip = q.count > 5 ? J.bool(q[5]) : false
                let note = q.count > 6 ? J.str(q[6]) : ""
                a.txns.append(Txn(day: d, kind: J.int(q[1]), units: J.num(q[2]), price: J.num(q[3]), amount: J.num(q[4]), sip: sip, note: note))
            }
        }
        if let sp = ao["sips"] as? [[Any]] {
            for q in sp where q.count >= 5 {
                a.sips.append(Sip(amount: J.num(q[0]), dom: J.int(q[1]), start: J.int(q[2]), end: J.int(q[3]), lastApplied: J.int(q[4])))
            }
        }
        a.txns.sort { $0.day != $1.day ? $0.day < $1.day : $0.kind < $1.kind }
        a.recompute()
        var rest = ao
        for k in ["type", "name", "code", "platform", "owner", "ccy", "nav", "navUrl", "cat", "kind", "principal", "rate", "start", "maturity",
                  "baseValue", "baseDay", "units", "invested", "hidden", "watch", "tAbove", "tBelow", "fetchedAt", "prices", "txns", "sips"] {
            rest.removeValue(forKey: k)
        }
        a.extra = rest
        return a
    }

    private static func readPrices(_ a: Asset, _ h: Any?) {
        guard let arr = h as? [[Any]] else { return }
        for p in arr where p.count >= 2 {
            if let d = Day.parse(J.str(p[0])) { a.put(d, J.num(p[1])) }
        }
    }

    // ---------------------------------------------------------------- family and currency (no conversion)
    func ccyOf(_ owner: String?) -> String {
        let k = ((owner ?? "").trimmingCharacters(in: .whitespaces).isEmpty ? "Me" : owner!.trimmingCharacters(in: .whitespaces)).lowercased()
        let c = ownerCcy[k] ?? ""
        return c.isEmpty ? "INR" : c
    }

    func setCcy(_ owner: String, _ code: String) {
        let k = (owner.trimmingCharacters(in: .whitespaces).isEmpty ? "Me" : owner.trimmingCharacters(in: .whitespaces)).lowercased()
        if code == "INR" { ownerCcy.removeValue(forKey: k) } else { ownerCcy[k] = code }
        Fmt.setCurrency(viewCcy)
        changed()
    }

    var owners: [String] {
        var out = ["Me"]
        for a in assets {
            let o = a.ownerOrDefault
            if !out.contains(where: { $0.caseInsensitiveCompare(o) == .orderedSame }) { out.append(o) }
        }
        return out
    }

    var currencies: [String] {
        var out = [ccyOf("Me")]
        for o in owners { let c = ccyOf(o); if !out.contains(c) { out.append(c) } }
        return out
    }

    var mixed: Bool { currencies.count > 1 }

    var viewCcy: String {
        guard let f = ownerFilter else { return ccyOf("Me") }
        if f.hasPrefix("@") { return String(f.dropFirst()) }
        return ccyOf(f)
    }

    private func ownerOk(_ a: Asset) -> Bool {
        guard let f = ownerFilter else { return !mixed || ccyOf(a.ownerOrDefault) == ccyOf("Me") }
        if f.hasPrefix("@") { return ccyOf(a.ownerOrDefault) == String(f.dropFirst()) }
        return a.ownerOrDefault.caseInsensitiveCompare(f) == .orderedSame
    }

    var filterLabel: String {
        guard let f = ownerFilter else { return mixed ? "Everyone · " + Fmt.symbol(ccyOf("Me")).trimmingCharacters(in: .whitespaces) : "Everyone" }
        if f.hasPrefix("@") { return "Everyone · " + Fmt.symbol(String(f.dropFirst())).trimmingCharacters(in: .whitespaces) }
        return f
    }

    // ---------------------------------------------------------------- what's on screen
    /// Holdings (not loans) of a type, or all types when nil.
    func visible(_ type: Int?) -> [Asset] {
        assets.filter { !$0.hidden && !$0.watch && ownerOk($0) && (type == nil ? $0.type != AT.loan : $0.type == type!) }
    }

    var loans: [Asset] { assets.filter { $0.type == AT.loan && !$0.hidden && ownerOk($0) } }
    var watchlist: [Asset] { assets.filter { $0.watch && !$0.hidden } }

    var platforms: [String] {
        var out: [String] = []
        for a in visible(nil) {
            let p = a.platformOrDefault
            if !out.contains(where: { $0.caseInsensitiveCompare(p) == .orderedSame }) { out.append(p) }
        }
        return out
    }

    func visiblePlatform(_ p: String) -> [Asset] {
        visible(nil).filter { $0.platformOrDefault.caseInsensitiveCompare(p) == .orderedSame }
    }

    /// Cost and the current value of the holdings that have a cost. ULIP falls back to the whole-policy amount.
    func costAndValue(_ l: [Asset]) -> (cost: Double, value: Double) {
        var cost = 0.0, val = 0.0, ulipVal = 0.0
        let ulipHasCost = assets.contains { $0.type == AT.ulip && $0.invested > 0 }
        var anyUlip = false
        for a in l where a.held {
            if a.type == AT.ulip && !ulipHasCost { anyUlip = true; ulipVal += a.value; continue }
            if a.invested <= 0 { continue }
            cost += a.invested
            val += a.value
        }
        if anyUlip && ulipInvested > 0 {
            let allUlip = visible(AT.ulip).reduce(0) { $0 + $1.value }
            if abs(allUlip - ulipVal) < 0.5 { cost += ulipInvested; val += ulipVal }
        }
        return (cost, val)
    }

    /// Value of these holdings on each past day (last known price carried forward).
    func valueHistory(_ l: [Asset], key: String) -> [(Int, Double)] {
        if let hit = historyCache[key] { return hit }
        let held = l.filter { $0.priceCount > 0 && ($0.held || $0.hasLedger) }
        var out: [(Int, Double)] = []
        if held.isEmpty { historyCache[key] = out; return out }
        var daySet = Set<Int>()
        for a in held { for d in a.allDays { daySet.insert(d) } }
        let days = daySet.sorted()
        var first = Int.max
        var allLedger = true
        for a in held {
            if a.hasLedger { first = min(first, a.txns[0].day) } else { allLedger = false }
        }
        for d in days {
            if allLedger && d < first { continue }
            var v = 0.0
            for a in held {
                let p = a.priceOn(d) ?? (a.firstPrice ?? 0)
                v += p * a.unitsOn(d)
            }
            out.append((d, v))
        }
        historyCache[key] = out
        return out
    }

    var latestDay: Int? { visible(nil).compactMap { $0.latest?.day }.max() }

    var updatedLine: String {
        if busy { return total > 0 ? "Updating prices… \(done) of \(total)" : "Updating prices…" }
        if refreshedAt <= 0 { return "Pull down to update prices" }
        let f = DateFormatter()
        f.dateFormat = "d MMM, h:mm a"
        return "Prices updated " + f.string(from: Date(timeIntervalSince1970: Double(refreshedAt) / 1000))
    }

    // ---------------------------------------------------------------- changes
    func add(_ a: Asset) {
        assets.append(a)
        changed()
    }

    func remove(_ a: Asset) {
        assets.removeAll { $0 === a }
        indices.removeAll { $0 === a }
        changed()
    }

    func accrueAll() {
        let t = Day.today
        for a in assets where a.manual { a.accrue(t) }
    }

    func restore(_ data: Data) throws {
        try load(json: data)
        ownerFilter = nil
        accrueAll()
        changed()
    }
}

enum StoreError: LocalizedError {
    case notBackup
    var errorDescription: String? { "This isn't a Portfolio backup." }
}

/// Lenient readers for JSON written by Android (numbers may be ints or doubles, booleans may be strings).
enum J {
    static func num(_ x: Any?) -> Double {
        if let n = x as? NSNumber { return n.doubleValue }
        if let s = x as? String { return Double(s) ?? 0 }
        return 0
    }

    static func int(_ x: Any?) -> Int {
        if let n = x as? NSNumber { return n.intValue }
        if let s = x as? String { return Int(s) ?? Int(Double(s) ?? 0) }
        return 0
    }

    static func str(_ x: Any?, _ def: String = "") -> String {
        if let s = x as? String { return s }
        if let n = x as? NSNumber { return n.stringValue }
        return def
    }

    static func bool(_ x: Any?) -> Bool {
        if let b = x as? Bool { return b }
        if let s = x as? String { return s == "true" }
        if let n = x as? NSNumber { return n.boolValue }
        return false
    }
}
