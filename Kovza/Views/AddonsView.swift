import SwiftUI

struct AddonsView: View {
    @EnvironmentObject private var addons: AddonsStore
    @EnvironmentObject private var addonClient: AddonClient
    @EnvironmentObject private var auth: AuthStore
    @State private var manifestURL = ""
    @State private var checkResults: [String: String] = [:]
    @State private var checking: Set<String> = []

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    KovzaHeader()
                    Text("الإضافات").kovzaFont(32)
                    Text("ثبّت إضافتك برابطها، وتظهر مصادرها داخل صفحة كل عمل.")
                        .kovzaFont(15).foregroundStyle(Color.kovzaSlate)

                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "تثبيت إضافة برابطها")
                        HStack(spacing: 10) {
                            TextField("https://.../manifest.json", text: $manifestURL)
                                .font(.system(size: 14))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(14)
                                .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 14))
                            Button("تثبيت") {
                                Task {
                                    await addonClient.install(manifestURLString: manifestURL)
                                    await addonClient.syncWithServer(backendURL: auth.backendURL)
                                }
                            }
                            .kovzaFont(16)
                            .padding(.horizontal, 20).padding(.vertical, 14)
                            .background(Color.kovzaAmber, in: Capsule())
                            .foregroundStyle(Color.kovzaObsidian)
                        }
                        if let error = addonClient.errorMessage {
                            Text(error).kovzaFont(13).foregroundStyle(Color.kovzaGold)
                        }
                        if !addonClient.installed.isEmpty {
                            HStack {
                                SectionTitle(title: "إضافاتي")
                                Spacer()
                                Button {
                                    Task {
                                        await addonClient.updateAll()
                                        await addonClient.syncWithServer(backendURL: auth.backendURL)
                                    }
                                } label: {
                                    Label("تحديث الكل", systemImage: "arrow.triangle.2.circlepath")
                                        .kovzaFont(14).foregroundStyle(Color.kovzaAmber)
                                }
                                Button {
                                    Task { await addonClient.syncWithServer(backendURL: auth.backendURL) }
                                } label: {
                                    Image(systemName: "icloud.and.arrow.up")
                                        .foregroundStyle(Color.kovzaAmber)
                                        .padding(.leading, 4)
                                }
                                .accessibilityLabel("مزامنة الإضافات")
                            }
                            if !addonClient.serverSyncAvailable {
                                Text("تظل إضافاتك محفوظة محليًا إذا لم تتوفر مزامنة الحساب.")
                                    .kovzaFont(12).foregroundStyle(Color.kovzaSlate)
                            }
                        }
                        ForEach(addonClient.installed) { addon in
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 12) {
                                    Image(systemName: "puzzlepiece.extension")
                                        .font(.system(size: 20))
                                        .foregroundStyle(addon.enabled ? Color.kovzaAmber : Color.kovzaSlate)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(addon.name).kovzaFont(17)
                                        Text([addon.version.map { "إصدار \($0)" },
                                              addon.resources.isEmpty ? nil : addon.resources.joined(separator: " · "),
                                              addon.catalogs.isEmpty ? nil : "\(addon.catalogs.count) كتالوج"]
                                            .compactMap { $0 }.joined(separator: " · "))
                                            .kovzaFont(13).foregroundStyle(Color.kovzaSlate)
                                        if let description = addon.description, !description.isEmpty {
                                            Text(description).kovzaFont(13)
                                                .foregroundStyle(Color.kovzaSlate).lineLimit(2)
                                        }
                                    }
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { addon.enabled },
                                        set: { enabled in
                                            addonClient.setEnabled(addon, enabled)
                                            Task { await addonClient.syncWithServer(backendURL: auth.backendURL) }
                                        }
                                    ))
                                    .labelsHidden().tint(Color.kovzaAmber)
                                }
                                HStack(spacing: 10) {
                                    if let configure = addonClient.configureURL(for: addon) {
                                        Link(destination: configure) {
                                            Label("إعداد", systemImage: "slider.horizontal.3")
                                                .kovzaFont(14).lineLimit(1).fixedSize()
                                                .padding(.horizontal, 14).padding(.vertical, 9)
                                                .background(Color.kovzaObsidian, in: Capsule())
                                                .foregroundStyle(Color.kovzaSilver)
                                        }
                                    }
                                    Button {
                                        checking.insert(addon.id)
                                        Task {
                                            checkResults[addon.id] = await addonClient.check(addon)
                                            checking.remove(addon.id)
                                        }
                                    } label: {
                                        Label(checking.contains(addon.id) ? "يفحص…" : "فحص",
                                              systemImage: "checkmark.shield")
                                            .kovzaFont(14).lineLimit(1).fixedSize()
                                            .padding(.horizontal, 14).padding(.vertical, 9)
                                            .background(Color.kovzaObsidian, in: Capsule())
                                            .foregroundStyle(Color.kovzaSilver)
                                    }
                                    Button {
                                        Task {
                                            await addonClient.update(addon)
                                            await addonClient.syncWithServer(backendURL: auth.backendURL)
                                        }
                                    } label: {
                                        Label("تحديث", systemImage: "arrow.triangle.2.circlepath")
                                            .kovzaFont(14).lineLimit(1).fixedSize()
                                            .padding(.horizontal, 14).padding(.vertical, 9)
                                            .background(Color.kovzaObsidian, in: Capsule())
                                            .foregroundStyle(Color.kovzaSilver)
                                    }
                                    Button {
                                        addonClient.move(addon, up: true)
                                        Task { await addonClient.syncWithServer(backendURL: auth.backendURL) }
                                    } label: {
                                        Image(systemName: "chevron.up")
                                            .padding(9)
                                            .background(Color.kovzaObsidian, in: Circle())
                                            .foregroundStyle(Color.kovzaSilver)
                                    }
                                    Button {
                                        addonClient.move(addon, up: false)
                                        Task { await addonClient.syncWithServer(backendURL: auth.backendURL) }
                                    } label: {
                                        Image(systemName: "chevron.down")
                                            .padding(9)
                                            .background(Color.kovzaObsidian, in: Circle())
                                            .foregroundStyle(Color.kovzaSilver)
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        addonClient.remove(addon)
                                        Task { await addonClient.syncWithServer(backendURL: auth.backendURL) }
                                    } label: {
                                        Image(systemName: "trash").foregroundStyle(Color.kovzaGold)
                                    }
                                }
                                if let result = checkResults[addon.id] {
                                    Text(result).kovzaFont(13)
                                        .foregroundStyle(result.hasPrefix("سليمة") ? Color.kovzaGold : Color.kovzaAmber)
                                }
                            }
                            .padding(16)
                            .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 16))
                            .opacity(addon.enabled ? 1 : 0.55)
                        }
                    }

                    if addonClient.installed.isEmpty {
                        Text("لا إضافات مثبّتة بعد. الصق رابط manifest.json لإضافة تثق بها واضغط تثبيت.")
                            .kovzaFont(15).foregroundStyle(Color.kovzaSlate)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(18)
                            .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding(20)
            }
            .kovzaScreen()
            .toolbar(.hidden, for: .navigationBar)
            .task { await addonClient.syncWithServer(backendURL: auth.backendURL) }
        }
    }
}
