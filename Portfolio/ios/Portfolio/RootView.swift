import SwiftUI

@main
struct PortfolioApp: App {
    @StateObject var store = Store.shared
    @StateObject var settings = Settings.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(settings)
                .preferredColorScheme(settings.theme == 1 ? .light : settings.theme == 2 ? .dark : nil)
        }
    }
}

struct RootView: View {
    @Environment(\.colorScheme) var scheme
    @Environment(\.scenePhase) var phase
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @State var tab = 0
    @State var showAdd = false
    @State var locked = Settings.shared.lock
    @State var leftAt: Date?
    @State var paths: [NavigationPath] = [NavigationPath(), NavigationPath(), NavigationPath(), NavigationPath()]

    static let tabs: [(String, String)] = [("Dashboard", "square.grid.2x2.fill"), ("Portfolio", "chart.pie.fill"),
                                           ("Markets", "chart.line.uptrend.xyaxis"), ("More", "line.3.horizontal")]

    var body: some View {
        let pal = scheme == .dark ? Palette.darkPal : Palette.light
        ZStack {
            pal.bg.ignoresSafeArea()
            NavigationStack(path: $paths[tab]) {
                page
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: UUID.self) { id in
                        if let a = (store.assets + store.indices).first(where: { $0.id == id }) {
                            DetailView(asset: a)
                        } else {
                            Text("This holding was removed.")
                        }
                    }
            }
            .id(tab)
            .safeAreaInset(edge: .bottom, spacing: 0) { menuBar(pal) }

            if settings.name.isEmpty {
                WelcomeView().transition(.opacity)
            }
            if locked && settings.lock {
                LockView { locked = false }.transition(.opacity)
            }
        }
        .environment(\.pal, pal)
        .tint(pal.accent)
        .sheet(isPresented: $showAdd) { AddView().environmentObject(store).environment(\.pal, pal) }
        .onAppear {
            if store.refreshedAt == 0 || Date().timeIntervalSince1970 * 1000 - Double(store.refreshedAt) > 15 * 60 * 1000 {
                Task { await store.refresh() }
            }
        }
        .onChange(of: phase) { p in
            if p == .background {
                leftAt = Date()
            } else if p == .active {
                if settings.lock, let t = leftAt, Date().timeIntervalSince(t) > 30 { locked = true }
                leftAt = nil
                if Date().timeIntervalSince1970 * 1000 - Double(store.refreshedAt) > 15 * 60 * 1000 {
                    Task { await store.refresh() }
                }
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch tab {
        case 0: DashboardView(showAdd: $showAdd)
        case 1: PortfolioView(showAdd: $showAdd)
        case 2: MarketsView()
        default: MoreView()
        }
    }

    /// Floating card menu with a soft fade above it; the page colour runs under it to the bottom edge.
    private func menuBar(_ pal: Palette) -> some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [pal.bg.opacity(0), pal.bg], startPoint: .top, endPoint: .bottom).frame(height: 16)
            HStack(spacing: 0) {
                ForEach(0..<RootView.tabs.count, id: \.self) { i in
                    Button {
                        if tab == i { paths[i] = NavigationPath() } else { tab = i }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: RootView.tabs[i].1)
                                .font(.system(size: 19, weight: .semibold))
                                .frame(width: 58, height: 32)
                                .background(tab == i ? pal.navPill : Color.clear, in: Capsule())
                            Text(RootView.tabs[i].0).font(.caption.weight(tab == i ? .semibold : .regular))
                        }
                        .foregroundStyle(tab == i ? pal.text : pal.sub)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 10)
            .background(pal.nav, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(pal.outline, lineWidth: 1))
            .shadow(color: .black.opacity(pal.dark ? 0.4 : 0.1), radius: 16, y: 4)
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            .background(pal.bg)
        }
        .background(pal.bg.ignoresSafeArea(edges: .bottom).padding(.top, 16))
    }
}

struct WelcomeView: View {
    @Environment(\.pal) var pal
    @EnvironmentObject var settings: Settings
    @State var name = ""

    var body: some View {
        ZStack {
            pal.bg.ignoresSafeArea()
            VStack(spacing: 22) {
                Spacer()
                LogoMark(size: 96)
                Text("Welcome to Portfolio").font(.largeTitle.weight(.bold)).foregroundStyle(pal.text)
                Text("Stocks, mutual funds, SBI Life ULIP, deposits and loans — all in one place.")
                    .font(.body).foregroundStyle(pal.sub).multilineTextAlignment(.center)
                TextField("What should we call you?", text: $name)
                    .textInputAutocapitalization(.words)
                    .padding(16)
                    .background(pal.card2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(pal.text)
                PillButton(title: "Continue") {
                    let n = name.trimmingCharacters(in: .whitespaces)
                    withAnimation { settings.name = n.isEmpty ? "Investor" : n }
                }
                Spacer()
                Spacer()
                Text("Developed by Dinesh Kumar").font(.footnote).foregroundStyle(pal.sub)
            }
            .padding(28)
        }
    }
}

struct LockView: View {
    @Environment(\.pal) var pal
    let unlocked: () -> Void

    var body: some View {
        ZStack {
            pal.bg.ignoresSafeArea()
            VStack(spacing: 20) {
                LogoMark(size: 80)
                Text("Portfolio is locked").font(.title2.weight(.bold)).foregroundStyle(pal.text)
                PillButton(title: "Unlock") { ask() }.frame(maxWidth: 240)
            }
            VStack {
                Spacer()
                Text("Developed by Dinesh Kumar").font(.footnote).foregroundStyle(pal.sub).padding(.bottom, 24)
            }
        }
        .onAppear { ask() }
    }

    private func ask() {
        Settings.authenticate("Unlock Portfolio") { ok in
            if ok { withAnimation { unlocked() } }
        }
    }
}
