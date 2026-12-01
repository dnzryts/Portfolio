import SwiftUI

struct HoldingGroup: Identifiable {
    let id: String
    let title: String
    let assets: [Asset]
    var color: Color
}

struct PortfolioView: View {
    @EnvironmentObject var settings: Settings
    @Environment(\.pal) var pal
    @EnvironmentObject var store: Store
    @Binding var showAdd: Bool
    @State var byPlatform = false

    var body: some View {
        let groups = makeGroups()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "Portfolio") { showAdd = true }
                HStack(spacing: 8) {
                    Chip(title: "By type", selected: !byPlatform) { byPlatform = false }
                    Chip(title: "By platform", selected: byPlatform) { byPlatform = true }
                    Spacer()
                    if store.owners.count > 1 || store.mixed { ProfileMenu() }
                }
                if groups.isEmpty {
                    EmptyDashboard(showAdd: $showAdd)
                }
                ForEach(groups) { g in
                    GroupCard(group: g)
                }
            }
            .pageStyle()
        }
        .refreshable { await store.refresh() }
    }

    private func makeGroups() -> [HoldingGroup] {
        var out: [HoldingGroup] = []
        if byPlatform {
            for (i, p) in store.platforms.enumerated() {
                let l = store.visiblePlatform(p).filter { $0.held || $0.manual }
                if !l.isEmpty { out.append(HoldingGroup(id: "p" + p, title: p, assets: sorted(l), color: Palette.cardGradients[i % 8][0])) }
            }
        } else {
            let types: [(Int, String)] = [(AT.stock, "Stocks"), (AT.mf, "Mutual funds"), (AT.ulip, "SBI Life ULIP"), (AT.other, "Cash, deposits & other")]
            for t in types {
                let l = store.visible(t.0).filter { $0.held || $0.manual }
                if !l.isEmpty { out.append(HoldingGroup(id: "t\(t.0)", title: t.1, assets: sorted(l), color: pal.types[min(t.0, pal.types.count - 1)])) }
            }
        }
        if !store.loans.isEmpty { out.append(HoldingGroup(id: "loans", title: "Loans", assets: store.loans, color: pal.red)) }
        return out
    }

    private func sorted(_ l: [Asset]) -> [Asset] { l.sorted { $0.value > $1.value } }
}

struct GroupCard: View {
    @EnvironmentObject var settings: Settings
    @Environment(\.pal) var pal
    @EnvironmentObject var store: Store
    let group: HoldingGroup

    var body: some View {
        let total = group.assets.reduce(0) { $0 + $1.value }
        let today = group.assets.filter { $0.units > 0 && !$0.manual }.reduce(0) { $0 + $1.lastChangeValue }
        CardBox(padding: 18) {
            HStack {
                Circle().fill(group.color).frame(width: 10, height: 10)
                Text(group.title).font(.headline).foregroundStyle(pal.text)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.money(total)).font(.headline).foregroundStyle(pal.text)
                    if today != 0 {
                        Text(Fmt.signed(today) + " today").font(.caption.weight(.semibold)).foregroundStyle(pal.change(today))
                    }
                }
            }
            ForEach(group.assets) { a in
                Divider().overlay(pal.divider)
                NavigationLink(value: a.id) { HoldingRow(asset: a) }.buttonStyle(.plain)
            }
        }
    }
}

struct HoldingRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @Environment(\.pal) var pal
    let asset: Asset

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(asset.name).font(.subheadline.weight(.semibold)).foregroundStyle(pal.text).lineLimit(2)
                Text(subtitle).font(.caption).foregroundStyle(pal.sub).lineLimit(1)
                if let e = asset.error { Text("⚠︎ " + e).font(.caption2).foregroundStyle(pal.red).lineLimit(1) }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text(Fmt.money(asset.value)).font(.subheadline.weight(.semibold)).foregroundStyle(pal.text)
                if !asset.manual, let p = asset.lastChangePct {
                    Text(Fmt.pct(p)).font(.caption.weight(.semibold)).foregroundStyle(pal.change(p))
                } else if asset.manual, asset.rate > 0 {
                    Text(String(format: "%.2f%% a year", asset.rate)).font(.caption).foregroundStyle(pal.sub)
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        if asset.manual { return asset.kind.isEmpty ? asset.platformOrDefault : asset.kind + (asset.platform.isEmpty ? "" : " · " + asset.platform) }
        var s = asset.platformOrDefault + " · " + Fmt.units(asset.units) + (asset.type == AT.stock ? " shares" : " units")
        if asset.owner.count > 0 { s += " · " + asset.ownerOrDefault }
        return s
    }
}
