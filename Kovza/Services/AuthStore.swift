import Foundation
import Security

/// حسابات كوفزا: المصادقة تتم على الخادم، وتُحفظ بيانات الحساب غير السرية محليًا فقط.
@MainActor
final class AuthStore: ObservableObject {
    @Published private(set) var user: KovzaUser?
    @Published private(set) var profiles: [KovzaProfile] = []
    @Published var activeProfile: KovzaProfile? {
        didSet {
            if let id = activeProfile?.id {
                defaults.set(id, forKey: activeProfileKey)
            } else {
                defaults.removeObject(forKey: activeProfileKey)
            }
        }
    }
    @Published var errorMessage: String?
    @Published private(set) var isLoading = false

    /// لا تتضمن كلمة مرور أو تجزئة أو salt؛ التوافق مع JSON القديم يحذف الحقول الزائدة عند إعادة الحفظ.
    private struct StoredAccount: Codable {
        var user: KovzaUser
        var profiles: [KovzaProfile]
    }

    private let defaults = UserDefaults.standard
    private let accountsKey = "kovza.accounts.v1"
    private let sessionKey = "kovza.sessionUserId"
    private let activeProfileKey = "kovza.activeProfileId"

    var backendURL: String {
        get { defaults.string(forKey: "kovza.backendURL") ?? "https://kovza.dayyifna.live/api" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/")), forKey: "kovza.backendURL") }
    }

    init() {
        migrateLegacyCredentials()
        if let id = defaults.string(forKey: sessionKey),
           let account = loadAccounts().first(where: { $0.user.id == id }) {
            user = account.user
            profiles = account.profiles
            if let selectedID = defaults.string(forKey: activeProfileKey) {
                activeProfile = account.profiles.first(where: { $0.id == selectedID })
            }
        }
    }

    // MARK: - تسجيل ودخول

    func register(name: String, email: String, password: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard cleanName.count >= 2 else { errorMessage = "اكتب اسمك."; return }
        guard cleanEmail.contains("@"), cleanEmail.contains(".") else {
            errorMessage = "البريد الإلكتروني غير صحيح."; return
        }
        guard password.count >= 8 else {
            errorMessage = "كلمة السر ٨ أحرف على الأقل."; return
        }
        authenticate(path: "auth/register", name: cleanName, email: cleanEmail, password: password)
    }

    func login(email: String, password: String) {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard cleanEmail.contains("@"), !password.isEmpty else {
            errorMessage = "أدخل البريد وكلمة السر."; return
        }
        authenticate(path: "auth/login", name: nil, email: cleanEmail, password: password)
    }

    private func authenticate(path: String, name: String?, email: String, password: String) {
        guard !isLoading else { return }
        errorMessage = nil
        isLoading = true
        Task {
            defer { isLoading = false }
            guard let base = validatedBackendURL(), let url = endpoint(path, base: base) else {
                errorMessage = "عنوان الخادم غير صالح. استخدم HTTPS لخادم كوفزا."
                return
            }
            var body: [String: String] = ["email": email, "password": password]
            if let name { body["name"] = name }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    errorMessage = "تعذّر التحقق من استجابة الخادم."
                    return
                }
                guard (200...299).contains(http.statusCode),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let token = json["token"] as? String,
                      let serverUser = json["user"] as? [String: Any],
                      let userID = serverUser["id"] as? String else {
                    errorMessage = Self.authError(status: http.statusCode, data: data, isRegister: path == "auth/register")
                    return
                }
                let accountUser = KovzaUser(
                    id: userID,
                    name: (serverUser["name"] as? String) ?? name ?? email,
                    email: (serverUser["email"] as? String) ?? email
                )
                let serverProfiles = Self.parseProfiles(json["profiles"])
                    ?? Self.parseProfiles(json["profile"])
                    ?? []
                guard !serverProfiles.isEmpty else {
                    errorMessage = "تم التحقق من الحساب، لكن الخادم لم يُرجع بروفايلًا. حدّث الخادم ثم أعد المحاولة."
                    return
                }
                Keychain.save(token, for: "kovza.token")
                let account = StoredAccount(user: accountUser, profiles: serverProfiles)
                saveAccounts(loadAccounts().filter { $0.user.id != accountUser.id } + [account])
                startSession(account)
            } catch {
                errorMessage = "تعذّر الاتصال بالخادم. تحقق من اتصال الإنترنت وحاول مجددًا."
            }
        }
    }

    static func parseProfiles(_ value: Any?) -> [KovzaProfile]? {
        let entries: [[String: Any]]
        if let list = value as? [[String: Any]] {
            entries = list
        } else if let profile = value as? [String: Any] {
            entries = [profile]
        } else {
            return nil
        }
        let parsed = entries.compactMap { entry -> KovzaProfile? in
            guard let id = entry["id"] as? String, let name = entry["name"] as? String else { return nil }
            return KovzaProfile(id: id, name: name,
                                colorHex: (entry["color"] as? String) ?? (entry["colorHex"] as? String) ?? "#E5A95C",
                                isKids: (entry["isKids"] as? Bool) ?? false)
        }
        return parsed.isEmpty ? nil : parsed
    }

    private static func authError(status: Int, data: Data, isRegister: Bool) -> String {
        if isRegister && (status == 409 || status == 400) {
            return "تعذّر إنشاء الحساب؛ قد يكون البريد مسجلًا مسبقًا أو البيانات غير مكتملة."
        }
        if status == 401 || status == 403 { return "البريد أو كلمة السر غير صحيحة." }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = json["error"] as? String, !error.isEmpty {
            return error
        }
        return "تعذّر إكمال العملية على الخادم (\(status)). حاول مجددًا."
    }

    // MARK: - حذف الحساب والجلسة

    /// لا تُنهى الجلسة محليًا إلا بعد تأكيد حذف الحساب والبيانات من الخادم.
    func deleteAccount() {
        guard !isLoading else { return }
        guard let token = Keychain.read("kovza.token"),
              let base = validatedBackendURL(),
              let url = endpoint("me", base: base) else {
            errorMessage = "تعذّر التحقق من الجلسة مع الخادم؛ لم يُحذف شيء."
            return
        }
        isLoading = true
        Task {
            defer { isLoading = false }
            var request = URLRequest(url: url)
            request.httpMethod = "DELETE"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let status = (response as? HTTPURLResponse)?.statusCode,
                      (200...299).contains(status) else {
                    errorMessage = "تعذّر حذف الحساب من الخادم. لم يُحذف شيء؛ حاول مجددًا."
                    return
                }
                if let user { saveAccounts(loadAccounts().filter { $0.user.id != user.id }) }
                logout()
            } catch {
                errorMessage = "تعذّر الاتصال بالخادم. لم يُحذف الحساب؛ حاول مجددًا."
            }
        }
    }

    func logout() {
        user = nil
        profiles = []
        activeProfile = nil
        defaults.removeObject(forKey: sessionKey)
        defaults.removeObject(forKey: activeProfileKey)
        Keychain.delete("kovza.token")
        errorMessage = nil
    }

    // MARK: - البروفايلات (حتى ٥)

    func addProfile(name: String, colorHex: String, isKids: Bool) {
        guard profiles.count < 5 else { errorMessage = "الحد الأقصى خمسة بروفايلات."; return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { errorMessage = "اكتب اسمًا للبروفايل."; return }
        guard let token = Keychain.read("kovza.token"), let base = validatedBackendURL(),
              let url = endpoint("profiles", base: base) else {
            errorMessage = "سجّل الدخول من جديد قبل إضافة بروفايل."
            return
        }
        Task {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.httpBody = try? JSONSerialization.data(withJSONObject: [
                "name": clean, "color": colorHex, "isKids": isKids
            ])
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let status = (response as? HTTPURLResponse)?.statusCode,
                      (200...299).contains(status),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let created = Self.parseProfiles(json["profile"])?.first else {
                    errorMessage = "تعذّرت إضافة البروفايل إلى الحساب."
                    return
                }
                profiles.append(created)
                persistProfiles()
            } catch {
                errorMessage = "تعذّر الاتصال بالخادم لإضافة البروفايل."
            }
        }
    }

    func deleteProfile(_ profile: KovzaProfile) {
        guard profiles.count > 1 else { errorMessage = "لا يمكن حذف آخر بروفايل في الحساب."; return }
        guard let token = Keychain.read("kovza.token"), let base = validatedBackendURL(),
              let url = endpoint("profiles/\(profile.id)", base: base) else {
            errorMessage = "تعذّر التحقق من الجلسة؛ لم يُحذف البروفايل."
            return
        }
        Task {
            var request = URLRequest(url: url)
            request.httpMethod = "DELETE"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                guard let status = (response as? HTTPURLResponse)?.statusCode,
                      (200...299).contains(status) else {
                    errorMessage = "تعذّر حذف البروفايل من الخادم."
                    return
                }
                profiles.removeAll { $0.id == profile.id }
                if activeProfile?.id == profile.id { activeProfile = nil }
                persistProfiles()
            } catch {
                errorMessage = "تعذّر الاتصال بالخادم؛ لم يُحذف البروفايل."
            }
        }
    }

    // MARK: - تخزين محلي غير سري

    private func startSession(_ account: StoredAccount) {
        errorMessage = nil
        user = account.user
        profiles = account.profiles
        defaults.set(account.user.id, forKey: sessionKey)
        if let selectedID = defaults.string(forKey: activeProfileKey) {
            activeProfile = account.profiles.first(where: { $0.id == selectedID })
        } else {
            activeProfile = nil
        }
    }

    private func persistProfiles() {
        guard let user else { return }
        var accounts = loadAccounts()
        guard let index = accounts.firstIndex(where: { $0.user.id == user.id }) else { return }
        accounts[index].profiles = profiles
        saveAccounts(accounts)
    }

    private func loadAccounts() -> [StoredAccount] {
        guard let data = defaults.data(forKey: accountsKey),
              let decoded = try? JSONDecoder().decode([StoredAccount].self, from: data) else { return [] }
        return decoded
    }

    private func saveAccounts(_ accounts: [StoredAccount]) {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        defaults.set(data, forKey: accountsKey)
    }

    /// يقرأ البنية القديمة المتوافقة ثم يعيد كتابتها دون حقول passwordHash أو salt.
    private func migrateLegacyCredentials() {
        guard let data = defaults.data(forKey: accountsKey),
              let decoded = try? JSONDecoder().decode([StoredAccount].self, from: data),
              let sanitized = try? JSONEncoder().encode(decoded) else { return }
        defaults.set(sanitized, forKey: accountsKey)
    }

    private func validatedBackendURL() -> URL? {
        let value = backendURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1"].contains(url.host?.lowercased() ?? "")),
              url.host != nil else { return nil }
        return url
    }

    private func endpoint(_ path: String, base: URL) -> URL? {
        let root = base.absoluteString.hasSuffix("/") ? base.absoluteString : base.absoluteString + "/"
        return URL(string: root + path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
    }
}

enum Keychain {
    static func save(_ value: String, for key: String) {
        delete(key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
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
