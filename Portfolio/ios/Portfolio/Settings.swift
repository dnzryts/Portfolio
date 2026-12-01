import Foundation
import LocalAuthentication

/// Small preferences, kept in UserDefaults.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var name: String { didSet { d.set(name, forKey: "name") } }
    /// 0 = follow the phone, 1 = light, 2 = dark
    @Published var theme: Int { didSet { d.set(theme, forKey: "theme") } }
    @Published var privacy: Bool { didSet { d.set(privacy, forKey: "privacy") } }
    @Published var lock: Bool { didSet { d.set(lock, forKey: "lock") } }
    /// Profile on screen ("" = everyone)
    var owner: String { didSet { d.set(owner, forKey: "owner") } }

    init() {
        name = d.string(forKey: "name") ?? ""
        theme = d.integer(forKey: "theme")
        privacy = d.bool(forKey: "privacy")
        lock = d.bool(forKey: "lock")
        owner = d.string(forKey: "owner") ?? ""
    }

    var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 5 ? "Good night" : h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening"
        let n = name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? part : "\(part), \(n.components(separatedBy: " ").first ?? n)"
    }

    /// Face ID / Touch ID, falling back to the phone passcode.
    static func authenticate(_ reason: String, _ done: @escaping (Bool) -> Void) {
        let c = LAContext()
        var err: NSError?
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { done(true); return }
        c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async { done(ok) }
        }
    }
}
