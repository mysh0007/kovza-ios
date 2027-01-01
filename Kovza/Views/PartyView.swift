import SwiftUI

/// قسم المشاهدة الجماعية المستقل: إنشاء غرفة، انضمام برمز، واختيار العمل.
struct PartyView: View {
    @EnvironmentObject private var party: PartyStore
    @EnvironmentObject private var catalog: CatalogStore
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss
    @State private var joinCode = ""
    @State private var chosen: MediaItem?

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Text("مشاهدة جماعية").kovzaFont(30)
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").padding(11)
                                .background(Color.kovzaPlaster, in: Circle())
                                .foregroundStyle(Color.kovzaSilver)
                        }
                    }
                    Text("شاهد مع صديقك بنفس اللحظة. أنشئ غرفة واختر العمل، أو ادخل رمز غرفته.")
                        .kovzaFont(15).foregroundStyle(Color.kovzaSlate)

                    if let code = party.roomCode {
                        VStack(spacing: 12) {
                            Text("رمز غرفتك").kovzaFont(15)
                                .foregroundStyle(Color.kovzaSlate)
                            Text(code)
                                .font(.system(size: 44, weight: .bold, design: .monospaced))
                                .tracking(8)
                                .foregroundStyle(Color.kovzaGold)
                                .environment(\.layoutDirection, .leftToRight)
                            if !party.members.isEmpty {
                                Text("في الغرفة: \(party.members.joined(separator: "، "))")
                                    .kovzaFont(15)
                            }
                            Button("إنهاء الغرفة", role: .destructive) { party.leave() }
                                .kovzaFont(15)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(22)
                        .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 20))
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "انضم لغرفة صديقك")
                        HStack(spacing: 10) {
                            TextField("رمز الغرفة", text: $joinCode)
                                .font(.system(size: 20, weight: .semibold, design: .monospaced))
                                .multilineTextAlignment(.center)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .environment(\.layoutDirection, .leftToRight)
                                .padding(.vertical, 15)
                                .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 14))
                            Button("انضمام") {
                                Task {
                                    if let joined = await party.join(code: joinCode),
                                       let found = catalog.allItems.first(where: { $0.id == joined.itemId }) {
                                        chosen = found
                                    }
                                }
                            }
                            .kovzaFont(16)
                            .padding(.horizontal, 22).padding(.vertical, 15)
                            .background(Color.kovzaAmber, in: Capsule())
                            .foregroundStyle(Color.kovzaObsidian)
                        }
                        if let error = party.errorMessage {
                            Text(error).kovzaFont(13).foregroundStyle(Color.kovzaGold)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "أنشئ غرفة واختر العمل")
                        ForEach(catalog.allItems.prefix(12)) { item in
                            Button {
                                Task {
                                    await party.create(item: item)
                                    chosen = item
                                }
                            } label: {
                                HStack(spacing: 14) {
                                    PosterCard(item: item, width: 52)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.title).kovzaFont(16)
                                            .multilineTextAlignment(.leading)
                                        Text("\(item.kind) · \(item.year)")
                                            .kovzaFont(13).foregroundStyle(Color.kovzaSlate)
                                    }
                                    Spacer()
                                    Image(systemName: "person.2.fill")
                                        .foregroundStyle(Color.kovzaAmber)
                                }
                                .padding(12)
                                .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(20)
            }
            .kovzaScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $chosen) { DetailView(item: $0) }
            .task { if !catalog.isLoaded { await catalog.load(backendURL: auth.backendURL) } }
        }
    }
}
