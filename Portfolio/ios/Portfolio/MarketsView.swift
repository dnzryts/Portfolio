import SwiftUI

struct MarketsView: View {
    @EnvironmentObject var settings: Settings
    @Environment(\.pal) var pal
    @EnvironmentObject var store: Store
    @State var adding = false

    var body: some View {
        let _ = store.rev
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "Markets") { adding = true }
                CardBox(padding: 18) {
                    Text("Indexes").font(.headline).foregroundStyle(pal.text)
                    ForEach(store.indices.filter { !$0.hidden }) { a in
                        Divider().overlay(pal.divider)
                        NavigationLink(value: a.id) { QuoteRow(asset: a) }.buttonStyle(.plain)
                    }
                }
                if !store.watchlist.isEmpty {
                    CardBox(padding: 18) {
                        Text("Watchlist").font(.headline).foregroundStyle(pal.text)
                        ForEach(store.watchlist) { a in
                            Divider().overlay(pal.divider)
                            NavigationLink(value: a.id) { QuoteRow(asset: a) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .pageStyle()
        }
        .refreshable { await store.refresh() }
        .sheet(isPresented: $adding) { AddIndexView().environmentObject(store) }
    }
}

struct QuoteRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @Environment(\.pal) var pal
    let asset: Asset
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(asset.name).font(.subheadline.weight(.semibold)).foregroundStyle(pal.text).lineLimit(1)
                Text(asset.code).font(.caption).foregroundStyle(pal.sub)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(asset.latest.map { Fmt.grouped($0.v, decimals: 2) } ?? "—").font(.subheadline.weight(.semibold)).foregroundStyle(pal.text)
                Text(Fmt.pct(asset.lastChangePct)).font(.caption.weight(.semibold)).foregroundStyle(pal.change(asset.lastChangePct ?? 0))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct AddIndexView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: Store
    @State var query = ""
    @State var hits: [Net.Hit] = []
    @State var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Search indexes") {
                    TextField("e.g. Nifty Midcap, S&P 500, Straits Times", text: $query).autocorrectionDisabled()
                }
                .task(id: query) { await search() }
                if let m = message { Section { Text(m).font(.footnote) } }
                ForEach(hits) { h in
                    Button {
                        Task { await add(h) }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(h.name)
                            Text(h.code + " · " + h.exchange).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Add index")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    @MainActor private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { hits = []; return }
        try? await Task.sleep(nanoseconds: 400_000_000)
        if Task.isCancelled { return }
        do { hits = try await Net.indexSearch(q); message = hits.isEmpty ? "No index found." : nil } catch { message = error.localizedDescription }
    }

    @MainActor private func add(_ h: Net.Hit) async {
        if store.indices.contains(where: { $0.code.caseInsensitiveCompare(h.code) == .orderedSame }) { dismiss(); return }
        let a = Asset(type: AT.index, name: h.name)
        a.code = h.code
        if let f = try? await Net.chart(h.code) { for p in f.points { a.put(p.0, p.1) } }
        store.indices.append(a)
        store.changed()
        dismiss()
    }
}
