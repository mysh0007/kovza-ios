import SwiftUI

private struct PartyRoom: Decodable, Identifiable {
    let code: String
    let hostId: String
    var itemId: String
    var title: String
    var positionSeconds: Double
    var playing: Bool
    let updatedAt: String
    var members: [String]
    let isHost: Bool

    var id: String { code }
}

private struct PartyRoomResponse: Decodable {
    let room: PartyRoom
}

struct PartyRoomsView: View {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var catalog: CatalogStore

    @State private var room: PartyRoom?
    @State private var roomTitle = ""
    @State private var selectedItemId = ""
    @State private var joinCode = ""
    @State private var editTitle = ""
    @State private var editItemId = ""
    @State private var errorMessage: String?
    @State private var isBusy = false
    @State private var isRefreshing = false
    @State private var showCloseConfirmation = false

    private var libraryItemIds: [String] { library.watchlist.sorted() }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    KovzaHeader()
                    Text("الغرف").kovzaFont(32)
                    Text("اجتمعوا حول عنوان واحد وشاركوا رمز الغرفة.")
                        .kovzaFont(16).foregroundStyle(Color.kovzaSlate)

                    if let room {
                        roomCard(room)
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
            .task(id: room?.code) {
                guard room != nil else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 6_000_000_000) }
                    catch { return }
                    guard !Task.isCancelled, room != nil else { return }
                    await refreshRoom(silent: true)
                }
            }
            .confirmationDialog("إغلاق الغرفة؟", isPresented: $showCloseConfirmation, titleVisibility: .visible) {
                Button("إغلاق الغرفة للجميع", role: .destructive) { Task { await leaveOrClose() } }
                Button("إلغاء", role: .cancel) { }
            } message: {
                Text("سيُخرج الإغلاق جميع الأعضاء وينهي الغرفة.")
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var createCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("إنشاء غرفة").kovzaFont(21)
            TextField("عنوان الفيلم أو المسلسل", text: $roomTitle)
                .textFieldStyle(KovzaRoomTextFieldStyle())
                .submitLabel(.done)

            if !libraryItemIds.isEmpty {
                Menu {
                    ForEach(libraryItemIds, id: \.self) { itemId in
                        Button(libraryTitle(for: itemId)) {
                            selectedItemId = itemId
                            if roomTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                roomTitle = libraryTitle(for: itemId)
                            }
                        }
                    }
                    Button("إزالة اختيار المكتبة") { selectedItemId = "" }
                } label: {
                    Label(selectedLibraryTitle ?? "اختيار عنصر من مكتبتي", systemImage: "bookmark")
                        .kovzaFont(15).foregroundStyle(Color.kovzaGold)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }

            Button { Task { await createRoom() } } label: {
                actionLabel("إنشاء الغرفة", symbol: "plus")
            }
            .buttonStyle(.plain).disabled(isBusy)
        }
        .roomCardStyle()
    }

    private var joinCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("الانضمام إلى غرفة").kovzaFont(21)
            TextField("رمز الغرفة من ٦ أحرف", text: $joinCode)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .multilineTextAlignment(.leading)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .padding(14)
                .background(Color.kovzaObsidian, in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: joinCode) { _, value in
                    joinCode = String(value.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(6))
                }
            Button { Task { await joinRoom() } } label: {
                actionLabel("انضمام", symbol: "person.2.badge.plus")
            }
            .buttonStyle(.plain).disabled(isBusy || joinCode.count != 6)
        }
        .roomCardStyle()
    }

    private func roomCard(_ room: PartyRoom) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(room.isHost ? "غرفتك · المضيف" : "أنت في الغرفة")
                    .kovzaFont(14).foregroundStyle(Color.kovzaGold)
                Spacer()
                Text(room.code)
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                    .tracking(2).foregroundStyle(Color.kovzaAmber)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(room.title).kovzaFont(24)
                if !room.itemId.isEmpty {
                    Text(room.itemId).font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color.kovzaSlate)
                }
            }

            HStack(spacing: 12) {
                ShareLink(item: "انضم إلى غرفة كوفزا: \(room.code)") {
                    Label("مشاركة الرمز", systemImage: "square.and.arrow.up")
                        .kovzaFont(15).foregroundStyle(Color.kovzaObsidian)
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .background(Color.kovzaAmber, in: Capsule())
                }
                Button { Task { await refreshRoom(silent: false) } } label: {
                    Label("تحديث", systemImage: "arrow.clockwise")
                        .kovzaFont(14).foregroundStyle(Color.kovzaSilver)
                }
                .buttonStyle(.plain).disabled(isBusy)
            }

            Divider().overlay(Color.kovzaSlate.opacity(0.35))
            VStack(alignment: .leading, spacing: 10) {
                Text("الأعضاء · \(room.members.count)").kovzaFont(18)
                ForEach(Array(room.members.enumerated()), id: \.offset) { index, member in
                    HStack(spacing: 8) {
                        Image(systemName: index == 0 ? "crown.fill" : "person.fill")
                            .foregroundStyle(index == 0 ? Color.kovzaAmber : Color.kovzaSlate)
                        Text(member).kovzaFont(15)
                        if index == 0 { Text("المضيف").kovzaFont(12).foregroundStyle(Color.kovzaSlate) }
                        Spacer()
                    }
                }
            }

            HStack(spacing: 8) {
                Circle().fill(room.playing ? Color.kovzaAmber : Color.kovzaSlate).frame(width: 8, height: 8)
                Text(room.playing ? "الحالة المسجلة: تشغيل" : "الحالة المسجلة: متوقفة")
                    .kovzaFont(14).foregroundStyle(Color.kovzaSilver)
                Spacer()
                Text("تحديث دوري").kovzaFont(12).foregroundStyle(Color.kovzaSlate)
            }
            Text("تعرض الغرفة حالة وبيانات مشتركة فقط؛ المزامنة الفعلية لتشغيل AVPlayer غير متاحة حاليًا.")
                .kovzaFont(12).foregroundStyle(Color.kovzaSlate)

            if room.isHost {
                hostEditFields(room)
            }

            Button {
                if room.isHost { showCloseConfirmation = true }
                else { Task { await leaveOrClose() } }
            } label: {
                actionLabel(room.isHost ? "إغلاق الغرفة" : "مغادرة الغرفة",
                            symbol: room.isHost ? "xmark.circle" : "rectangle.portrait.and.arrow.right",
                            destructive: true)
            }
            .buttonStyle(.plain).disabled(isBusy)
        }
        .roomCardStyle()
    }

    private func hostEditFields(_ room: PartyRoom) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("تعديل بيانات الغرفة").kovzaFont(18)
            TextField("عنوان الغرفة", text: $editTitle)
                .textFieldStyle(KovzaRoomTextFieldStyle())
            TextField("معرّف عنصر المكتبة (اختياري)", text: $editItemId)
                .textFieldStyle(KovzaRoomTextFieldStyle())
                .font(.system(size: 13, design: .monospaced))
            Button { Task { await updateRoom() } } label: {
                actionLabel("حفظ التعديلات", symbol: "checkmark")
            }
            .buttonStyle(.plain).disabled(isBusy)
        }
        .onAppear {
            if editTitle.isEmpty { editTitle = room.title }
            if editItemId.isEmpty { editItemId = room.itemId }
        }
    }

    private var selectedLibraryTitle: String? {
        selectedItemId.isEmpty ? nil : libraryTitle(for: selectedItemId)
    }

    private func libraryTitle(for itemId: String) -> String {
        library.savedItems[itemId]?.title ?? catalog.allItems.first(where: { $0.id == itemId })?.title ?? itemId
    }

    private func actionLabel(_ title: String, symbol: String, destructive: Bool = false) -> some View {
        Label(title, systemImage: symbol)
            .kovzaFont(16).foregroundStyle(destructive ? Color.kovzaGold : Color.kovzaObsidian)
            .frame(maxWidth: .infinity).padding(14)
            .background(destructive ? Color.kovzaPlaster : Color.kovzaAmber,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @MainActor
    private func createRoom() async {
        let typedTitle = roomTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = typedTitle.isEmpty && !selectedItemId.isEmpty ? libraryTitle(for: selectedItemId) : typedTitle
        guard !finalTitle.isEmpty else { errorMessage = "اختر عنوانًا أو عنصرًا من مكتبتك."; return }
        await withBusy {
            let data = try await request("POST", route: "/party", body: [
                "title": finalTitle,
                "itemId": selectedItemId,
            ])
            let created = try JSONDecoder().decode(PartyRoomResponse.self, from: data).room
            install(created)
        }
    }

    @MainActor
    private func joinRoom() async {
        guard joinCode.count == 6 else { return }
        let code = joinCode
        await withBusy {
            let data = try await request("PUT", route: "/party/\(code)", body: ["join": true])
            install(try JSONDecoder().decode(PartyRoomResponse.self, from: data).room)
        }
    }

    @MainActor
    private func refreshRoom(silent: Bool) async {
        guard !isBusy, !isRefreshing, let room else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let data = try await request("GET", route: "/party/\(room.code)")
            self.room = try JSONDecoder().decode(PartyRoomResponse.self, from: data).room
            if !silent { errorMessage = nil }
        } catch {
            if !silent { errorMessage = error.localizedDescription }
        }
    }

    @MainActor
    private func updateRoom() async {
        guard let room else { return }
        let title = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { errorMessage = "عنوان الغرفة مطلوب."; return }
        await withBusy {
            let data = try await request("PUT", route: "/party/\(room.code)", body: [
                "title": title,
                "itemId": editItemId.trimmingCharacters(in: .whitespacesAndNewlines),
            ])
            install(try JSONDecoder().decode(PartyRoomResponse.self, from: data).room)
        }
    }

    @MainActor
    private func leaveOrClose() async {
        guard let room else { return }
        await withBusy {
            _ = try await request("DELETE", route: "/party/\(room.code)")
            self.room = nil
            editTitle = ""
            editItemId = ""
            errorMessage = nil
        }
    }

    @MainActor
    private func withBusy(_ operation: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do { try await operation() }
        catch { errorMessage = error.localizedDescription }
    }

    @MainActor
    private func install(_ room: PartyRoom) {
        self.room = room
        editTitle = room.title
        editItemId = room.itemId
    }

    private func request(_ method: String, route: String, body: [String: Any]? = nil) async throws -> Data {
        guard let token = Keychain.read("kovza.token"), !token.isEmpty else {
            throw PartyRequestError(message: "تعذر العثور على جلسة الدخول. سجّل الدخول مجددًا.")
        }
        let base = auth.backendURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)\(route)") else {
            throw PartyRequestError(message: "عنوان الخادم غير صالح.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw PartyRequestError(message: "تعذر الاتصال بالخادم. تحقق من الشبكة ثم أعد المحاولة.") }
        guard let http = response as? HTTPURLResponse else {
            throw PartyRequestError(message: "استجابة الخادم غير صالحة.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw PartyRequestError(message: message ?? "تعذر إتمام الطلب (\(http.statusCode)).")
        }
        return data
    }
}

private struct PartyRequestError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private struct KovzaRoomTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .multilineTextAlignment(.trailing)
            .kovzaFont(16)
            .padding(14)
            .background(Color.kovzaObsidian, in: RoundedRectangle(cornerRadius: 12))
    }
}

private extension View {
    func roomCardStyle() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
