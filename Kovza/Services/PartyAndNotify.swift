import Foundation
import UserNotifications

/// تنبيه صدور الحلقة: إشعار محلي مجدول على موعد الحلقة القادمة.
enum EpisodeNotifier {
    static func schedule(title: String, season: Int, number: Int, airDate: String) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return false }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "Asia/Riyadh")
        guard let day = formatter.date(from: airDate) else { return false }
        // TMDB يعطي تاريخ اليوم دون ساعة؛ التنبيه صباح يوم الصدور بتوقيت الرياض.
        var components = Calendar(identifier: .gregorian)
            .dateComponents(in: TimeZone(identifier: "Asia/Riyadh")!, from: day)
        components.hour = 9
        components.minute = 0
        let content = UNMutableNotificationContent()
        content.title = "حلقة جديدة من \(title)"
        content.body = "الموسم \(season) · الحلقة \(number) صدرت اليوم."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(
            identifier: "kovza-episode-\(title)-\(season)-\(number)",
            content: content, trigger: trigger)
        do { try await center.add(request); return true } catch { return false }
    }
}

/// مشاهدة جماعية: غرفة برمز، والمضيف يزامن الموضع والتشغيل.
@MainActor
final class PartyStore: ObservableObject {
    @Published var roomCode: String?
    @Published var members: [String] = []
    @Published var errorMessage: String?

    private var base: URL {
        URL(string: UserDefaults.standard.string(forKey: "kovza.backendURL")
            ?? "https://kovza.dayyifna.live/api")!
    }

    private func request(_ path: String, method: String, body: [String: Any]? = nil) async -> [String: Any]? {
        guard let token = Keychain.read("kovza.token") else {
            errorMessage = "سجّل دخولك أولًا للمشاهدة الجماعية."
            return nil
        }
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (200...299).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else {
            errorMessage = "تعذر الاتصال بغرفة المشاهدة."
            return nil
        }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    func create(item: MediaItem) async {
        guard let json = await request("/party", method: "POST",
                                       body: ["itemId": item.id, "title": item.title]),
              let room = json["room"] as? [String: Any] else { return }
        roomCode = room["code"] as? String
        members = room["members"] as? [String] ?? []
        errorMessage = nil
    }

    func join(code: String) async -> (itemId: String, title: String)? {
        let clean = code.trimmingCharacters(in: .whitespaces).uppercased()
        guard let json = await request("/party/\(clean)", method: "PUT", body: ["join": true]),
              let room = json["room"] as? [String: Any] else { return nil }
        roomCode = clean
        members = room["members"] as? [String] ?? []
        errorMessage = nil
        return (room["itemId"] as? String ?? "", room["title"] as? String ?? "")
    }

    func push(position: Double, playing: Bool) async {
        guard let roomCode else { return }
        _ = await request("/party/\(roomCode)", method: "PUT",
                          body: ["positionSeconds": position, "playing": playing])
    }

    func pull() async -> (position: Double, playing: Bool)? {
        guard let roomCode,
              let json = await request("/party/\(roomCode)", method: "GET"),
              let room = json["room"] as? [String: Any] else { return nil }
        members = room["members"] as? [String] ?? members
        return ((room["positionSeconds"] as? NSNumber)?.doubleValue ?? 0,
                (room["playing"] as? Bool) ?? false)
    }

    func leave() { roomCode = nil; members = [] }
}
