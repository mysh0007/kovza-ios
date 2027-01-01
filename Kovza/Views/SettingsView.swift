import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false
    @State private var confirmDeleteAccount = false
    @State private var backendURL = ""

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Text("الإعدادات").kovzaFont(32)
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").padding(11)
                                .background(Color.kovzaPlaster, in: Circle())
                                .foregroundStyle(Color.kovzaSilver)
                        }
                    }

                    if let user = auth.user {
                        HStack(spacing: 16) {
                            ZStack {
                                Circle().fill(Color(hex: auth.activeProfile?.colorHex ?? "#E5A95C"))
                                    .frame(width: 58, height: 58)
                                Image(systemName: "person.fill")
                                    .foregroundStyle(Color.kovzaObsidian)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(auth.activeProfile?.name ?? user.name).kovzaFont(19)
                                Text(user.email).kovzaFont(14)
                                    .foregroundStyle(Color.kovzaSlate)
                            }
                            Spacer()
                        }
                        .padding(18)
                        .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 18))

                        Button {
                            auth.activeProfile = nil
                            dismiss()
                        } label: {
                            rowLabel("تبديل البروفايل", symbol: "person.2")
                        }
                    }

                    if let error = auth.errorMessage {
                        Text(error).kovzaFont(14).foregroundStyle(Color.kovzaGold)
                    }
                    row(title: "المظهر", detail: "سينما خاصة. داكن دائمًا.", symbol: "moon")
                    row(title: "الخط", detail: "ثمانية في كل النصوص.", symbol: "textformat")
                    row(title: "التنزيلات", detail: "المساحة المستخدمة \(downloads.totalSizeText).",
                        symbol: "arrow.down.circle")

                    VStack(alignment: .leading, spacing: 12) {
                        Text("مزامنة الحساب").kovzaFont(18)
                        Text(library.syncStatusText)
                            .kovzaFont(14).foregroundStyle(Color.kovzaSlate)
                        Button {
                            Task { await library.pullFromServer() }
                        } label: {
                            HStack(spacing: 8) {
                                if library.isSyncing { ProgressView().tint(Color.kovzaObsidian) }
                                Text(library.isSyncing ? "جارٍ المزامنة…" : "مزامنة الآن").kovzaFont(15)
                                Spacer()
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                            .padding(.horizontal, 18).padding(.vertical, 13)
                            .background(Color.kovzaAmber, in: Capsule())
                            .foregroundStyle(Color.kovzaObsidian)
                        }
                        .disabled(library.isSyncing)
                    }
                    .padding(18)
                    .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 18))

                    VStack(alignment: .leading, spacing: 12) {
                        Text("خادم كوفزا").kovzaFont(18)
                        Text("عنوان الباك-إند لمزامنة حسابك وبروفايلاتك وتقدّمك بين أجهزتك.")
                            .kovzaFont(13).foregroundStyle(Color.kovzaSlate)
                        HStack(spacing: 10) {
                            TextField("https://api.example.com", text: $backendURL)
                                .font(.system(size: 14))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(14)
                                .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 14))
                            Button("حفظ") { auth.backendURL = backendURL }
                                .kovzaFont(15)
                                .padding(.horizontal, 18).padding(.vertical, 14)
                                .background(Color.kovzaAmber, in: Capsule())
                                .foregroundStyle(Color.kovzaObsidian)
                        }
                    }
                    .padding(18)
                    .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 18))

                    Button(role: .destructive) { confirmClear = true } label: {
                        rowLabel("مسح المكتبة وتقدّم المشاهدة", symbol: "trash")
                    }

                    Button(role: .destructive) { confirmDeleteAccount = true } label: {
                        rowLabel("حذف الحساب نهائيًا", symbol: "person.crop.circle.badge.xmark")
                    }

                    Button(role: .destructive) {
                        auth.logout()
                        dismiss()
                    } label: {
                        rowLabel("تسجيل الخروج", symbol: "rectangle.portrait.and.arrow.right")
                    }

                    VStack(spacing: 10) {
                        KovzaEmblem().frame(width: 44, height: 50)
                        Text("KOVZA · كُوفزا").kovzaFont(16)
                        Text("الإصدار 1.0.0").kovzaFont(13)
                            .foregroundStyle(Color.kovzaSlate)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)
                }
                .padding(20)
            }
            .kovzaScreen()
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { backendURL = auth.backendURL }
            .confirmationDialog("حذف الحساب نهائيًا؟ لا يمكن التراجع.",
                                isPresented: $confirmDeleteAccount, titleVisibility: .visible) {
                Button("حذف الحساب", role: .destructive) {
                    auth.deleteAccount()
                }
                Button("إلغاء", role: .cancel) {}
            }
            .confirmationDialog("مسح المكتبة وتقدّم المشاهدة؟",
                                isPresented: $confirmClear, titleVisibility: .visible) {
                Button("مسح", role: .destructive) { library.clearAll() }
                Button("إلغاء", role: .cancel) {}
            }
        }
    }

    private func row(title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol).foregroundStyle(Color.kovzaAmber).frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).kovzaFont(17)
                Text(detail).kovzaFont(14).foregroundStyle(Color.kovzaSlate)
            }
            Spacer()
        }
        .padding(18)
        .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 18))
    }

    private func rowLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol).foregroundStyle(Color.kovzaAmber).frame(width: 34)
            Text(title).kovzaFont(17)
            Spacer()
        }
        .padding(18)
        .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 18))
        .foregroundStyle(Color.kovzaSilver)
    }
}
