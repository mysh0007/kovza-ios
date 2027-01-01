import SwiftUI

/// رمز كوفزا مرسوم بهندسة حزمة الهوية نفسها.
struct KovzaEmblem: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.kovzaSilver)
                    .frame(width: w * 0.3245, height: h)
                Path { p in
                    p.move(to: CGPoint(x: w * 0.5984, y: 0))
                    p.addLine(to: CGPoint(x: w, y: 0))
                    p.addLine(to: CGPoint(x: w * 0.6330, y: h * 0.4976))
                    p.addLine(to: CGPoint(x: w * 0.3431, y: h * 0.3341))
                    p.closeSubpath()
                }.fill(Color.kovzaAmber)
                Path { p in
                    p.move(to: CGPoint(x: w * 0.3431, y: h * 0.6659))
                    p.addLine(to: CGPoint(x: w * 0.6330, y: h * 0.5024))
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.addLine(to: CGPoint(x: w * 0.5984, y: h))
                    p.closeSubpath()
                }.fill(Color.kovzaGold)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct SectionTitle: View {
    let title: String
    var body: some View {
        Text(title).kovzaFont(22).foregroundStyle(Color.kovzaSilver)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PosterCard: View {
    let item: MediaItem
    var width: CGFloat = 132
    var progress: Double? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(item.posterGradient)
                    .frame(width: width, height: width * 1.45)
                    .overlay {
                        if let poster = item.posterURL, let url = URL(string: poster) {
                            AsyncImage(url: url) { image in
                                image.resizable().scaledToFill()
                            } placeholder: { Color.clear }
                            .frame(width: width, height: width * 1.45)
                            .clipped()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                if let progress, progress > 0 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.18))
                            Capsule().fill(Color.kovzaAmber)
                                .frame(width: geo.size.width * progress)
                        }
                    }
                    .frame(height: 4)
                    .padding(10)
                }
            }
            Text(item.title).kovzaFont(16).lineLimit(1)
            Text(item.quality.isEmpty
                 ? "\(item.year) · ★ \(String(format: "%.1f", item.rating)) · \(item.ratingSource ?? "TMDB")"
                 : "\(item.year) · \(item.quality)")
                .kovzaFont(13).foregroundStyle(Color.kovzaSlate)
        }
        .frame(width: width, alignment: .leading)
    }
}

struct KovzaHeader: View {
    @EnvironmentObject private var auth: AuthStore
    @State private var showSettings = false
    var body: some View {
        HStack(spacing: 12) {
            KovzaEmblem().frame(width: 30, height: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text("KOVZA").font(.system(size: 17, weight: .semibold)).tracking(4)
                Text("كُوفزا").kovzaFont(15).foregroundStyle(Color.kovzaAmber)
            }
            Spacer()
            if let profile = auth.activeProfile {
                Button { auth.activeProfile = nil } label: {
                    ZStack {
                        Circle().fill(Color(hex: profile.colorHex)).frame(width: 38, height: 38)
                        Image(systemName: "person.fill").font(.system(size: 16))
                            .foregroundStyle(Color.kovzaObsidian)
                    }
                }
            }
            Button { showSettings = true } label: {
                Image(systemName: "gearshape").font(.system(size: 19))
                    .foregroundStyle(Color.kovzaSilver)
                    .padding(10)
                    .background(Color.kovzaPlaster, in: Circle())
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }
}
