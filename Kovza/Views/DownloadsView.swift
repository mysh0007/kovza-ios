import SwiftUI
import AVKit

struct DownloadsView: View {
    @EnvironmentObject private var downloads: DownloadManager
    @State private var playing: DownloadRecord?

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    KovzaHeader()
                    HStack {
                        Text("التنزيلات").kovzaFont(32)
                        Spacer()
                        Text(downloads.totalSizeText).kovzaFont(14)
                            .foregroundStyle(Color.kovzaSlate)
                    }

                    if downloads.records.isEmpty {
                        VStack(spacing: 16) {
                            Image(systemName: "arrow.down.circle")
                                .font(.system(size: 46)).foregroundStyle(Color.kovzaAmber)
                            Text("لا تنزيلات بعد.")
                                .kovzaFont(17).foregroundStyle(Color.kovzaSlate)
                            Text("من صفحة أي عمل، نزّل من مصدر مرخّص وشاهده دون اتصال.")
                                .kovzaFont(14).foregroundStyle(Color.kovzaSlate)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                    } else {
                        ForEach(downloads.records) { record in
                            HStack(spacing: 16) {
                                Image(systemName: record.state == "done" ? "play.circle.fill" : "arrow.down.circle")
                                    .font(.system(size: 34))
                                    .foregroundStyle(Color.kovzaAmber)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(record.title).kovzaFont(18)
                                    Text(statusText(record)).kovzaFont(13)
                                        .foregroundStyle(Color.kovzaSlate)
                                    if record.state == "downloading" {
                                        ProgressView(value: record.fraction)
                                            .tint(Color.kovzaAmber)
                                    }
                                }
                                Spacer()
                                if record.state == "downloading" {
                                    Button("إيقاف") { downloads.cancel(record) }
                                        .kovzaFont(14).foregroundStyle(Color.kovzaGold)
                                }
                            }
                            .padding(18)
                            .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 18))
                            .onTapGesture {
                                if record.state == "done" { playing = record }
                            }
                            .contextMenu {
                                Button(role: .destructive) { downloads.delete(record) } label: {
                                    Label("حذف التنزيل", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .kovzaScreen()
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(item: $playing) { record in
                OfflinePlayerView(url: downloads.localURL(for: record), title: record.title)
            }
        }
    }

    private func statusText(_ record: DownloadRecord) -> String {
        switch record.state {
        case "done":
            return "جاهز دون اتصال · " +
                ByteCountFormatter.string(fromByteCount: record.sizeBytes, countStyle: .file)
        case "downloading":
            return "جارٍ التنزيل · \(Int(record.fraction * 100))٪"
        case "failed":
            return "توقف التنزيل. حاول من صفحة العمل."
        default:
            return "في الانتظار"
        }
    }
}

struct OfflinePlayerView: View {
    let url: URL
    let title: String
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let player { VideoPlayer(player: player).ignoresSafeArea() }
            Button { player?.pause(); dismiss() } label: {
                Image(systemName: "xmark")
                    .padding(12)
                    .background(Color.kovzaPlaster.opacity(0.85), in: Circle())
                    .foregroundStyle(Color.kovzaSilver)
            }
            .padding(18)
        }
        .onAppear {
            player = AVPlayer(url: url)
            player?.play()
        }
        .onDisappear { player?.pause() }
    }
}
