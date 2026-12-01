import SwiftUI

/// Add a stock, mutual fund, SBI Life ULIP fund, deposit / other asset, or loan.
struct AddView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: Store
    @State var kind = 0          // 0 stock, 1 mutual fund, 2 ULIP, 3 deposit / other, 4 loan

    static let kinds = ["Stock / ETF", "Mutual fund", "SBI Life ULIP", "Deposit / other", "Loan"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) {
                        ForEach(0..<AddView.kinds.count, id: \.self) { i in Text(AddView.kinds[i]).tag(i) }
                    }
                }
                switch kind {
                case 0: SearchAddSection(mutualFund: false, done: { dismiss() })
                case 1: SearchAddSection(mutualFund: true, done: { dismiss() })
                case 2: UlipAddSection(done: { dismiss() })
                case 3: ManualAddSection(loan: false, done: { dismiss() })
                default: ManualAddSection(loan: true, done: { dismiss() })
                }
            }
            .navigationTitle("Add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private func number(_ s: String) -> Double? {
    Double(s.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
}

/// Search Yahoo (stocks) or AMFI (mutual funds), pick one, enter the holding.
struct SearchAddSection: View {
    @EnvironmentObject var store: Store
    let mutualFund: Bool
    let done: () -> Void
    @State var query = ""
    @State var hits: [Net.Hit] = []
    @State var picked: Net.Hit?
    @State var units = ""
    @State var invested = ""
    @State var platform = ""
    @State var owner = ""
    @State var message: String?
    @State var working = false

    var body: some View {
        if let p = picked {
            Section("Selected") {
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name)
                    Text(p.code + " · " + p.exchange).font(.caption).foregroundStyle(.secondary)
                }
                Button("Choose a different one") { picked = nil }
            }
            Section("Your holding") {
                TextField(mutualFund ? "Units" : "Shares", text: $units).keyboardType(.decimalPad)
                TextField("Total amount invested (optional)", text: $invested).keyboardType(.decimalPad)
                TextField("Platform (e.g. Zerodha, Groww)", text: $platform)
                TextField("Owner (blank = you)", text: $owner)
            }
            if let m = message { Section { Text(m).font(.footnote).foregroundStyle(.red) } }
            Section {
                Button(working ? "Adding…" : "Add holding") { Task { await add(p) } }
                    .disabled(working || number(units) == nil)
            }
        } else {
            Section(mutualFund ? "Search mutual funds" : "Search stocks and ETFs") {
                TextField(mutualFund ? "Fund name, e.g. Parag Parikh Flexi" : "Company or symbol, e.g. Reliance", text: $query)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            .task(id: query) { await search() }
            if let m = message { Section { Text(m).font(.footnote) } }
            if !hits.isEmpty {
                Section("Results") {
                    ForEach(hits) { h in
                        Button {
                            picked = h
                            message = nil
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(h.name).foregroundStyle(.primary)
                                Text(mutualFund ? "Scheme " + h.code : h.code + " · " + h.exchange).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    @MainActor private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { hits = []; return }
        try? await Task.sleep(nanoseconds: 400_000_000)       // wait for typing to pause
        if Task.isCancelled { return }
        do {
            let r = mutualFund ? try await Net.mfSearch(q) : try await Net.stockSearch(q)
            if Task.isCancelled { return }
            hits = Array(r.prefix(30))
            message = hits.isEmpty ? "Nothing found for \"\(q)\"." : nil
        } catch {
            if !Task.isCancelled { message = error.localizedDescription }
        }
    }

    @MainActor private func add(_ h: Net.Hit) async {
        guard let u = number(units), u > 0 else { message = "Enter how many you hold."; return }
        working = true
        defer { working = false }
        do {
            let f = mutualFund ? try await Net.mfHistory(h.code) : try await Net.chart(h.code)
            let a = Asset(type: mutualFund ? AT.mf : AT.stock, name: h.name)
            a.code = h.code
            a.units = u
            a.invested = number(invested) ?? 0
            a.platform = platform.trimmingCharacters(in: .whitespaces)
            let o = owner.trimmingCharacters(in: .whitespaces)
            a.owner = o.caseInsensitiveCompare("Me") == .orderedSame ? "" : o
            if !mutualFund, let c = f.currency { a.currency = c }
            if mutualFund, let c = f.category { a.category = c }
            for p in f.points { a.put(p.0, p.1) }
            a.fetchedAt = Int(Date().timeIntervalSince1970 * 1000)
            store.add(a)
            done()
        } catch {
            message = "Couldn't get prices: " + error.localizedDescription
        }
    }
}

/// An SBI Life ULIP fund: units and (optionally) its Yahoo listing for online NAVs.
struct UlipAddSection: View {
    @EnvironmentObject var store: Store
    let done: () -> Void
    @State var name = ""
    @State var units = ""
    @State var nav = ""
    @State var message: String?

    var body: some View {
        Section("SBI Life ULIP fund") {
            TextField("Fund name, e.g. Equity Fund", text: $name)
            TextField("Units", text: $units).keyboardType(.decimalPad)
            TextField("Latest NAV (optional)", text: $nav).keyboardType(.decimalPad)
        }
        Section {
            Text("After adding, open the fund and tap \"Find this fund online\" so its NAV updates by itself.").font(.footnote)
        }
        if let m = message { Section { Text(m).font(.footnote).foregroundStyle(.red) } }
        Section {
            Button("Add fund") { add() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func add() {
        let a = Asset(type: AT.ulip, name: name.trimmingCharacters(in: .whitespaces))
        a.units = number(units) ?? 0
        a.platform = "SBI Life"
        if let n = number(nav), n > 0 { a.put(Day.today, n) }
        store.add(a)
        done()
    }
}

/// Fixed / recurring deposits, PPF, gold, property … or a loan.
struct ManualAddSection: View {
    @EnvironmentObject var store: Store
    let loan: Bool
    let done: () -> Void
    @State var kind = ""
    @State var name = ""
    @State var amount = ""
    @State var rate = ""
    @State var start = Date()
    @State var maturity = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State var hasMaturity = true
    @State var platform = ""
    @State var owner = ""

    var body: some View {
        let kinds = loan ? LOAN_KINDS : OTHER_KINDS
        let k = kind.isEmpty ? kinds[0] : kind
        let deposit = !loan && (k == "Fixed deposit" || k == "Recurring deposit")
        Section(loan ? "Loan" : "Asset") {
            Picker("Kind", selection: Binding(get: { k }, set: { kind = $0 })) {
                ForEach(kinds, id: \.self) { Text($0).tag($0) }
            }
            TextField("Name (e.g. SBI FD, HDFC home loan)", text: $name)
            TextField(loan ? "Amount outstanding" : deposit ? (k == "Recurring deposit" ? "Monthly instalment" : "Amount deposited") : "Current value",
                      text: $amount).keyboardType(.decimalPad)
            TextField(loan ? "Interest rate % (optional)" : deposit ? "Interest rate % a year" : "Expected growth % a year (optional)", text: $rate)
                .keyboardType(.decimalPad)
        }
        if deposit {
            Section("Dates") {
                DatePicker("Start date", selection: $start, displayedComponents: .date)
                Toggle("Has a maturity date", isOn: $hasMaturity)
                if hasMaturity { DatePicker("Maturity date", selection: $maturity, displayedComponents: .date) }
            }
        }
        Section {
            TextField("Bank / platform (optional)", text: $platform)
            TextField("Owner (blank = you)", text: $owner)
        }
        Section {
            Button(loan ? "Add loan" : "Add") { add(k, deposit) }.disabled(number(amount) == nil)
        }
    }

    private func add(_ k: String, _ deposit: Bool) {
        guard let amt = number(amount) else { return }
        let n = name.trimmingCharacters(in: .whitespaces)
        let a = Asset(type: loan ? AT.loan : AT.other, name: n.isEmpty ? k : n)
        a.kind = k
        a.rate = number(rate) ?? 0
        a.units = 1
        a.platform = platform.trimmingCharacters(in: .whitespaces)
        let o = owner.trimmingCharacters(in: .whitespaces)
        a.owner = o.caseInsensitiveCompare("Me") == .orderedSame ? "" : o
        let today = Day.today
        if deposit {
            a.principal = amt
            a.start = Day.of(start)
            a.maturity = hasMaturity ? Day.of(maturity) : 0
            if k == "Fixed deposit" { a.invested = amt }
        } else {
            a.baseValue = amt
            a.baseDay = today
            if !loan { a.invested = amt }
        }
        a.accrue(today)
        store.add(a)
        done()
    }
}
