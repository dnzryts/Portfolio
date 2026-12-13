import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct MoreView: View {
    @Environment(\.pal) var pal
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings

    @State var importing = false
    @State var pending: Data?
    @State var askPassword = false
    @State var password = ""
    @State var confirmRestore = false
    @State var restoreData: Data?
    @State var notice: String?
    @State var showNotice = false
    @State var share: [Any] = []
    @State var sharing = false
    @State var askExportPassword = false
    @State var exportPassword = ""
    @State var editingName = false
    @State var newName = ""

    var body: some View {
        let _ = store.rev
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "More")

                CardBox(padding: 18) {
                    HStack(spacing: 14) {
                        LogoMark(size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(settings.name.isEmpty ? "Your name" : settings.name).font(.headline).foregroundStyle(pal.text)
                            Text("Shown in the greeting").font(.caption).foregroundStyle(pal.sub)
                        }
                        Spacer()
                        Button("Change") { newName = settings.name; editingName = true }.foregroundStyle(pal.accent)
                    }
                }

                SectionTitle(text: "Appearance")
                CardBox(padding: 18) {
                    HStack(spacing: 8) {
                        Chip(title: "System", selected: settings.theme == 0) { settings.theme = 0 }
                        Chip(title: "Light", selected: settings.theme == 1) { settings.theme = 1 }
                        Chip(title: "Dark", selected: settings.theme == 2) { settings.theme = 2 }
                    }
                    Toggle(isOn: $settings.privacy) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Hide amounts").foregroundStyle(pal.text)
                            Text("Same as the eye button").font(.caption).foregroundStyle(pal.sub)
                        }
                    }
                    .tint(pal.accent)
                }

                SectionTitle(text: "Security")
                CardBox(padding: 18) {
                    Toggle(isOn: Binding(get: { settings.lock }, set: { on in
                        Settings.authenticate(on ? "Turn on the app lock" : "Turn off the app lock") { ok in if ok { settings.lock = on } }
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Face ID lock").foregroundStyle(pal.text)
                            Text("Asks when you open the app, or come back after 30 seconds").font(.caption).foregroundStyle(pal.sub)
                        }
                    }
                    .tint(pal.accent)
                }

                if store.owners.count > 1 || store.ccyOf("Me") != "INR" || store.mixed {
                    SectionTitle(text: "Currency per person")
                    CardBox(padding: 18) {
                        ForEach(store.owners, id: \.self) { o in
                            HStack {
                                Text(o).foregroundStyle(pal.text)
                                Spacer()
                                CurrencyMenu(code: store.ccyOf(o)) { store.setCcy(o, $0) }
                            }
                        }
                        Text("Amounts stay in each person's own currency; nothing is converted.").font(.caption).foregroundStyle(pal.sub)
                    }
                } else {
                    SectionTitle(text: "Currency")
                    CardBox(padding: 18) {
                        HStack {
                            Text("Your currency").foregroundStyle(pal.text)
                            Spacer()
                            CurrencyMenu(code: store.ccyOf("Me")) { store.setCcy("Me", $0) }
                        }
                    }
                }

                SectionTitle(text: "Backup")
                CardBox(padding: 18) {
                    Text("Move your data from the Android app: there, use More › Share backup (or your automatic .ppbk backup file), save it to Files or send it to yourself, then restore it here.")
                        .font(.footnote).foregroundStyle(pal.sub)
                    PillButton(title: "Restore from a file") { importing = true }
                    PillButton(title: "Restore from clipboard", primary: false) { pasteBackup() }
                    PillButton(title: "Share backup", primary: false) { exportPlain() }
                    PillButton(title: "Share password-protected backup", primary: false) { exportPassword = ""; askExportPassword = true }
                }

                SectionTitle(text: "About this app")
                CardBox(padding: 18) {
                    HStack(spacing: 14) {
                        LogoMark(size: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Portfolio").font(.headline).foregroundStyle(pal.text)
                            Text("Installed version " + appVersion).font(.subheadline).foregroundStyle(pal.sub)
                        }
                    }
                    Text("What's new in " + WhatsNew.version).font(.subheadline.weight(.semibold)).foregroundStyle(pal.text).padding(.top, 4)
                    ForEach(WhatsNew.items, id: \.self) { item in
                        Text("•  " + item).font(.footnote).foregroundStyle(pal.sub)
                    }
                }

                SectionTitle(text: "Support & contact")
                CardBox(padding: 18) {
                    SupportRow(emoji: "👨‍💻", title: "Developer", value: "Dinesh Kumar", url: nil)
                    SupportRow(emoji: "🐙", title: "Source code & issues", value: "github.com/dnzryts/portfolio",
                               url: URL(string: "https://github.com/dnzryts/portfolio"))
                }
            }
            .pageStyle()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let d = try? Data(contentsOf: url) { received(d) } else { say("Couldn't read that file.") }
            case .failure(let e):
                say(e.localizedDescription)
            }
        }
        .alert("Backup password", isPresented: $askPassword) {
            SecureField("Password", text: $password)
            Button("Restore") { decryptPending() }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            Text("This backup is protected. Enter the password you set in the Android app.")
        }
        .alert("Replace everything on this iPhone?", isPresented: $confirmRestore) {
            Button("Restore", role: .destructive) { applyRestore() }
            Button("Cancel", role: .cancel) { restoreData = nil }
        } message: {
            Text("Your holdings here will be replaced by the ones in the backup.")
        }
        .alert("Password for the backup", isPresented: $askExportPassword) {
            SecureField("Password", text: $exportPassword)
            Button("Share") { exportEncrypted() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll need this password to restore it, on iPhone or Android.")
        }
        .alert("Your name", isPresented: $editingName) {
            TextField("Name", text: $newName)
            Button("Save") { settings.name = newName.trimmingCharacters(in: .whitespaces) }
            Button("Cancel", role: .cancel) {}
        }
        .alert(notice ?? "", isPresented: $showNotice) { Button("OK", role: .cancel) {} }
        .sheet(isPresented: $sharing) { ShareSheet(items: share) }
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v)  ·  build \(b)"
    }

    private func say(_ s: String) {
        notice = s
        showNotice = true
    }

    private func received(_ d: Data) {
        if Backup.isEncrypted(d) {
            pending = d
            password = ""
            askPassword = true
        } else {
            restoreData = d
            confirmRestore = true
        }
    }

    private func pasteBackup() {
        guard let s = UIPasteboard.general.string, !s.isEmpty else { say("The clipboard is empty. Copy the backup text first."); return }
        received(Data(s.utf8))
    }

    private func decryptPending() {
        guard let d = pending else { return }
        pending = nil
        do {
            restoreData = try Backup.decrypt(d, password: password)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { confirmRestore = true }
        } catch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { say(error.localizedDescription) }
        }
    }

    private func applyRestore() {
        guard let d = restoreData else { return }
        restoreData = nil
        do {
            try store.restore(d)
            say("Restored \(store.assets.count) holdings. Updating prices…")
            Task { await store.refresh() }
        } catch {
            say(error.localizedDescription)
        }
    }

    private func exportPlain() {
        guard let d = try? store.toJSON() else { return }
        shareFile(d, name: "portfolio-backup-\(Day.iso(Day.today)).json")
    }

    private func exportEncrypted() {
        guard !exportPassword.isEmpty else { say("Enter a password."); return }
        guard let d = try? store.toJSON(), let e = try? Backup.encrypt(d, password: exportPassword) else { say("Couldn't create the backup."); return }
        shareFile(e, name: "portfolio-backup.ppbk")
    }

    private func shareFile(_ d: Data, name: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try d.write(to: url, options: .atomic)
            share = [url]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { sharing = true }
        } catch {
            say(error.localizedDescription)
        }
    }
}

struct CurrencyMenu: View {
    @Environment(\.pal) var pal
    let code: String
    let pick: (String) -> Void
    var body: some View {
        Menu {
            ForEach(Fmt.currencies, id: \.code) { c in
                Button(c.flag + "  " + c.name + " (" + c.code + ")") { pick(c.code) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(Fmt.flag(code) + " " + code).fontWeight(.semibold)
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .foregroundStyle(pal.accent)
        }
    }
}

/// What changed in the installed version (shown in More › About this app).
enum WhatsNew {
    static let version = "1.0.2"
    static let items = [
        "About this app now shows just the installed version and what's new in it",
        "New Support & contact section with the developer and the project's source code link",
    ]
}

struct SupportRow: View {
    @Environment(\.pal) var pal
    @Environment(\.openURL) var openURL
    let emoji: String
    let title: String
    let value: String
    let url: URL?

    var body: some View {
        Button {
            if let u = url { openURL(u) }
        } label: {
            HStack(spacing: 14) {
                Text(emoji).font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption).foregroundStyle(pal.sub)
                    Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(url == nil ? pal.text : pal.accent)
                }
                Spacer()
                if url != nil { Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(pal.accent) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(url == nil)
    }
}
