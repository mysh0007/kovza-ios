import SwiftUI

struct AddonsView: View {
    @EnvironmentObject private var addons: AddonsStore
    @EnvironmentObject private var addonClient: AddonClient
    @State private var manifestURL = ""

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    KovzaHeader()
                    Text("الإضافات").kovzaFont(32)
                    Text("إضافات رسمية ومصادر مرخّصة فقط.")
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
                                Task { await addonClient.install(manifestURLString: manifestURL) }
                            }
                            .kovzaFont(16)
                            .padding(.horizontal, 20).padding(.vertical, 14)
                            .background(Color.kovzaAmber, in: Capsule())
                            .foregroundStyle(Color.kovzaObsidian)
                        }
                        if let error = addonClient.errorMessage {
                            Text(error).kovzaFont(13).foregroundStyle(Color.kovzaGold)
                        }
                        ForEach(addonClient.installed) { addon in
                            HStack {
                                Image(systemName: "puzzlepiece.extension")
                                    .foregroundStyle(Color.kovzaAmber)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(addon.name).kovzaFont(16)
                                    Text(addon.manifestURL).font(.system(size: 11))
                                        .foregroundStyle(Color.kovzaSlate).lineLimit(1)
                                }
                                Spacer()
                                Button(role: .destructive) { addonClient.remove(addon) } label: {
                                    Image(systemName: "trash").foregroundStyle(Color.kovzaGold)
                                }
                            }
                            .padding(16)
                            .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 16))
                        }
                    }

                    SectionTitle(title: "إضافات كوفزا")
                    ForEach(SampleData.addons) { addon in
                        HStack(spacing: 16) {
                            Image(systemName: addon.symbol)
                                .font(.system(size: 22))
                                .foregroundStyle(Color.kovzaAmber)
                                .frame(width: 52, height: 52)
                                .background(Color.kovzaObsidian, in: RoundedRectangle(cornerRadius: 14))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(addon.name).kovzaFont(18)
                                Text(addon.detail).kovzaFont(14)
                                    .foregroundStyle(Color.kovzaSlate)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { addons.enabled.contains(addon.id) },
                                set: { _ in addons.toggle(addon) }
                            ))
                            .labelsHidden()
                            .tint(Color.kovzaAmber)
                        }
                        .padding(18)
                        .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                .padding(20)
            }
            .kovzaScreen()
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}
