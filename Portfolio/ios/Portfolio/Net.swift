import Foundation

/// Price sources (the same as Android):
///  - Mutual funds: api.mfapi.in (AMFI NAV history)
///  - Stocks, ETFs, indexes and listed ULIP funds: Yahoo Finance chart and search endpoints
enum Net {
    enum Failure: LocalizedError {
        case http(Int), bad, empty(String)
        var errorDescription: String? {
            switch self {
            case .http(let c): return "The server answered HTTP \(c)"
            case .bad: return "Unexpected answer from the server"
            case .empty(let s): return s
            }
        }
    }

    struct Fetched {
        var points: [(Int, Double)] = []
        var name: String?
        var currency: String?
        var category: String?
    }

    struct Hit: Identifiable {
        var id: String { code }
        let code: String
        let name: String
        let exchange: String
    }

    static func get(_ url: String) async throws -> Data {
        guard let u = URL(string: url) else { throw Failure.bad }
        var r = URLRequest(url: u, timeoutInterval: 20)
        r.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                   forHTTPHeaderField: "User-Agent")
        r.setValue("application/json,*/*", forHTTPHeaderField: "Accept")
        let (d, resp) = try await URLSession.shared.data(for: r)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw Failure.http(h.statusCode) }
        return d
    }

    static func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    private static func json(_ d: Data) throws -> Any { try JSONSerialization.jsonObject(with: d) }

    // ---------------------------------------------------------------- mutual funds
    static func mfSearch(_ q: String) async throws -> [Hit] {
        guard let arr = try json(try await get("https://api.mfapi.in/mf/search?q=" + enc(q))) as? [[String: Any]] else { return [] }
        return arr.map { Hit(code: J.str($0["schemeCode"]), name: J.str($0["schemeName"]), exchange: "Mutual fund") }
    }

    static func mfHistory(_ code: String) async throws -> Fetched {
        guard let o = try json(try await get("https://api.mfapi.in/mf/" + enc(code))) as? [String: Any],
              let data = o["data"] as? [[String: Any]], !data.isEmpty else { throw Failure.empty("No NAV data for scheme \(code)") }
        let cutoff = Day.today - (365 * 5 + 10)
        var f = Fetched()
        for d in data {
            guard let day = Day.parseDMY(J.str(d["date"])), let nav = Double(J.str(d["nav"])), nav > 0, day >= cutoff else { continue }
            f.points.append((day, nav))
        }
        let meta = o["meta"] as? [String: Any]
        f.name = meta.map { J.str($0["scheme_name"]) }
        f.category = meta.map { J.str($0["scheme_category"]) }
        return f
    }

    // ---------------------------------------------------------------- stocks, ETFs and indexes
    /// Equities and ETFs on any exchange, NSE/BSE first.
    static func stockSearch(_ q: String) async throws -> [Hit] { try await search(q, indices: false) }

    static func indexSearch(_ q: String) async throws -> [Hit] { try await search(q, indices: true) }

    private static func quotes(_ q: String) async throws -> [[String: Any]] {
        let url = "https://query2.finance.yahoo.com/v1/finance/search?q=" + enc(q) + "&quotesCount=20&newsCount=0&listsCount=0"
        guard let o = try json(try await get(url)) as? [String: Any] else { return [] }
        return o["quotes"] as? [[String: Any]] ?? []
    }

    private static func search(_ q: String, indices: Bool) async throws -> [Hit] {
        var out: [Hit] = []
        for x in try await quotes(q) {
            let sym = J.str(x["symbol"])
            var name = J.str(x["longname"])
            if name.isEmpty { name = J.str(x["shortname"], sym) }
            if name.isEmpty { name = sym }
            let qt = J.str(x["quoteType"]).uppercased()
            if indices {
                guard qt == "INDEX" else { continue }
                let ex = J.str(x["exchange"])
                out.append(Hit(code: sym, name: name, exchange: ex == "NSI" ? "NSE" : ex == "BSE" ? "BSE" : ex))
                continue
            }
            guard qt == "EQUITY" || qt == "ETF" else { continue }
            let india = sym.hasSuffix(".NS") || sym.hasSuffix(".BO")
            let ex = india ? (sym.hasSuffix(".NS") ? "NSE" : "BSE") : J.str(x["exchDisp"], J.str(x["exchange"]))
            out.append(Hit(code: sym, name: name, exchange: ex))
        }
        let india = out.filter { $0.code.hasSuffix(".NS") || $0.code.hasSuffix(".BO") }
        return india + out.filter { !($0.code.hasSuffix(".NS") || $0.code.hasSuffix(".BO")) }
    }

    /// SBI Life ULIP funds listed on Yahoo Finance (symbols like 0P0000NRF5.BO).
    static func ulipSearch(_ fund: String) async throws -> [Hit] {
        var out: [Hit] = []
        for x in try await quotes("SBI Life " + fund) {
            let sym = J.str(x["symbol"])
            var name = J.str(x["longname"])
            if name.isEmpty { name = J.str(x["shortname"], sym) }
            let qt = J.str(x["quoteType"]).uppercased()
            guard !sym.isEmpty, name.lowercased().contains("sbi life"), qt == "MUTUALFUND" || sym.hasPrefix("0P") else { continue }
            out.append(Hit(code: sym, name: name, exchange: "SBI Life"))
        }
        return out
    }

    /// Daily closes (5 years) plus today's live price.
    static func chart(_ symbol: String) async throws -> Fetched {
        let path = "/v8/finance/chart/" + enc(symbol) + "?range=5y&interval=1d&includePrePost=false"
        let body: Data
        do { body = try await get("https://query1.finance.yahoo.com" + path) } catch { body = try await get("https://query2.finance.yahoo.com" + path) }
        guard let root = try json(body) as? [String: Any], let chart = root["chart"] as? [String: Any] else { throw Failure.bad }
        guard let results = chart["result"] as? [[String: Any]], let r = results.first else {
            let err = chart["error"] as? [String: Any]
            throw Failure.empty(err.map { J.str($0["description"], "Symbol not found") } ?? "Symbol not found")
        }
        let meta = r["meta"] as? [String: Any] ?? [:]
        let tz = TimeZone(identifier: J.str(meta["exchangeTimezoneName"], "Asia/Kolkata")) ?? TimeZone(identifier: "Asia/Kolkata")!
        var f = Fetched()
        f.currency = J.str(meta["currency"]).uppercased()
        let ts = r["timestamp"] as? [Any] ?? []
        let quote = ((r["indicators"] as? [String: Any])?["quote"] as? [[String: Any]])?.first
        let close = quote?["close"] as? [Any] ?? []
        for i in 0..<min(ts.count, close.count) {
            guard let n = close[i] as? NSNumber else { continue }      // nulls on holidays
            let v = n.doubleValue
            if v > 0 { f.points.append((Day.of(Date(timeIntervalSince1970: J.num(ts[i])), in: tz), v)) }
        }
        let live = J.num(meta["regularMarketPrice"]), liveTime = J.num(meta["regularMarketTime"])
        if live > 0 && liveTime > 0 { f.points.append((Day.of(Date(timeIntervalSince1970: liveTime), in: tz), live)) }
        if f.points.isEmpty { throw Failure.empty("No prices for \(symbol)") }
        var name = J.str(meta["longName"])
        if name.isEmpty { name = J.str(meta["shortName"]) }
        f.name = name.isEmpty ? nil : name
        return f
    }
}

// ---------------------------------------------------------------- refreshing every holding
extension Store {
    /// Fetches each symbol once (even when held on several platforms or by several people) and merges the prices.
    @MainActor
    func refresh() async {
        if busy { return }
        var groups: [String: [Asset]] = [:]
        for a in assets + indices where !a.manual {
            let c = a.fetchCode
            if c.isEmpty || c.hasPrefix("http") { continue }      // web-page NAVs are read by the Android app only
            groups[(a.type == AT.mf ? "mf|" : "y|") + c.uppercased(), default: []].append(a)
        }
        busy = true
        done = 0
        total = groups.count
        await withTaskGroup(of: (String, Net.Fetched?, String?).self) { g in
            for (k, list) in groups {
                let code = list[0].fetchCode
                let mf = list[0].type == AT.mf
                g.addTask {
                    do {
                        let f = mf ? try await Net.mfHistory(code) : try await Net.chart(code)
                        return (k, f, nil)
                    } catch {
                        return (k, nil, error.localizedDescription)
                    }
                }
            }
            let now = Int(Date().timeIntervalSince1970 * 1000)
            for await (k, f, err) in g {
                for a in groups[k] ?? [] {
                    if let f = f {
                        for p in f.points { a.put(p.0, p.1) }
                        if a.type == AT.stock || a.type == AT.index, let c = f.currency, !c.isEmpty { a.currency = c }
                        if a.type == AT.mf, a.category.isEmpty, let c = f.category { a.category = c }
                        a.fetchedAt = now
                        a.error = nil
                    } else {
                        a.error = err
                    }
                }
                done += 1
            }
        }
        accrueAll()
        refreshedAt = Int(Date().timeIntervalSince1970 * 1000)
        busy = false
        changed()
    }
}
