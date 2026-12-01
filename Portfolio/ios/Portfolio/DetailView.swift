import SwiftUI

struct DetailView: View {
    @EnvironmentObject var settings: Settings
    @Environment(\.pal) var pal
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: Store
    let asset: Asset
    @State var editing = false
    @State var confirmDelete = false
    @State var linking = false

    var body: some View {
        let _ = store.rev
        let siblings = siblingsOf(asset)
        let units = siblings.reduce(0) { $0 + $1.units }
        let value = siblings.reduce(0) { $0 + $1.value }
        let invested = siblings.reduce(0) { $0 + $1.invested }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(asset.name).font(.title2.weight(.bold)).foregroundStyle(pal.text)
                    Text(subtitle).font(.subheadline).foregroundStyle(pal.sub)
                }
                .padding(.top, 8)

                CardBox {
                    Text(asset.type == AT.index ? Fmt.price(asset.latest?.v ?? 0) : Fmt.money(value))
                        .font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(pal.text)
                    if !asset.manual, let p = asset.lastChangePct {
                        Text(Fmt.pct(p) + " on the last day").font(.subheadline.weight(.semibold)).foregroundStyle(pal.change(p))
                    }
                    if let e = asset.error { Text("Last refresh: " + e).font(.caption).foregroundStyle(pal.red) }
                }

                CardBox {
                    RangeChart(series: asset.pricePairs, money: asset.type != AT.index)
                }

                CardBox(padding: 18) {
                    if asset.type != AT.index && !asset.manual {
                        StatRow(label: asset.type == AT.stock ? "Shares" : "Units", value: Fmt.units(units))
                    }
                    if let l = asset.latest {
                        StatRow(label: asset.manual ? "Value on " + Day.label(l.day) : "Price on " + Day.label(l.day),
                                value: asset.manual ? Fmt.money(l.v * asset.units) : Fmt.price(l.v))
                    }
                    if invested > 0 && !asset.manual || (asset.manual && asset.invested > 0 && asset.type != AT.loan) {
                        StatRow(label: "Invested", value: Fmt.money(invested))
                        let g = value - invested
                        StatRow(label: "Gain / loss", value: Fmt.signed(g) + "  " + Fmt.pct(invested > 0 ? g / invested * 100 : nil), color: pal.change(g))
                    }
                    if !asset.manual {
                        StatRow(label: "1 month", value: Fmt.pct(asset.changeOver(30)), color: pal.change(asset.changeOver(30) ?? 0))
                        StatRow(label: "1 year", value: Fmt.pct(asset.changeOver(365)), color: pal.change(asset.changeOver(365) ?? 0))
                        if let r = range52w { StatRow(label: "52-week range", value: Fmt.price(r.0) + " – " + Fmt.price(r.1)) }
                    }
                    if asset.manual {
                        if asset.principal > 0 { StatRow(label: asset.isRd ? "Monthly instalment" : "Principal", value: Fmt.money(asset.principal)) }
                        if asset.rate > 0 { StatRow(label: "Interest rate", value: String(format: "%.2f%% a year", asset.rate)) }
                        if asset.start > 0 { StatRow(label: "Started", value: Day.label(asset.start)) }
                        if asset.maturity > 0 {
                            StatRow(label: "Matures", value: Day.label(asset.maturity))
                            if asset.isDeposit { StatRow(label: "Maturity value", value: Fmt.money(asset.accruedOn(asset.maturity))) }
                        }
                    }
                    if asset.realised != 0 { StatRow(label: "Realised P&L", value: Fmt.signed(asset.realised), color: pal.change(asset.realised)) }
                    if asset.dividends > 0 { StatRow(label: "Dividends", value: Fmt.money(asset.dividends)) }
                }

                if siblings.count > 1 {
                    CardBox(padding: 18) {
                        Text("On each platform").font(.headline).foregroundStyle(pal.text)
                        ForEach(siblings) { s in
                            StatRow(label: s.platformOrDefault, value: Fmt.units(s.units) + " · " + Fmt.money(s.value))
                        }
                    }
                }

                if !asset.txns.isEmpty {
                    CardBox(padding: 18) {
                        Text("Transactions").font(.headline).foregroundStyle(pal.text)
                        ForEach(Array(asset.txns.reversed().prefix(30).enumerated()), id: \.offset) { item in
                            let t = item.element
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(["Buy", "Sell", "Dividend"][min(max(t.kind, 0), 2)] + (t.sip ? " · SIP" : ""))
                                        .font(.subheadline.weight(.semibold)).foregroundStyle(pal.text)
                                    Text(Day.label(t.day)).font(.caption).foregroundStyle(pal.sub)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(Fmt.money(t.amount)).font(.subheadline.weight(.semibold)).foregroundStyle(pal.text)
                                    if t.kind != Txn.div { Text(Fmt.units(t.units) + " @ " + Fmt.price(t.price)).font(.caption).foregroundStyle(pal.sub) }
                                }
                            }
                        }
                        if asset.txns.count > 30 { Text("Showing the latest 30").font(.caption).foregroundStyle(pal.sub) }
                    }
                }

                if asset.type == AT.ulip {
                    CardBox(padding: 18) {
                        Text("NAV source").font(.headline).foregroundStyle(pal.text)
                        Text(ulipSource).font(.subheadline).foregroundStyle(pal.sub)
                        PillButton(title: asset.navSymbol.isEmpty ? "Find this fund online" : "Change online listing", primary: false) { linking = true }
                    }
                }

                HStack(spacing: 12) {
                    if asset.type != AT.index { PillButton(title: "Edit", primary: false) { editing = true } }
                    PillButton(title: "Delete", primary: false) { confirmDelete = true }
                }
            }
            .pageStyle()
        }
        .background(pal.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editing) { EditAssetView(asset: asset).environmentObject(store) }
        .sheet(isPresented: $linking) { UlipLinkView(asset: asset).environmentObject(store) }
        .confirmationDialog("Delete \(asset.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                store.remove(asset)
                dismiss()
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if asset.manual { parts.append(asset.kind.isEmpty ? "Other" : asset.kind) }
        if !asset.code.isEmpty && asset.type != AT.mf { parts.append(asset.code) }
        if asset.type == AT.mf && !asset.category.isEmpty { parts.append(asset.category) }
        if asset.type != AT.index { parts.append(asset.platformOrDefault) }
        if !asset.owner.isEmpty { parts.append(asset.ownerOrDefault) }
        return parts.joined(separator: " · ")
    }

    private var ulipSource: String {
        if !asset.navSymbol.isEmpty { return "Updates online from Yahoo Finance (\(asset.navSymbol)). These listings can lag the SBI Life website by days." }
        if !asset.navUrl.isEmpty { return "Linked to a web page in the Android app. On iPhone its NAVs come from your backup until you find it online here." }
        return "Not linked online — NAVs come from your Android backup."
    }

    private var range52w: (Double, Double)? {
        guard let l = asset.latest else { return nil }
        let vals = asset.points(from: l.day - 365).map { $0.1 }
        guard let lo = vals.min(), let hi = vals.max() else { return nil }
        return (lo, hi)
    }

    /// The same instrument held on other platforms by the same person.
    private func siblingsOf(_ a: Asset) -> [Asset] {
        if a.type == AT.index || a.manual || a.watch { return [a] }
        let l = store.assets.filter {
            !$0.hidden && !$0.watch && $0.type == a.type && $0.code.caseInsensitiveCompare(a.code) == .orderedSame
                && (!$0.code.isEmpty || $0.name.caseInsensitiveCompare(a.name) == .orderedSame)
                && $0.ownerOrDefault.caseInsensitiveCompare(a.ownerOrDefault) == .orderedSame
        }
        return l.contains(where: { $0 === a }) ? l : [a] + l
    }
}

// MARK: - Edit

struct EditAssetView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: Store
    let asset: Asset
    @State var name = ""
    @State var units = ""
    @State var invested = ""
    @State var platform = ""
    @State var owner = ""
    @State var value = ""
    @State var rate = ""
    @State var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Platform (e.g. Zerodha)", text: $platform)
                    TextField("Owner (blank = you)", text: $owner)
                }
                if asset.manual {
                    Section(asset.type == AT.loan ? "Loan" : "Value") {
                        if !asset.isDeposit {
                            TextField(asset.type == AT.loan ? "Amount outstanding" : "Current value", text: $value).keyboardType(.decimalPad)
                        }
                        TextField("Interest / growth rate % a year", text: $rate).keyboardType(.decimalPad)
                    }
                } else if asset.hasLedger {
                    Section { Text("Units and cost come from this holding's transactions (edit them in the Android app).").font(.footnote) }
                } else {
                    Section("Holding") {
                        TextField(asset.type == AT.stock ? "Shares" : "Units", text: $units).keyboardType(.decimalPad)
                        if asset.type != AT.ulip { TextField("Total amount invested", text: $invested).keyboardType(.decimalPad) }
                    }
                }
            }
            .navigationTitle("Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                name = asset.name
                platform = asset.platform
                owner = asset.owner
                units = asset.units > 0 ? trim(asset.units) : ""
                invested = asset.invested > 0 ? trim(asset.invested) : ""
                value = asset.baseValue > 0 ? trim(asset.baseValue) : ""
                rate = asset.rate > 0 ? trim(asset.rate) : ""
            }
        }
    }

    private func trim(_ v: Double) -> String { v == v.rounded() ? String(format: "%.0f", v) : String(v) }

    private func num(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)) }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { asset.name = n }
        asset.platform = platform.trimmingCharacters(in: .whitespaces)
        let o = owner.trimmingCharacters(in: .whitespaces)
        asset.owner = o.caseInsensitiveCompare("Me") == .orderedSame ? "" : o
        if asset.manual {
            if !asset.isDeposit, let v = num(value) {
                asset.baseValue = v
                asset.baseDay = Day.today
                if asset.type == AT.other && asset.invested <= 0 { asset.invested = v }
            }
            asset.rate = num(rate) ?? 0
            asset.accrue(Day.today)
        } else if !asset.hasLedger {
            if let u = num(units) { asset.units = u }
            if asset.type != AT.ulip { asset.invested = num(invested) ?? 0 }
        }
        store.changed()
        dismiss()
    }
}

// MARK: - Link a ULIP fund to its Yahoo Finance listing

struct UlipLinkView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: Store
    let asset: Asset
    @State var query = ""
    @State var hits: [Net.Hit] = []
    @State var searching = false
    @State var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Fund name", text: $query).onSubmit { Task { await search() } }
                    Button(searching ? "Searching…" : "Search") { Task { await search() } }.disabled(searching)
                }
                if let m = message { Section { Text(m).font(.footnote) } }
                Section(hits.isEmpty ? "" : "SBI Life listings") {
                    ForEach(hits) { h in
                        Button {
                            Task { await link(h) }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(h.name)
                                Text(h.code).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !asset.navSymbol.isEmpty {
                    Section { Button("Unlink (keep current NAVs)", role: .destructive) { asset.navSymbol = ""; store.changed(); dismiss() } }
                }
            }
            .navigationTitle("Find online")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onAppear { if query.isEmpty { query = asset.name } }
        }
    }

    @MainActor private func search() async {
        searching = true
        defer { searching = false }
        do {
            hits = try await Net.ulipSearch(query)
            message = hits.isEmpty ? "No SBI Life listing found for that name. Try a shorter name (e.g. \"Equity\")." : nil
        } catch {
            message = error.localizedDescription
        }
    }

    @MainActor private func link(_ h: Net.Hit) async {
        do {
            let f = try await Net.chart(h.code)
            if let last = f.points.last, let mine = asset.latest, mine.v > 0, abs(last.1 / mine.v - 1) > 0.15 {
                message = String(format: "That listing's NAV (%.4f) is far from yours (%.4f), so it's probably a different fund.", last.1, mine.v)
                return
            }
            asset.navSymbol = h.code
            for p in f.points { asset.put(p.0, p.1) }
            store.changed()
            dismiss()
        } catch {
            message = error.localizedDescription
        }
    }
}
