import SwiftUI
import AVFoundation
import UIKit

private struct PartyRoom: Decodable, Identifiable {
    var code: String = ""
    var hostId: String = ""
    var itemId: String = ""
    var title: String = "غرفة مشاهدة"
    var episodeSeason: Int?
    var episodeNumber: Int?
    var positionSeconds: Double = 0
    var playing: Bool = false
    var updatedAt: String = ""
    var stateUpdatedAt: String = ""
    var members: [String] = []
    var isHost: Bool = false

    var id: String { code }

    private enum CodingKeys: String, CodingKey {
        case code, hostId, itemId, title, episodeSeason, episodeNumber
        case positionSeconds, playing, updatedAt, stateUpdatedAt, members, isHost
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        code = try values.decodeIfPresent(String.self, forKey: .code) ?? ""
        hostId = try values.decodeIfPresent(String.self, forKey: .hostId) ?? ""
        itemId = try values.decodeIfPresent(String.self, forKey: .itemId) ?? ""
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? "غرفة مشاهدة"
        episodeSeason = try values.decodeIfPresent(Int.self, forKey: .episodeSeason)
        episodeNumber = try values.decodeIfPresent(Int.self, forKey: .episodeNumber)
        positionSeconds = try values.decodeIfPresent(Double.self, forKey: .positionSeconds) ?? 0
        playing = try values.decodeIfPresent(Bool.self, forKey: .playing) ?? false
        updatedAt = try values.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
        stateUpdatedAt = try values.decodeIfPresent(String.self, forKey: .stateUpdatedAt) ?? ""
        members = try values.decodeIfPresent([String].self, forKey: .members) ?? []
        isHost = try values.decodeIfPresent(Bool.self, forKey: .isHost) ?? false
    }
}

private struct PartyChatMessage: Decodable, Identifiable {
    var id: String = UUID().uuidString
    var text: String = ""
    var sender: String = "عضو"
    var createdAt: String = ""
    var sequence: Int = 0

    private enum CodingKeys: String, CodingKey { case id, text, sender, name, userName, createdAt, sequence, cursor }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let stringID = try? values.decode(String.self, forKey: .id) { id = stringID }
        else if let numberID = try? values.decode(Int.self, forKey: .id) { id = String(numberID) }
        text = try values.decodeIfPresent(String.self, forKey: .text) ?? ""
        sender = try values.decodeIfPresent(String.self, forKey: .sender)
            ?? values.decodeIfPresent(String.self, forKey: .name)
            ?? values.decodeIfPresent(String.self, forKey: .userName) ?? "عضو"
        createdAt = try values.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        sequence = try values.decodeIfPresent(Int.self, forKey: .sequence)
            ?? values.decodeIfPresent(Int.self, forKey: .cursor)
            ?? (Int(id) ?? 0)
    }
}

private struct PartyRequestError: LocalizedError {
    let message: String
    var statusCode: Int? = nil
    var errorDescription: String? { message }
}

struct PartyRoomsView: View {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var catalog: CatalogStore
    @EnvironmentObject private var addonClient: AddonClient

    @State private var room: PartyRoom?
    @State private var joinCode = ""
    @State private var chatText = ""
    @State private var messages: [PartyChatMessage] = []
    @State private var chatCursor = 0
    @State private var searchPresented = false
    @State private var errorMessage: String?
    @State private var playbackMessage: String?
    @State private var isBusy = false
    @State private var isRefreshing = false
    @State private var showCloseConfirmation = false
    @State private var player: AVPlayer?
    @State private var resolvingItemId: String?
    @State private var playbackSelectionID: String?
    @State private var playbackAnchorPosition = 0.0
    @State private var playbackAnchorUptime = 0.0

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        KovzaHeader()
                        Text("غرف المشاهدة").kovzaFont(32)
                        Text("أنشئ غرفة فارغة أو انضم إلى أصدقائك، ثم اختاروا عملًا للمشاهدة معًا.")
                            .kovzaFont(15).foregroundStyle(Color.kovzaSlate)

                        if let room {
                            roomCard(room)
                            chatCard(proxy: proxy)
                        } else {
                            createCard
                            joinCard
                        }

                        if let errorMessage {
                            Text(errorMessage).kovzaFont(14).foregroundStyle(Color.kovzaGold)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .padding(20)
                }
                .kovzaScreen()
                .toolbar(.hidden, for: .navigationBar)
                .sheet(isPresented: $searchPresented) {
                    PartyMediaSearchView { item, episode in Task { await chooseItem(item, episode: episode) } }
                        .environmentObject(catalog)
                        .environmentObject(auth)
                        .environment(\.layoutDirection, .rightToLeft)
                }
                .confirmationDialog("إغلاق الغرفة؟", isPresented: $showCloseConfirmation, titleVisibility: .visible) {
                    Button("إغلاق الغرفة للجميع", role: .destructive) { Task { await leaveOrClose() } }
                    Button("إلغاء", role: .cancel) { }
                } message: {
                    Text("سيُخرج الإغلاق جميع الأعضاء وينهي الغرفة.")
                }
                .task(id: room?.code) {
                    guard let code = room?.code, !code.isEmpty else { return }
                    await loadChat(reset: true)
                    await listenToEvents(code: code)
                }
                .task(id: room?.code) {
                    guard room != nil else { return }
                    while !Task.isCancelled {
                        do { try await Task.sleep(nanoseconds: 3_000_000_000) }
                        catch { return }
                        guard !Task.isCancelled, let room, room.isHost, room.playing else { continue }
                        await sendPlaybackState(position: currentPosition, playing: true)
                    }
                }
                .onChange(of: selectedPlaybackKey) { _, key in
                    guard let room, key != nil else {
                        stopLocalPlayer()
                        return
                    }
                    guard playbackSelectionID != key else { return }
                    Task { await resolveAndPlay(room: room) }
                }
                .onChange(of: room?.positionSeconds) { _, _ in applyRemotePlaybackState() }
                .onChange(of: room?.playing) { _, _ in applyRemotePlaybackState() }
                .onChange(of: room?.stateUpdatedAt) { _, _ in
                    if let room { anchorPlayback(for: room) }
                    applyRemotePlaybackState()
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var createCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("إنشاء غرفة فارغة").kovzaFont(21)
            Text("ابدأوا بلا عنوان محدد، ويمكن للمضيف اختيار عمل من بحث TMDB بعد ذلك.")
                .kovzaFont(14).foregroundStyle(Color.kovzaSlate)
            Button { Task { await createRoom() } } label: { actionLabel("إنشاء غرفة مشاهدة", symbol: "plus") }
                .buttonStyle(.plain).disabled(isBusy)
        }
        .roomCardStyle()
    }

    private var joinCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("الانضمام إلى غرفة").kovzaFont(21)
            TextField("رمز الغرفة من ٦ أحرف", text: $joinCode)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .multilineTextAlignment(.leading)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .padding(14).background(Color.kovzaObsidian, in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: joinCode) { _, value in
                    joinCode = String(value.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(6))
                }
            Button { Task { await joinRoom() } } label: { actionLabel("انضمام", symbol: "person.2.badge.plus") }
                .buttonStyle(.plain).disabled(isBusy || joinCode.count != 6)
        }
        .roomCardStyle()
    }

    private func roomCard(_ room: PartyRoom) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text(room.isHost ? "غرفتك · المضيف" : "أنت في الغرفة")
                    .kovzaFont(14).foregroundStyle(Color.kovzaGold)
                Spacer()
                Text(room.code).font(.system(size: 17, weight: .bold, design: .monospaced))
                    .tracking(2).foregroundStyle(Color.kovzaAmber)
            }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(room.title.isEmpty ? "غرفة مشاهدة" : room.title).kovzaFont(23)
                    if !room.itemId.isEmpty {
                        let episodeLabel: String? = {
                            guard let season = room.episodeSeason, let number = room.episodeNumber else { return nil }
                            return "الموسم \(season) · الحلقة \(number)"
                        }()
                        Text(episodeLabel ?? "تم اختيار عمل · \(room.itemId)").font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color.kovzaSlate).lineLimit(1)
                    } else {
                        Text("لم يتم اختيار عمل بعد").kovzaFont(13).foregroundStyle(Color.kovzaSlate)
                    }
                }
                Spacer(minLength: 0)
                if room.isHost {
                    Button { searchPresented = true } label: {
                        Label(room.itemId.isEmpty ? "اختيار عمل" : "تغيير العمل", systemImage: "magnifyingglass")
                            .kovzaFont(14).foregroundStyle(Color.kovzaObsidian)
                            .padding(.horizontal, 13).padding(.vertical, 11)
                            .background(Color.kovzaAmber, in: Capsule())
                    }.buttonStyle(.plain)
                }
            }

            if let player {
                PartyPlayerView(player: player,
                                isPlaying: room.playing,
                                position: room.positionSeconds,
                                canControl: room.isHost,
                                onTogglePlayback: { Task { await sendPlaybackState(position: currentPosition, playing: !room.playing) } },
                                onSeek: { position in Task { await sendPlaybackState(position: position, playing: room.playing) } })
            } else if !room.itemId.isEmpty {
                HStack(spacing: 9) {
                    if resolvingItemId == room.itemId { ProgressView().tint(Color.kovzaAmber) }
                    Text(playbackMessage ?? "جارٍ البحث عن مصدر متاح على هذا الجهاز…")
                        .kovzaFont(13).foregroundStyle(Color.kovzaSlate)
                }
            }
            Text("مزامنة لحظية عبر الشبكة. تعتمد المشاهدة على توفر مصدر متوافق لدى كل عضو.")
                .kovzaFont(12).foregroundStyle(Color.kovzaSlate)

            HStack(spacing: 10) {
                ShareLink(item: "انضم إلى غرفة كوفزا: \(room.code)") {
                    Label("مشاركة الرمز", systemImage: "square.and.arrow.up")
                        .kovzaFont(14).foregroundStyle(Color.kovzaObsidian)
                        .padding(.horizontal, 13).padding(.vertical, 10).background(Color.kovzaAmber, in: Capsule())
                }
                Button { Task { await refreshRoom(silent: false) } } label: {
                    Label("تحديث", systemImage: "arrow.clockwise").kovzaFont(14).foregroundStyle(Color.kovzaSilver)
                }.buttonStyle(.plain).disabled(isBusy)
                Spacer()
                Button {
                    if room.isHost { showCloseConfirmation = true }
                    else { Task { await leaveOrClose() } }
                } label: {
                    Image(systemName: room.isHost ? "xmark.circle" : "rectangle.portrait.and.arrow.right")
                        .foregroundStyle(Color.kovzaGold).padding(9).background(Color.kovzaObsidian.opacity(0.65), in: Circle())
                }.buttonStyle(.plain).disabled(isBusy)
            }

            Divider().overlay(Color.kovzaSlate.opacity(0.35))
            VStack(alignment: .leading, spacing: 8) {
                Text("الأعضاء · \(room.members.count)").kovzaFont(17)
                ForEach(Array(room.members.enumerated()), id: \.offset) { index, member in
                    HStack(spacing: 8) {
                        Image(systemName: index == 0 ? "crown.fill" : "person.fill")
                            .foregroundStyle(index == 0 ? Color.kovzaAmber : Color.kovzaSlate)
                        Text(member).kovzaFont(14)
                        if index == 0 { Text("المضيف").kovzaFont(12).foregroundStyle(Color.kovzaSlate) }
                        Spacer()
                    }
                }
            }
        }
        .roomCardStyle()
    }

    private func chatCard(proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("الدردشة").kovzaFont(19)
            if messages.isEmpty {
                Text("لا توجد رسائل بعد. ابدأوا التحية!").kovzaFont(13).foregroundStyle(Color.kovzaSlate)
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(messages) { message in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(message.sender).kovzaFont(11).foregroundStyle(Color.kovzaAmber)
                            Text(message.text).kovzaFont(14).foregroundStyle(Color.kovzaSilver)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10).background(Color.kovzaObsidian.opacity(0.65), in: RoundedRectangle(cornerRadius: 11))
                        .id(message.id)
                    }
                }
            }
            HStack(spacing: 9) {
                Button { Task { await sendChatMessage(proxy: proxy) } } label: {
                    Image(systemName: "paperplane.fill").foregroundStyle(Color.kovzaObsidian)
                        .frame(width: 44, height: 44).background(Color.kovzaAmber, in: Circle())
                }.buttonStyle(.plain).disabled(chatText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                TextField("اكتب رسالة…", text: $chatText, axis: .vertical)
                    .textFieldStyle(KovzaRoomTextFieldStyle()).lineLimit(1...4)
                    .submitLabel(.send).onSubmit { Task { await sendChatMessage(proxy: proxy) } }
            }
        }
        .roomCardStyle()
    }

    private var currentPosition: Double {
        guard let time = player?.currentTime().seconds, time.isFinite else { return room?.positionSeconds ?? 0 }
        return max(0, time)
    }

    private var selectedPlaybackKey: String? {
        guard let room, !room.itemId.isEmpty else { return nil }
        return playbackKey(for: room)
    }

    private func playbackKey(for room: PartyRoom) -> String {
        "\(room.itemId)|\(room.episodeSeason ?? 0)|\(room.episodeNumber ?? 0)"
    }

    private func actionLabel(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol).kovzaFont(16).foregroundStyle(Color.kovzaObsidian)
            .frame(maxWidth: .infinity).padding(14)
            .background(Color.kovzaAmber, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @MainActor
    private func createRoom() async {
        await withBusy {
            let data = try await request("POST", route: "/party", body: ["title": "غرفة مشاهدة", "itemId": ""])
            guard let created = decodeRoom(data) else { throw PartyRequestError(message: "استجابة إنشاء الغرفة غير صالحة.") }
            install(created)
        }
    }

    @MainActor
    private func joinRoom() async {
        guard joinCode.count == 6 else { return }
        let code = joinCode
        await withBusy {
            let data = try await request("PUT", route: "/party/\(code)", body: ["join": true])
            guard let joined = decodeRoom(data) else { throw PartyRequestError(message: "استجابة الانضمام غير صالحة.") }
            install(joined)
        }
    }

    @MainActor
    private func chooseItem(_ item: MediaItem, episode: Episode?) async {
        guard let room, room.isHost else { return }
        searchPresented = false
        await withBusy {
            var body: [String: Any] = ["title": item.title, "itemId": item.id]
            if let episode {
                body["episodeSeason"] = episode.season
                body["episodeNumber"] = episode.number
            } else {
                body["episodeSeason"] = NSNull()
                body["episodeNumber"] = NSNull()
            }
            let data = try await request("PUT", route: "/party/\(room.code)", body: body)
            if let updated = decodeRoom(data, fallback: room) { install(updated) }
            else { self.room?.title = item.title; self.room?.itemId = item.id }
        }
    }

    @MainActor
    private func refreshRoom(silent: Bool) async {
        guard !isBusy, !isRefreshing, let room else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let data = try await request("GET", route: "/party/\(room.code)")
            if let refreshed = decodeRoom(data, fallback: room) { self.room = refreshed }
            if !silent { errorMessage = nil }
        } catch { if !silent { errorMessage = error.localizedDescription } }
    }

    @MainActor
    private func sendChatMessage(proxy: ScrollViewProxy) async {
        guard let room else { return }
        let text = chatText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        chatText = ""
        do {
            let data = try await request("POST", route: "/party/\(room.code)/chat", body: ["text": text])
            if let message = decodeChatMessage(data) { append(message) }
            else { await loadChat(reset: false) }
            if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
        } catch { errorMessage = error.localizedDescription; chatText = text }
    }

    @MainActor
    private func loadChat(reset: Bool) async {
        guard let room else { return }
        if reset { chatCursor = 0; messages = [] }
        do {
            let data = try await request("GET", route: "/party/\(room.code)/chat?after=\(chatCursor)")
            for message in decodeChatMessages(data) { append(message) }
        } catch { /* ستُعاد محاولة جلب الرسائل عند استعادة قناة SSE. */ }
    }

    @MainActor
    private func append(_ message: PartyChatMessage) {
        guard !message.text.isEmpty, !messages.contains(where: { $0.id == message.id }) else { return }
        messages.append(message)
        if message.sequence > chatCursor { chatCursor = message.sequence }
    }

    private func listenToEvents(code: String) async {
        while !Task.isCancelled {
            do {
                guard let url = makeURL(route: "/party/\(code)/events") else { return }
                var eventRequest = URLRequest(url: url)
                eventRequest.setValue("Bearer \(try token())", forHTTPHeaderField: "Authorization")
                eventRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                let (bytes, response) = try await URLSession.shared.bytes(for: eventRequest)
                if (response as? HTTPURLResponse)?.statusCode == 404 {
                    do {
                        _ = try await request("GET", route: "/party/\(code)")
                        await markRealtimeUnavailable()
                    } catch let error as PartyRequestError where error.statusCode == 404 {
                        await clearClosedRoom(code: code)
                    } catch {
                        await markRoomCheckUnavailable()
                    }
                    return
                }
                guard (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true else {
                    throw PartyRequestError(message: "تعذر فتح قناة تحديث الغرفة.")
                }
                await loadChat(reset: false)
                var eventName = "message"
                var dataLines: [String] = []
                for try await line in bytes.lines {
                    if Task.isCancelled { return }
                    if line.isEmpty {
                        if !dataLines.isEmpty { await receiveEvent(eventName, data: dataLines.joined(separator: "\n"), code: code) }
                        eventName = "message"; dataLines = []
                    } else if line.hasPrefix("event:") {
                        eventName = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                    } else if line.hasPrefix("data:") {
                        dataLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                    }
                }
            } catch {
                if Task.isCancelled { return }
            }
            if !Task.isCancelled { try? await Task.sleep(nanoseconds: 1_500_000_000) }
        }
    }

    @MainActor
    private func markRealtimeUnavailable() {
        errorMessage = "خادم الغرف يحتاج تحديثًا لتفعيل الدردشة والمزامنة اللحظية."
    }

    @MainActor
    private func markRoomCheckUnavailable() {
        errorMessage = "تعذر التحقق من حالة الغرفة بعد انقطاع قناة التحديث؛ أعد تحميل الشاشة أو حاول مجددًا."
    }

    @MainActor
    private func clearClosedRoom(code: String) {
        guard room?.code == code else { return }
        stopLocalPlayer()
        room = nil; messages = []; chatCursor = 0
        errorMessage = "انتهت هذه الغرفة أو أغلقها المضيف."
    }

    @MainActor
    private func receiveEvent(_ event: String, data: String, code: String) async {
        guard let data = data.data(using: .utf8) else { return }
        if event == "room" || event == "message" {
            if let updated = decodeRoom(data, fallback: room) {
                room = updated
            }
        } else if event == "chat" {
            if let message = decodeChatMessage(data) { append(message) }
        }
    }

    @MainActor
    private func sendPlaybackState(position: Double, playing: Bool) async {
        guard let room else { return }
        do {
            let data = try await request("PUT", route: "/party/\(room.code)", body: [
                "positionSeconds": max(0, position), "playing": playing
            ])
            if let updated = decodeRoom(data, fallback: room) { self.room = updated }
        } catch { playbackMessage = error.localizedDescription }
    }

    @MainActor
    private func resolveAndPlay(room: PartyRoom) async {
        guard !room.itemId.isEmpty else { return }
        let selectedID = playbackKey(for: room)
        resolvingItemId = room.itemId
        playbackMessage = nil
        player?.pause()
        player = nil
        playbackSelectionID = nil
        let item = catalog.allItems.first(where: { $0.id == room.itemId })
            ?? MediaItem(id: room.itemId, title: room.title, kind: room.itemId.contains(":tv:") ? "مسلسل" : "فيلم",
                         year: 0, duration: "", rating: 0, quality: "", genres: [], synopsis: "",
                         posterHexA: "#3A2A1A", posterHexB: "#16181F")
        var episode: Episode?
        if let season = room.episodeSeason, let number = room.episodeNumber {
            episode = Episode(id: "s\(season)e\(number)", season: season, number: number,
                              title: "الحلقة \(number)", durationMinutes: 0, airDate: "")
        }
        let sources = await addonClient.streams(for: item, episode: episode)
        guard !Task.isCancelled, let currentRoom = self.room,
              playbackKey(for: currentRoom) == selectedID else { return }
        resolvingItemId = nil
        guard let source = sources.first(where: { $0.url?.scheme?.lowercased() == "https" }), let url = source.url else {
            stopLocalPlayer()
            let details = addonClient.lastFetchReport.prefix(4).joined(separator: "\n")
            playbackMessage = details.isEmpty
                ? "لم يُعثر على مصدر HTTPS متاح لهذا العمل على جهازك."
                : "لم يُعثر على مصدر HTTPS متاح لهذا العمل.\n\(details)"
            return
        }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": source.proxyHeaders])
        let newPlayer = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player?.pause()
        player = newPlayer
        playbackSelectionID = selectedID
        applyRemotePlaybackState()
    }

    @MainActor
    private func applyRemotePlaybackState() {
        guard let player, let room, playbackSelectionID == playbackKey(for: room) else { return }
        let targetPosition = expectedPosition(for: room)
        let local = player.currentTime().seconds
        if !local.isFinite || abs(local - targetPosition) > 1.25 {
            player.seek(to: CMTime(seconds: max(0, targetPosition), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        if room.playing { player.play() } else { player.pause() }
    }

    private func expectedPosition(for room: PartyRoom) -> Double {
        guard room.playing, playbackAnchorUptime > 0 else { return max(0, room.positionSeconds) }
        let elapsed = max(0, ProcessInfo.processInfo.systemUptime - playbackAnchorUptime)
        return max(0, playbackAnchorPosition + elapsed)
    }

    @MainActor
    private func anchorPlayback(for room: PartyRoom) {
        playbackAnchorPosition = max(0, room.positionSeconds)
        playbackAnchorUptime = ProcessInfo.processInfo.systemUptime
    }

    @MainActor
    private func stopLocalPlayer() {
        player?.pause()
        player = nil
        playbackSelectionID = nil
        resolvingItemId = nil
        playbackMessage = nil
    }

    @MainActor
    private func leaveOrClose() async {
        guard let room else { return }
        await withBusy {
            _ = try await request("DELETE", route: "/party/\(room.code)")
            stopLocalPlayer()
            self.room = nil; messages = []; chatCursor = 0; errorMessage = nil
        }
    }

    @MainActor
    private func withBusy(_ operation: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true; errorMessage = nil
        defer { isBusy = false }
        do { try await operation() } catch { errorMessage = error.localizedDescription }
    }

    @MainActor
    private func install(_ room: PartyRoom) {
        self.room = room
        anchorPlayback(for: room)
    }

    private func decodeRoom(_ data: Data, fallback: PartyRoom? = nil) -> PartyRoom? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var source = object["room"] as? [String: Any] ?? object
        if let fallback {
            var oldValues: [String: Any] = [
                "code": fallback.code, "hostId": fallback.hostId, "itemId": fallback.itemId,
                "title": fallback.title, "positionSeconds": fallback.positionSeconds,
                "playing": fallback.playing, "updatedAt": fallback.updatedAt,
                "stateUpdatedAt": fallback.stateUpdatedAt, "members": fallback.members,
                "isHost": fallback.isHost
            ]
            if let season = fallback.episodeSeason { oldValues["episodeSeason"] = season }
            if let number = fallback.episodeNumber { oldValues["episodeNumber"] = number }
            for (key, value) in oldValues {
                let isEpisodeField = key == "episodeSeason" || key == "episodeNumber"
                if source[key] == nil || (!isEpisodeField && source[key] is NSNull) {
                    source[key] = value
                }
            }
        }
        guard let normalized = try? JSONSerialization.data(withJSONObject: source) else { return nil }
        guard var decoded = try? JSONDecoder().decode(PartyRoom.self, from: normalized) else { return nil }
        if let userID = auth.user?.id, decoded.hostId == userID { decoded.isHost = true }
        return decoded
    }

    private func decodeChatMessages(_ data: Data) -> [PartyChatMessage] {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let rows: [[String: Any]]
        if let envelope = object as? [String: Any], let wrapped = envelope["messages"] as? [[String: Any]] { rows = wrapped }
        else if let array = object as? [[String: Any]] { rows = array }
        else if let envelope = object as? [String: Any], let wrapped = envelope["message"] as? [String: Any] { rows = [wrapped] }
        else { return [] }
        return rows.compactMap { row in
            guard let data = try? JSONSerialization.data(withJSONObject: row) else { return nil }
            return try? JSONDecoder().decode(PartyChatMessage.self, from: data)
        }
    }

    private func decodeChatMessage(_ data: Data) -> PartyChatMessage? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let source = (object as? [String: Any])?["message"] as? [String: Any] ?? object as? [String: Any]
        guard let source, let normalized = try? JSONSerialization.data(withJSONObject: source) else { return nil }
        return try? JSONDecoder().decode(PartyChatMessage.self, from: normalized)
    }

    private func token() throws -> String {
        guard let token = Keychain.read("kovza.token"), !token.isEmpty else {
            throw PartyRequestError(message: "تعذر العثور على جلسة الدخول. سجّل الدخول مجددًا.")
        }
        return token
    }

    private func makeURL(route: String) -> URL? {
        let base = auth.backendURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: "\(base)\(route)")
    }

    private func request(_ method: String, route: String, body: [String: Any]? = nil) async throws -> Data {
        var request = URLRequest(url: try makeURL(route: route).unwrapOrThrow("عنوان الخادم غير صالح."))
        request.httpMethod = method
        request.setValue("Bearer \(try token())", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw PartyRequestError(message: "تعذر الاتصال بالخادم. تحقق من الشبكة ثم أعد المحاولة.") }
        guard let http = response as? HTTPURLResponse else { throw PartyRequestError(message: "استجابة الخادم غير صالحة.") }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw PartyRequestError(message: message ?? "تعذر إتمام الطلب (\(http.statusCode)).", statusCode: http.statusCode)
        }
        return data
    }
}

private extension Optional where Wrapped == URL {
    func unwrapOrThrow(_ message: String) throws -> URL {
        guard let self else { throw PartyRequestError(message: message) }
        return self
    }
}

private extension ISO8601DateFormatter {
    static var withFractionalSeconds: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}

private struct KovzaRoomTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.multilineTextAlignment(.trailing).kovzaFont(16).padding(14)
            .background(Color.kovzaObsidian, in: RoundedRectangle(cornerRadius: 12))
    }
}

private extension View {
    func roomCardStyle() -> some View {
        padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
struct PartyMediaSearchView: View {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var catalog: CatalogStore
    @Environment(\.dismiss) private var dismiss

    let onSelect: (MediaItem, Episode?) -> Void
    @State private var query = ""
    @State private var results: [MediaItem] = []
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var selectedSeries: MediaItem?
    @State private var seasons: [Int] = [1]
    @State private var selectedSeason = 1
    @State private var episodes: [Episode] = []
    @State private var isLoadingEpisodes = false
    @State private var episodeMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if let selectedSeries {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("اختر الحلقة · \(selectedSeries.title)").kovzaFont(20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Picker("الموسم", selection: $selectedSeason) {
                            ForEach(seasons, id: \.self) { season in
                                Text("الموسم \(season)").tag(season)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Color.kovzaAmber)

                        if isLoadingEpisodes {
                            ProgressView("جارٍ تحميل الحلقات…").kovzaFont(14).tint(Color.kovzaAmber)
                                .frame(maxWidth: .infinity).padding(.top, 18)
                        } else if episodes.isEmpty {
                            ContentUnavailableView("ما حصلت حلقات لهذا الموسم", systemImage: "tv",
                                                   description: Text(episodeMessage ?? "جرّب موسمًا آخر أو حدّث بيانات المسلسل.").kovzaFont(13))
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 9) {
                                    ForEach(episodes) { episode in
                                        Button {
                                            dismiss()
                                            onSelect(selectedSeries, episode)
                                        } label: {
                                            HStack(spacing: 12) {
                                                Text(String(format: "%02d", episode.number))
                                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                                    .foregroundStyle(Color.kovzaAmber)
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(episode.title).kovzaFont(15).multilineTextAlignment(.leading)
                                                    Text([episode.airDate.isEmpty ? nil : episode.airDate,
                                                          episode.durationMinutes > 0 ? "\(episode.durationMinutes) دقيقة" : nil]
                                                        .compactMap { $0 }.joined(separator: " · "))
                                                        .kovzaFont(11).foregroundStyle(Color.kovzaSlate)
                                                }
                                                Spacer()
                                                Image(systemName: "play.circle.fill").foregroundStyle(Color.kovzaAmber)
                                            }
                                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                            .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 13))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 18).padding(.bottom, 24)
                            }
                        }
                    }
                    .padding(.horizontal, 18).padding(.top, 8)
                } else {
                    HStack(spacing: 10) {
                        Button { Task { await search() } } label: {
                            Image(systemName: "magnifyingglass").foregroundStyle(Color.kovzaObsidian)
                                .frame(width: 46, height: 46).background(Color.kovzaAmber, in: Circle())
                        }.buttonStyle(.plain).disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
                        TextField("ابحث عن فيلم أو مسلسل", text: $query)
                            .textFieldStyle(PartySearchFieldStyle()).submitLabel(.search)
                            .onSubmit { Task { await search() } }
                    }
                    .padding(.horizontal, 18).padding(.top, 8)

                    if isSearching {
                        ProgressView("جارٍ البحث…").kovzaFont(14).tint(Color.kovzaAmber).padding(.top, 18)
                    } else if results.isEmpty {
                        ContentUnavailableView(hasSearched ? "لا توجد نتائج" : "اختر عملًا للغرفة",
                                               systemImage: hasSearched ? "magnifyingglass" : "film",
                                               description: Text(hasSearched ? "جرّب عبارة بحث أخرى." : "ابحث في كتالوج TMDB ثم اختر نتيجة.").kovzaFont(13))
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(results) { item in
                                    Button {
                                        if item.kind == "مسلسل" {
                                            Task { await openSeries(item) }
                                        } else {
                                            dismiss()
                                            onSelect(item, nil)
                                        }
                                    } label: {
                                        HStack(spacing: 12) {
                                            PosterCard(item: item, width: 54)
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(item.title).kovzaFont(16).multilineTextAlignment(.leading)
                                                Text([item.kind, item.year > 0 ? String(item.year) : nil].compactMap { $0 }.joined(separator: " · "))
                                                    .kovzaFont(12).foregroundStyle(Color.kovzaSlate)
                                                if !item.synopsis.isEmpty {
                                                    Text(item.synopsis).kovzaFont(11).foregroundStyle(Color.kovzaSlate)
                                                        .lineLimit(2).multilineTextAlignment(.leading)
                                                }
                                            }
                                            Spacer(minLength: 0)
                                            Image(systemName: item.kind == "مسلسل" ? "chevron.left.circle.fill" : "plus.circle.fill")
                                                .foregroundStyle(Color.kovzaAmber)
                                        }
                                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 14))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 18).padding(.bottom, 24)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .background(Color.kovzaObsidian.ignoresSafeArea())
            .navigationTitle(selectedSeries.map { "حلقات · \($0.title)" } ?? "اختيار عمل للغرفة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if selectedSeries != nil {
                        Button("رجوع") { selectedSeries = nil; episodes = []; episodeMessage = nil }
                            .kovzaFont(14)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("إغلاق") { dismiss() }.kovzaFont(14) }
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, .rightToLeft)
        .onChange(of: selectedSeason) { _, season in
            guard let selectedSeries else { return }
            Task { await loadEpisodes(for: selectedSeries, season: season) }
        }
    }

    @MainActor
    private func search() async {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isSearching else { return }
        isSearching = true
        hasSearched = true
        results = await catalog.search(clean, backendURL: auth.backendURL)
        isSearching = false
    }

    @MainActor
    private func openSeries(_ item: MediaItem) async {
        selectedSeries = item
        episodes = []
        episodeMessage = nil
        isLoadingEpisodes = true
        var availableSeasons = [1]
        if let identity = tmdbIdentity(for: item),
           let details = await fetchTMDB(path: "/tmdb/details", query: [
               URLQueryItem(name: "type", value: identity.type),
               URLQueryItem(name: "id", value: identity.id)
           ]),
           let seasonList = details["seasonList"] as? [[String: Any]] {
            let numbers = seasonList.compactMap { ($0["number"] as? NSNumber)?.intValue }.filter { $0 > 0 }
            if !numbers.isEmpty { availableSeasons = Array(Set(numbers)).sorted() }
        }
        seasons = availableSeasons
        let first = availableSeasons.first ?? 1
        let shouldLoadImmediately = selectedSeason == first
        selectedSeason = first
        if shouldLoadImmediately { await loadEpisodes(for: item, season: first) }
    }

    @MainActor
    private func loadEpisodes(for item: MediaItem, season: Int) async {
        guard let identity = tmdbIdentity(for: item), identity.type == "tv" else {
            episodes = []; episodeMessage = "تعذر تحديد المسلسل."; isLoadingEpisodes = false
            return
        }
        isLoadingEpisodes = true
        episodeMessage = nil
        let json = await fetchTMDB(path: "/tmdb/season", query: [
            URLQueryItem(name: "id", value: identity.id),
            URLQueryItem(name: "season", value: String(season))
        ])
        guard selectedSeries?.id == item.id, selectedSeason == season else { return }
        let list = json?["episodes"] as? [[String: Any]] ?? []
        episodes = list.compactMap { entry in
            guard let number = (entry["number"] as? NSNumber)?.intValue else { return nil }
            return Episode(id: "s\(season)e\(number)", season: season, number: number,
                           title: (entry["title"] as? String) ?? "الحلقة \(number)",
                           durationMinutes: (entry["runtime"] as? NSNumber)?.intValue ?? 0,
                           airDate: (entry["airDate"] as? String) ?? "")
        }
        if episodes.isEmpty { episodeMessage = "تعذر جلب حلقات هذا الموسم من TMDB." }
        isLoadingEpisodes = false
    }

    private func tmdbIdentity(for item: MediaItem) -> (type: String, id: String)? {
        let parts = item.id.split(separator: ":")
        guard parts.count == 3, parts[0] == "tmdb" else { return nil }
        return (parts[1] == "tv" ? "tv" : "movie", String(parts[2]))
    }

    @MainActor
    private func fetchTMDB(path: String, query: [URLQueryItem]) async -> [String: Any]? {
        let base = auth.backendURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: base + path) else { return nil }
        components.queryItems = query
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        if let token = Keychain.read("kovza.token") { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json
    }
}

struct PartyPlayerView: View {
    let player: AVPlayer
    let isPlaying: Bool
    let position: Double
    let canControl: Bool
    let onTogglePlayback: () -> Void
    let onSeek: (Double) -> Void

    @State private var sliderPosition: Double = 0
    @State private var isEditingSeek = false

    private var duration: Double {
        let value = player.currentItem?.duration.seconds ?? 0
        return value.isFinite && value > 0 ? value : max(position, 1)
    }

    private var currentPosition: Double {
        let value = player.currentTime().seconds
        return value.isFinite && value >= 0 ? value : position
    }

    var body: some View {
        VStack(spacing: 9) {
            PartyPlayerLayer(player: player)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .background(Color.black, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityLabel("مشغل الغرفة")

            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                VStack(spacing: 7) {
                    Slider(value: Binding(
                        get: { isEditingSeek ? sliderPosition : currentPosition },
                        set: { sliderPosition = $0 }
                    ), in: 0...max(duration, 1), onEditingChanged: { editing in
                        guard canControl else { return }
                        isEditingSeek = editing
                        if !editing { onSeek(sliderPosition) }
                    })
                    .tint(Color.kovzaAmber)
                    .environment(\.layoutDirection, .leftToRight)
                    .disabled(!canControl)
                    HStack {
                        Text(clock(isEditingSeek ? sliderPosition : currentPosition))
                        Spacer()
                        Text(clock(duration))
                    }
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.kovzaSlate)
                    .environment(\.layoutDirection, .leftToRight)
                }
            }

            if canControl {
                Button(action: onTogglePlayback) {
                    Label(isPlaying ? "إيقاف مؤقت" : "تشغيل",
                          systemImage: isPlaying ? "pause.fill" : "play.fill")
                        .kovzaFont(15).foregroundStyle(Color.kovzaObsidian)
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(Color.kovzaAmber, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Label("المضيف يتحكم بالتشغيل والتقديم", systemImage: "lock.fill")
                    .kovzaFont(13).foregroundStyle(Color.kovzaSlate)
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
            }
        }
        .onChange(of: position) { _, newValue in
            if !isEditingSeek { sliderPosition = newValue }
        }
    }

    private func clock(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let whole = Int(seconds)
        if whole >= 3600 { return String(format: "%d:%02d:%02d", whole / 3600, (whole / 60) % 60, whole % 60) }
        return String(format: "%02d:%02d", whole / 60, whole % 60)
    }
}

private struct PartyPlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PartyPlayerLayerView {
        let view = PartyPlayerLayerView()
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: PartyPlayerLayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}

private final class PartyPlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct PartySearchFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.multilineTextAlignment(.trailing).kovzaFont(15).padding(13)
            .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 14))
    }
}
