import SwiftUI
import AVKit
import UIKit

/// مشغّل iOS للمصادر المباشرة التي يملك المستخدم حق استخدامها.
/// يعتمد AVPlayer/AVPlayerViewController؛ دعم الترميزات والبروتوكولات وفق ما يدعمه iOS والجهاز.
struct PlayerView: View {
    let item: MediaItem
    var episode: Episode? = nil
    var sourceURL: URL? = nil
    var sourceHeaders: [String: String] = [:]
    var sourceQuality: String? = nil
    var sourceNotWebReady = false
    var alternativeSources: [StreamSource] = []

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var addonClient: AddonClient
    @Environment(\.dismiss) private var dismiss

    @State private var player: AVPlayer?
    @State private var didInitializePlayback = false
    @State private var isPlaying = false
    @State private var position: Double = 0
    @State private var lastSavedPosition: Double = 0
    @State private var realDuration: Double = 0
    @State private var playbackError: String?
    @State private var showControls = true
    @State private var currentFallbackSource: StreamSource?
    @State private var attemptedSourceURLs: Set<String> = []

    @State private var subtitleTracks: [SubtitleTrack] = []
    @State private var selectedSubtitle: SubtitleTrack?
    @State private var subtitleCues: [SubtitleCue] = []
    @State private var subtitleOffset: Double = 0
    @State private var subtitleSize: Double = 19
    @State private var subtitlesLoading = false
    @State private var subtitleError: String?
    @State private var subtitleRequestID = UUID()

    private var activeSourceURL: URL? { currentFallbackSource?.url ?? sourceURL ?? item.streamURL }
    private var activeSourceHeaders: [String: String] { currentFallbackSource?.proxyHeaders ?? sourceHeaders }
    private var activeSourceQuality: String { currentFallbackSource?.quality ?? sourceQuality ?? item.quality }
    private var activeSourceNotWebReady: Bool { currentFallbackSource?.notWebReady ?? sourceNotWebReady }

    private var duration: Double {
        if realDuration > 0 { return realDuration }
        if let episode, episode.durationMinutes > 0 { return Double(episode.durationMinutes * 60) }
        return 0
    }

    private var progress: Double {
        duration > 0 ? min(max(position / duration, 0), 1) : 0
    }

    private var activeCue: SubtitleCue? {
        subtitleCues.first {
            position + subtitleOffset >= $0.start && position + subtitleOffset <= $0.end
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let player {
                PlayerViewControllerHost(player: player)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
                    }
            } else {
                unavailableView
            }

            if let cue = activeCue {
                VStack {
                    Spacer()
                    Text(cue.text)
                        .kovzaFont(subtitleSize)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
                        .padding(.bottom, showControls ? 205 : 48)
                }
                .padding(.horizontal, 24)
                .allowsHitTesting(false)
            }

            if episode != nil && position >= 5 && position < 180 {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button("تخطي المقدمة") { skip(85) }
                            .kovzaFont(16)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .background(Color.kovzaPlaster.opacity(0.92), in: Capsule())
                            .foregroundStyle(Color.kovzaSilver)
                            .overlay(Capsule().stroke(Color.kovzaAmber, lineWidth: 1))
                    }
                    .padding(.bottom, showControls ? 210 : 60)
                    .padding(.horizontal, 20)
                }
            }

            if let playbackError {
                VStack {
                    Spacer()
                    VStack(spacing: 10) {
                        Label("تعذّر تشغيل المصدر", systemImage: "exclamationmark.triangle.fill")
                            .kovzaFont(17)
                        Text(playbackError)
                            .kovzaFont(13)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Color.kovzaSlate)
                        Button("إعادة المحاولة") { retryPlayback() }
                            .kovzaFont(15)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(Color.kovzaAmber, in: Capsule())
                            .foregroundStyle(Color.kovzaObsidian)
                    }
                    .padding(18)
                    .frame(maxWidth: 420)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                    Spacer()
                }
                .padding(.horizontal, 24)
            } else if isWaitingForPlayback {
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        ProgressView().tint(Color.kovzaAmber)
                        Text("جارٍ الاتصال بمصدر الفيديو…")
                            .kovzaFont(15)
                    }
                    .padding(14)
                    .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            if showControls {
                controls
                    .transition(.opacity)
            }
        }
        .task {
            initializePlaybackIfNeeded()
            await playbackUpdateLoop()
        }
        .task {
            await loadSubtitleTracks()
        }
        .onDisappear {
            saveProgress()
            player?.pause()
            isPlaying = false
        }
    }

    private var unavailableView: some View {
        VStack(spacing: 18) {
            KovzaEmblem().frame(width: 72, height: 82)
            Text(episode.map { "\(item.title) · \($0.title)" } ?? item.title)
                .kovzaFont(26)
            Text("لا يوجد رابط تشغيل. أضف مصدرًا مباشرًا أو شبكيًا تملك حق استخدامه.")
                .kovzaFont(15)
                .foregroundStyle(Color.kovzaSlate)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
        }
    }

    private var controls: some View {
        VStack {
            HStack(spacing: 12) {
                Button { close() } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .semibold))
                        .padding(12)
                        .background(Color.kovzaPlaster.opacity(0.8), in: Circle())
                        .foregroundStyle(Color.kovzaSilver)
                }
                .accessibilityLabel("إغلاق المشغل")

                Spacer()
                Text(activeSourceQuality)
                    .kovzaFont(14)
                    .foregroundStyle(Color.kovzaGold)
                AirPlayRoutePicker()
                    .frame(width: 38, height: 38)
                .background(Color.kovzaPlaster.opacity(0.8), in: Circle())
                    .accessibilityLabel("تشغيل عبر AirPlay")
            }

            if activeSourceNotWebReady {
                Text("الإضافة تصنّف المصدر بأنه غير جاهز لمشغلات الويب؛ قد يختلف توافقه مع AVPlayer.")
                    .kovzaFont(12).foregroundStyle(Color.kovzaSlate)
                    .multilineTextAlignment(.center)
            }

            Spacer()

            VStack(spacing: 14) {
                Slider(value: Binding(
                    get: { progress },
                    set: { seek(to: $0 * duration) }
                ), in: 0...1)
                .tint(Color.kovzaAmber)
                .disabled(duration <= 0)
                .accessibilityLabel("موضع التشغيل")

                HStack {
                    Text(timeString(position)).font(.kovzaTime(14))
                    Spacer()
                    Text("-" + timeString(max(duration - position, 0)))
                        .font(.kovzaTime(14))
                        .foregroundStyle(Color.kovzaSlate)
                }

                HStack(spacing: 12) {
                    subtitleMenu
                    Spacer(minLength: 4)
                    Button { subtitleOffset -= 0.1 } label: {
                        Image(systemName: "backward.end")
                    }
                    .accessibilityLabel("تأخير الترجمة 0.1 ثانية")
                    Text(String(format: "%+.1f", subtitleOffset))
                        .font(.kovzaTime(13))
                        .monospacedDigit()
                    Button { subtitleOffset += 0.1 } label: {
                        Image(systemName: "forward.end")
                    }
                    .accessibilityLabel("تقديم الترجمة 0.1 ثانية")
                    Button { subtitleSize = max(subtitleSize - 2, 14) } label: {
                        Image(systemName: "textformat.size.smaller")
                    }
                    .accessibilityLabel("تصغير الترجمة")
                    Button { subtitleSize = min(subtitleSize + 2, 30) } label: {
                        Image(systemName: "textformat.size.larger")
                    }
                    .accessibilityLabel("تكبير الترجمة")
                }
                .foregroundStyle(Color.kovzaSilver)
                .font(.system(size: 15))

                HStack(spacing: 44) {
                    Button { skip(-10) } label: {
                        Image(systemName: "gobackward.10").font(.system(size: 26))
                    }
                    .accessibilityLabel("رجوع 10 ثوانٍ")
                    Button { togglePlay() } label: {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30))
                            .padding(22)
                            .background(Color.kovzaAmber, in: Circle())
                            .foregroundStyle(Color.kovzaObsidian)
                    }
                    .accessibilityLabel(isPlaying ? "إيقاف مؤقت" : "تشغيل")
                    Button { skip(10) } label: {
                        Image(systemName: "goforward.10").font(.system(size: 26))
                    }
                    .accessibilityLabel("تقديم 10 ثوانٍ")
                }
                .foregroundStyle(Color.kovzaSilver)
            }
            .padding(20)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        }
        .padding(18)
    }

    private var subtitleMenu: some View {
        Menu {
            Button {
                Task { await chooseSubtitle(nil) }
            } label: {
                if selectedSubtitle == nil {
                    Label("إيقاف الترجمة", systemImage: "checkmark")
                } else {
                    Text("إيقاف الترجمة")
                }
            }

            if subtitleTracks.isEmpty {
                Text(subtitlesLoading ? "جارٍ البحث عن ترجمات…" : "لا توجد مسارات ترجمة متاحة")
            } else {
                ForEach(subtitleTracks) { track in
                    Button {
                        Task { await chooseSubtitle(track) }
                    } label: {
                        if selectedSubtitle?.id == track.id {
                            Label(subtitleLabel(track), systemImage: "checkmark")
                        } else {
                            Text(subtitleLabel(track))
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "captions.bubble")
                Text(selectedSubtitle?.language ?? "الترجمة")
                    .kovzaFont(13)
                    .lineLimit(1)
                if subtitlesLoading { ProgressView().scaleEffect(0.7) }
            }
            .frame(maxWidth: 150)
        }
        .accessibilityLabel("اختيار مسار الترجمة")
        .overlay(alignment: .top) {
            if let subtitleError {
                Text(subtitleError)
                    .kovzaFont(11)
                    .foregroundStyle(Color.kovzaGold)
                    .fixedSize()
                    .offset(y: -22)
            }
        }
    }

    private var isWaitingForPlayback: Bool {
        guard let player, let currentItem = player.currentItem else { return false }
        return (isPlaying && currentItem.status == .unknown) ||
            player.timeControlStatus == .waitingToPlayAtSpecifiedRate
    }

    @MainActor
    private func initializePlaybackIfNeeded() {
        guard !didInitializePlayback else { return }
        didInitializePlayback = true

        if let entry = library.progress(for: item, episodeId: episode?.id) {
            position = max(entry.positionSeconds, 0)
            lastSavedPosition = position
            realDuration = max(entry.durationSeconds, 0)
        }

        guard let url = activeSourceURL else { return }
        attemptedSourceURLs.insert(url.absoluteString)
        let avPlayer = AVPlayer(playerItem: makePlayerItem(for: url))
        player = avPlayer
        if position > 0 {
            avPlayer.seek(to: CMTime(seconds: position, preferredTimescale: 600))
        }
    }

    @MainActor
    private func playbackUpdateLoop() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(nanoseconds: 1_000_000_000)
            } catch {
                return
            }
            refreshPlaybackState()
        }
    }

    private func makePlayerItem(for url: URL, headers: [String: String]? = nil) -> AVPlayerItem {
        let requestHeaders = headers ?? activeSourceHeaders
        let options: [String: Any] = requestHeaders.isEmpty
            ? [:]
            : ["AVURLAssetHTTPHeaderFieldsKey": requestHeaders]
        return AVPlayerItem(asset: AVURLAsset(url: url, options: options))
    }

    @MainActor
    private func attemptNextSource() -> Bool {
        guard let player else { return false }
        for source in alternativeSources {
            guard let url = source.url,
                  !attemptedSourceURLs.contains(url.absoluteString) else { continue }
            attemptedSourceURLs.insert(url.absoluteString)
            currentFallbackSource = source
            playbackError = nil
            player.replaceCurrentItem(with: makePlayerItem(for: url, headers: source.proxyHeaders))
            if position > 0 {
                player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
            }
            player.play()
            isPlaying = true
            return true
        }
        return false
    }

    @MainActor
    private func refreshPlaybackState() {
        guard let player else { return }
        isPlaying = player.timeControlStatus == .playing

        if let currentItem = player.currentItem {
            if currentItem.status == .failed {
                let message = currentItem.error?.localizedDescription ?? "تحقق من الرابط والاتصال، ثم أعد المحاولة."
                if !attemptNextSource() { playbackError = message }
                return
            } else {
                let itemDuration = currentItem.duration.seconds
                if itemDuration.isFinite, itemDuration > 0 {
                    realDuration = itemDuration
                }
            }
        }

        let current = player.currentTime().seconds
        if current.isFinite, current >= 0 {
            position = current
        }

        if duration > 0, position >= duration - 0.75 {
            isPlaying = false
            saveProgress()
            player.pause()
        } else if isPlaying, Int(position / 5) > Int(lastSavedPosition / 5) {
            saveProgress()
        }
    }

    private func saveProgress() {
        guard didInitializePlayback else { return }
        library.saveProgress(item: item, episodeId: episode?.id,
                             positionSeconds: position, durationSeconds: duration)
        lastSavedPosition = position
    }

    private func togglePlay() {
        guard let player else { return }
        playbackError = nil
        if player.timeControlStatus == .playing {
            player.pause()
            isPlaying = false
            saveProgress()
        } else {
            player.play()
            isPlaying = true
        }
    }

    private func seek(to target: Double) {
        guard let player, duration > 0 else { return }
        position = min(max(target, 0), duration)
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
        saveProgress()
    }

    private func skip(_ seconds: Double) {
        let target = max(position + seconds, 0)
        seek(to: duration > 0 ? min(target, duration) : target)
    }

    private func retryPlayback() {
        guard let url = activeSourceURL, let player else { return }
        playbackError = nil
        isPlaying = false
        attemptedSourceURLs.insert(url.absoluteString)
        let replacement = makePlayerItem(for: url)
        player.replaceCurrentItem(with: replacement)
        if position > 0 {
            player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
        }
        player.play()
        isPlaying = true
    }

    @MainActor
    private func loadSubtitleTracks() async {
        subtitlesLoading = true
        subtitleError = nil
        subtitleTracks = await addonClient.subtitles(for: item, episode: episode)
        subtitlesLoading = false
    }

    @MainActor
    private func chooseSubtitle(_ track: SubtitleTrack?) async {
        subtitleRequestID = UUID()
        let requestID = subtitleRequestID
        selectedSubtitle = track
        subtitleCues = []
        subtitleError = nil
        guard let track else {
            subtitlesLoading = false
            return
        }

        subtitlesLoading = true
        defer {
            if subtitleRequestID == requestID { subtitlesLoading = false }
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: track.url)
            guard subtitleRequestID == requestID else { return }
            guard let text = String(data: data, encoding: .utf8) else {
                subtitleError = "تعذرت قراءة ملف الترجمة."
                return
            }
            subtitleCues = SubtitleParser.parseSRT(text)
            if subtitleCues.isEmpty { subtitleError = "ملف الترجمة فارغ أو غير مدعوم." }
        } catch {
            guard subtitleRequestID == requestID else { return }
            subtitleError = "تعذر تحميل مسار الترجمة."
        }
    }

    private func subtitleLabel(_ track: SubtitleTrack) -> String {
        [track.language, track.source].compactMap { $0 }.joined(separator: " · ")
    }

    private func close() {
        saveProgress()
        player?.pause()
        isPlaying = false
        dismiss()
    }

    private func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }
}

/// AVPlayerViewController يوفّر مسار AVKit الأصلي لـ PiP على iOS؛
/// تمرير AVPlayer نفسه يمنع إنشاء مشغل ثانٍ داخل غلاف SwiftUI.
private struct PlayerViewControllerHost: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.showsPlaybackControls = false
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
    }
}

/// زر AirPlay الأصلي من AVKit، مستقل عن دعم AirPlay المدمج في كوديك أو إضافة.
private struct AirPlayRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView(frame: .zero)
        picker.tintColor = .white
        picker.activeTintColor = UIColor(Color.kovzaAmber)
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        picker.tintColor = .white
        picker.activeTintColor = UIColor(Color.kovzaAmber)
    }
}
