import SwiftUI
import AVKit

/// مشغّل كوفزا: استئناف من آخر موضع، حفظ تقدّم مفصّل كل ثوانٍ،
/// وتشغيل حقيقي بـ AVPlayer عند وصول رابط من مصدر مرخّص أو إضافة رسمية.
struct PlayerView: View {
    let item: MediaItem
    var episode: Episode? = nil
    var sourceURL: URL? = nil

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var addonClient: AddonClient
    @EnvironmentObject private var party: PartyStore
    @State private var partyTick = 0
    @Environment(\.dismiss) private var dismiss

    @State private var isPlaying = false
    @State private var position: Double = 0
    @State private var player: AVPlayer?
    @State private var showControls = true
    @State private var cues: [SubtitleCue] = []
    @State private var subtitleOffset: Double = 0
    @State private var subtitleSize: Double = 19
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    @State private var realDuration: Double = 0
    private var duration: Double {
        if realDuration > 0 { return realDuration }
        if let episode, episode.durationMinutes > 0 { return Double(episode.durationMinutes * 60) }
        return 0
    }
    private var progress: Double { duration > 0 ? position / duration : 0 }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let player {
                VideoPlayer(player: player).ignoresSafeArea()
            } else {
                VStack(spacing: 18) {
                    KovzaEmblem().frame(width: 72, height: 82)
                    Text(episode.map { "\(item.title) · \($0.title)" } ?? item.title)
                        .kovzaFont(26)
                    Text(sourceURL == nil
                         ? "لا مصدر قابل للتشغيل لهذا العمل من إضافاتك. ارجع واختر مصدرًا من القائمة، أو جرّب عملًا آخر."
                         : "الاتصال متوقف مؤقتاً.")
                        .kovzaFont(15).foregroundStyle(Color.kovzaSlate)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                }
            }

            if let cue = cues.first(where: { position + subtitleOffset >= $0.start && position + subtitleOffset <= $0.end }) {
                VStack {
                    Spacer()
                    Text(cue.text)
                        .kovzaFont(subtitleSize)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                        .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                        .padding(.bottom, showControls ? 190 : 44)
                }
                .padding(.horizontal, 24)
            }

            if episode != nil && position < 180 && position > 5 {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button("تخطي المقدمة") { skip(85) }
                            .kovzaFont(16)
                            .padding(.horizontal, 22).padding(.vertical, 12)
                            .background(Color.kovzaPlaster.opacity(0.92), in: Capsule())
                            .foregroundStyle(Color.kovzaSilver)
                            .overlay(Capsule().stroke(Color.kovzaAmber, lineWidth: 1))
                    }
                    .padding(.bottom, showControls ? 200 : 60)
                    .padding(.horizontal, 20)
                }
            }

            if showControls {
                VStack {
                    HStack {
                        Button { close() } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 17, weight: .semibold))
                                .padding(12)
                                .background(Color.kovzaPlaster.opacity(0.8), in: Circle())
                                .foregroundStyle(Color.kovzaSilver)
                        }
                        Spacer()
                        Text(item.quality).kovzaFont(14).foregroundStyle(Color.kovzaGold)
                    }
                    Spacer()

                    VStack(spacing: 16) {
                        Slider(value: Binding(
                            get: { progress },
                            set: { position = $0 * duration; player?.seek(to: CMTime(seconds: position, preferredTimescale: 600)); save() }
                        ), in: 0...1)
                        .tint(Color.kovzaAmber)

                        HStack {
                            Text(timeString(position)).font(.kovzaTime(14))
                            Spacer()
                            Text("-" + timeString(duration - position))
                                .font(.kovzaTime(14)).foregroundStyle(Color.kovzaSlate)
                        }

                        HStack(spacing: 18) {
                            Text("الترجمة").kovzaFont(13).foregroundStyle(Color.kovzaSlate)
                            Button("-0.1") { subtitleOffset -= 0.1 }
                            Text(String(format: "%+.1f", subtitleOffset)).font(.kovzaTime(13))
                            Button("+0.1") { subtitleOffset += 0.1 }
                            Spacer()
                            Button { subtitleSize = max(subtitleSize - 2, 14) } label: {
                                Image(systemName: "textformat.size.smaller")
                            }
                            Button { subtitleSize = min(subtitleSize + 2, 30) } label: {
                                Image(systemName: "textformat.size.larger")
                            }
                        }
                        .foregroundStyle(Color.kovzaSilver)

                        HStack(spacing: 44) {
                            Button { skip(-10) } label: {
                                Image(systemName: "gobackward.10").font(.system(size: 26))
                            }
                            Button { togglePlay() } label: {
                                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 30))
                                    .padding(22)
                                    .background(Color.kovzaAmber, in: Circle())
                                    .foregroundStyle(Color.kovzaObsidian)
                            }
                            Button { skip(10) } label: {
                                Image(systemName: "goforward.10").font(.system(size: 26))
                            }
                        }
                        .foregroundStyle(Color.kovzaSilver)
                    }
                    .padding(22)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                }
                .padding(18)
            }
        }
        .onTapGesture { withAnimation { showControls.toggle() } }
        .onAppear {
            if let entry = library.progress(for: item, episodeId: episode?.id) {
                position = entry.positionSeconds
            }
            if let url = sourceURL ?? item.streamURL {
                let avPlayer = AVPlayer(url: url)
                player = avPlayer
                if position > 0 {
                    avPlayer.seek(to: CMTime(seconds: position, preferredTimescale: 600))
                }
            }
        }
        .onReceive(timer) { _ in
            guard isPlaying else { return }
            if let player {
                position = player.currentTime().seconds
            } else {
                if let player {
                                let current = player.currentTime().seconds
                                if current.isFinite { position = current }
                                if let itemDuration = player.currentItem?.duration.seconds,
                                   itemDuration.isFinite, itemDuration > 0 {
                                    realDuration = itemDuration
                                }
                            } else {
                                position = min(position + 1, max(duration, position + 1))
                            }
            }
            if Int(position) % 5 == 0 { save() }
            if position >= duration {
                isPlaying = false
                save()
            }
        }
        .task {
            if let track = await addonClient.subtitles(for: item).first,
               let (data, _) = try? await URLSession.shared.data(from: track.url),
               let text = String(data: data, encoding: .utf8) {
                cues = SubtitleParser.parseSRT(text)
            }
        }
        .onDisappear { save(); player?.pause() }
    }

    private func save() {
        library.saveProgress(item: item, episodeId: episode?.id,
                             positionSeconds: position, durationSeconds: duration)
    }
    private func togglePlay() {
        isPlaying.toggle()
        if let player { isPlaying ? player.play() : player.pause() }
        if !isPlaying { save() }
    }
    private func skip(_ seconds: Double) {
        position = min(max(position + seconds, 0), duration)
        player?.seek(to: CMTime(seconds: position, preferredTimescale: 600))
        save()
    }
    private func close() {
        save()
        player?.pause()
        dismiss()
    }
    private func timeString(_ seconds: Double) -> String {
        let s = Int(seconds)
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}
