import SwiftUI

struct AuthView: View {
    @EnvironmentObject private var auth: AuthStore
    @State private var isRegister = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 26) {
                Spacer(minLength: 50)
                KovzaEmblem().frame(width: 96, height: 108)
                VStack(spacing: 6) {
                    Text("KOVZA").font(.system(size: 28, weight: .semibold, design: .rounded)).tracking(8)
                    Text("كُوفزا").kovzaFont(26).foregroundStyle(Color.kovzaAmber)
                    Text("صالة سينما خاصة. حسابك ومكتبتك وتقدّمك معك.")
                        .kovzaFont(15).foregroundStyle(Color.kovzaSlate)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 14) {
                    if isRegister {
                        field("الاسم", text: $name, symbol: "person")
                    }
                    field("البريد الإلكتروني", text: $email, symbol: "envelope")
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                    HStack(spacing: 10) {
                        Image(systemName: "lock").foregroundStyle(Color.kovzaSlate)
                        SecureField("كلمة السر", text: $password).kovzaFont(16)
                    }
                    .padding(16)
                    .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 14))

                    if let error = auth.errorMessage {
                        Text(error).kovzaFont(14).foregroundStyle(Color.kovzaGold)
                    }

                    Button {
                        if isRegister {
                            auth.register(name: name, email: email, password: password)
                        } else {
                            auth.login(email: email, password: password)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if auth.isLoading { ProgressView().tint(Color.kovzaObsidian) }
                            Text(auth.isLoading ? "جارٍ الاتصال بالخادم…" : (isRegister ? "إنشاء الحساب" : "تسجيل الدخول"))
                                .kovzaFont(18)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.kovzaAmber.opacity(auth.isLoading ? 0.7 : 1), in: Capsule())
                        .foregroundStyle(Color.kovzaObsidian)
                    }
                    .disabled(auth.isLoading)

                    Button(isRegister ? "عندك حساب؟ سجّل دخولك" : "جديد هنا؟ أنشئ حسابك") {
                        isRegister.toggle()
                        auth.errorMessage = nil
                    }
                    .kovzaFont(15)
                    .foregroundStyle(Color.kovzaSilver)
                    .disabled(auth.isLoading)
                }
                .padding(.horizontal, 6)
                Spacer(minLength: 40)
            }
            .padding(24)
        }
        .kovzaScreen()
    }

    private func field(_ title: String, text: Binding<String>, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Color.kovzaSlate)
            TextField(title, text: text).kovzaFont(16).autocorrectionDisabled()
        }
        .padding(16)
        .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct ProfilePickerView: View {
    @EnvironmentObject private var auth: AuthStore
    @State private var showAdd = false
    @State private var newName = ""
    @State private var isKids = false
    private let colors = ["#E5A95C", "#F2C98A", "#8C8B88", "#B08968", "#7A8B6F"]

    var body: some View {
        VStack(spacing: 30) {
            Spacer()
            KovzaEmblem().frame(width: 72, height: 82)
            Text("من يشاهد؟").kovzaFont(32)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                      spacing: 26) {
                ForEach(auth.profiles) { profile in
                    Button { auth.activeProfile = profile } label: {
                        VStack(spacing: 10) {
                            ZStack {
                                Circle().fill(Color(hex: profile.colorHex))
                                    .frame(width: 84, height: 84)
                                Image(systemName: profile.isKids ? "face.smiling" : "person.fill")
                                    .font(.system(size: 34))
                                    .foregroundStyle(Color.kovzaObsidian)
                            }
                            Text(profile.name).kovzaFont(17)
                            if profile.isKids {
                                Text("أطفال").kovzaFont(12).foregroundStyle(Color.kovzaGold)
                            }
                        }
                        .foregroundStyle(Color.kovzaSilver)
                    }
                    .contextMenu {
                        Button(role: .destructive) { auth.deleteProfile(profile) } label: {
                            Label("حذف البروفايل", systemImage: "trash")
                        }
                    }
                }
                if auth.profiles.count < 5 {
                    Button { showAdd = true } label: {
                        VStack(spacing: 10) {
                            ZStack {
                                Circle().stroke(Color.kovzaSlate, lineWidth: 1.5)
                                    .frame(width: 84, height: 84)
                                Image(systemName: "plus").font(.system(size: 30))
                                    .foregroundStyle(Color.kovzaSlate)
                            }
                            Text("بروفايل جديد").kovzaFont(17)
                                .foregroundStyle(Color.kovzaSlate)
                        }
                    }
                }
            }
            .padding(.horizontal, 30)

            Button("تسجيل الخروج") { auth.logout() }
                .kovzaFont(15).foregroundStyle(Color.kovzaSlate)
            Spacer()
        }
        .kovzaScreen()
        .sheet(isPresented: $showAdd) {
            VStack(spacing: 20) {
                Text("بروفايل جديد").kovzaFont(26)
                TextField("الاسم", text: $newName)
                    .kovzaFont(17)
                    .padding(16)
                    .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 14))
                Toggle("بروفايل أطفال", isOn: $isKids)
                    .kovzaFont(16).tint(Color.kovzaAmber)
                Button {
                    auth.addProfile(name: newName,
                                    colorHex: colors[auth.profiles.count % colors.count],
                                    isKids: isKids)
                    newName = ""; isKids = false; showAdd = false
                } label: {
                    Text("حفظ").kovzaFont(18)
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(Color.kovzaAmber, in: Capsule())
                        .foregroundStyle(Color.kovzaObsidian)
                }
                Spacer()
            }
            .padding(24)
            .kovzaScreen()
            .presentationDetents([.medium])
        }
    }
}
