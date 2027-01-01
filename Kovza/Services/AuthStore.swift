import Foundation
import CryptoKit
import Security

/// حسابات كوفزا: تسجيل ودخول وبروفايلات.
/// يعمل محليًا فورًا، ويزامن مع باك-إند كوفزا عند ضبط عنوانه في الإعدادات.
@MainActor
final class AuthStore: ObservableObject {
    @Published private(set) var user: KovzaUser?
    @Published private(set) var profiles: [KovzaProfile] = []
    @Published var activeProfile: KovzaProfile?
    @Published var errorMessage: String?

    private struct StoredAccount: Codable {
        var user: KovzaUser
        var salt: String
        var passwordHash: String
        var profiles: [KovzaProfile]
    }

    private let defaults = UserDefaults.standard
    private let accountsKey = "kovza.accounts.v1"
    private let sessionKey = "kovza.sessionUserId"

    var backendURL: String {
        get { defaults.string(forKey: "kovza.backendURL") ?? "https://kovza.dayyifna.live/api" }
        set { defaults.set(newValue, forKey: "kovza.backendURL") }
    }

    init() {
        if let id = defaults.string(forKey: sessionKey),
           let account = loadAccounts().first(where: { $0.user.id == id }) {
            user = account.user
            profiles = account.profiles
        }
    }

    // MARK: - تسجيل ودخول

    func register(name: String, email: String, password: String) {
        let cleanName = name.trimmingCharacters(in: .whitespaces)
        let cleanEmail = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard cleanName.count >= 2 else { errorMessage = "اكتب اسمك."; return }
        guard cleanEmail.contains("@"), cleanEmail.contains(".") else {
            errorMessage = "البريد غير صحيح."; return
        }
        guard password.count >= 8 else {
            errorMessage = "كلمة السر ٨ أحرف على الأقل."; return
        }
        var accounts = loadAccounts()
        guard !accounts.contains(where: { $0.user.email == cleanEmail }) else {
            errorMessage = "هذا البريد مسجل من قبل. سجّل دخولك."; return
        }
        let salt = UUID().uuidString
        let account = StoredAccount(
            user: KovzaUser(id: UUID().uuidString, name: cleanName, email: cleanEmail),
            salt: salt,
            passwordHash: hash(password, salt: salt),
            profiles: [KovzaProfile(id: UUID().uuidString, name: cleanName, colorHex: "#E5A95C")]
        )
        accounts.append(account)
        saveAccounts(accounts)
        startSession(account)
        Task { await syncAuth(path: "/auth/register", name: cleanName, email: cleanEmail, password: password) }
    }

    func login(email: String, password: String) {
        let cleanEmail = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard let account = loadAccounts().first(where: { $0.user.email == cleanEmail }),
              account.passwordHash == hash(password, salt: account.salt) else {
            errorMessage = "البريد أو كلمة السر غير صحيحة."
            return
        }
        startSession(account)
        Task { await syncAuth(path: "/auth/login", name: nil, email: cleanEmail, password: password) }
    }

    func deleteAccount() {
        if let user {
            saveAccounts(loadAccounts().filter { $0.user.id != user.id })
        }
        Task {
            if let base = URL(string: backendURL), !backendURL.isEmpty,
               let token = Keychain.read("kovza.token") {
                var request = URLRequest(url: base.appendingPathComponent("/me"))
                request.httpMethod = "DELETE"
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                _ = try? await URLSession.shared.data(for: request)
            }
        }
        logout()
    }

    func logout() {
        user = nil; profiles = []; activeProfile = nil
        defaults.removeObject(forKey: sessionKey)
        Keychain.delete("kovza.token")
    }

    // MARK: - البروفايلات (حتى ٥)

    func addProfile(name: String, colorHex: String, isKids: Bool) {
        guard profiles.count < 5 else { errorMessage = "الحد الأقصى خمسة بروفايلات."; return }
        let clean = name.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        profiles.append(KovzaProfile(id: UUID().uuidString, name: clean,
                                     colorHex: colorHex, isKids: isKids))
        persistProfiles()
    }

    func deleteProfile(_ profile: KovzaProfile) {
        profiles.removeAll { $0.id == profile.id }
        if activeProfile?.id == profile.id { activeProfile = nil }
        persistProfiles()
    }

    // MARK: - داخلي

    private func startSession(_ account: StoredAccount) {
        errorMessage = nil
        user = account.user
        profiles = account.profiles
        activeProfile = nil
        defaults.set(account.user.id, forKey: sessionKey)
    }

    private func persistProfiles() {
        guard let user else { return }
        var accounts = loadAccounts()
        if let i = accounts.firstIndex(where: { $0.user.id == user.id }) {
            accounts[i].profiles = profiles
            saveAccounts(accounts)
        }
        Task { await syncProfiles() }
    }

    private func hash(_ password: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + ":" + password).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func loadAccounts() -> [StoredAccount] {
        guard let data = defaults.data(forKey: accountsKey),
              let decoded = try? JSONDecoder().decode([StoredAccount].self, from: data)
        else { return [] }
        return decoded
    }

    private func saveAccounts(_ accounts: [StoredAccount]) {
        if let data = try? JSONEncoder().encode(accounts) {
            defaults.set(data, forKey: accountsKey)
        }
    }

    // MARK: - مزامنة الباك-إند (اختيارية عند ضبط العنوان)

    private func syncAuth(path: String, name: String?, email: String, password: String) async {
        guard let base = URL(string: backendURL), !backendURL.isEmpty else { return }
        var body: [String: String] = ["email": email, "password": password]
        if let name { body["name"] = name }
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["token"] as? String else { return }
        Keychain.save(token, for: "kovza.token")
    }

    private func syncProfiles() async {
        guard let base = URL(string: backendURL), !backendURL.isEmpty,
              let token = Keychain.read("kovza.token") else { return }
        var request = URLRequest(url: base.appendingPathComponent("/profiles"))
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONEncoder().encode(["profiles": profiles])
        _ = try? await URLSession.shared.data(for: request)
    }
}

enum Keychain {
    static func save(_ value: String, for key: String) {
        delete(key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecValueData as String: Data(value.utf8),
        ]
        SecItemAdd(query as CFDictionary, nil)
    }
    static func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
