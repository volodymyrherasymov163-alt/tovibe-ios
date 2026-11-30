import SwiftUI

/// Full-screen "Сейчас играет": big cover on its own color, controls, sound info.
struct NowPlayingView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @Environment(\.accent) var accent
    @State private var tint = Color(hex: 0x3a2b58)
    @State private var drag: CGFloat = 0
    @State private var scrub: Double?
    @State private var showQueue = false
    @State private var showEq = false

    @State private var showLyrics = Demo.screen == "lyrics"
    @State private var tintUI: UIColor?

    var body: some View {
        GeometryReader { geo in
            if let t = player.current {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        VStack(spacing: 0) {
                            header
                            Spacer(minLength: 12)
                            CoverView(source: t.cover ? .track(t.id) : nil, seed: t.album + t.artist, corner: 10)
                                .frame(width: geo.size.width - 48, height: geo.size.width - 48)
                                .shadow(color: .black.opacity(0.5), radius: 30, y: 16)
                                .scaleEffect(player.playing ? 1 : 0.9)
                                .animation(.spring(response: 0.45, dampingFraction: 0.75), value: player.playing)
                                .gesture(dismissDrag)
                            Spacer(minLength: 12)
                            titleRow(t)
                            progress(t).padding(.top, 18)
                            controls.padding(.top, 10)
                            footer.padding(.top, 18)
                        }
                        .frame(height: geo.size.height)
                        // below the player, like Spotify: lyrics preview
                        LyricsCard(color: lyricColor) { showLyrics = true }
                            .padding(.top, 4)
                            .padding(.bottom, 40)
                    }
                    .padding(.horizontal, 24)
                }
            }
        }
        .background(
            LinearGradient(colors: [tint, tint.opacity(0.55), .black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.6), value: tint)
        )
        .offset(y: max(drag, 0))
        .task(id: player.current?.id) { await pickTint() }
        .sheet(isPresented: $showQueue) { QueueView().presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showEq) { NavigationStack { EqView() }.presentationDetents([.large]) }
        .fullScreenCover(isPresented: $showLyrics) { LyricsScreen(color: lyricColor) }
        .onChange(of: player.current == nil) { gone in if gone { dismiss() } }
    }

    /// Lyrics background from the cover we show (Spotify's own colors belong to its release).
    private var lyricColor: Color { lyricBackground(tintUI) }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in if v.translation.height > 0 && abs(v.translation.width) < v.translation.height { drag = v.translation.height } }
            .onEnded { v in
                if v.translation.height > 140 || v.predictedEndTranslation.height > 320 { dismiss() }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { drag = 0 }
            }
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: 20, weight: .semibold)).frame(width: 44, height: 44)
            }
            Spacer()
            VStack(spacing: 2) {
                Text("ИГРАЕТ ИЗ").font(.tv(10.5, .semibold)).tracking(1).foregroundStyle(Palette.muted)
                Text(player.context ?? "Медиатека").font(.tv(13.5, .bold)).lineLimit(1)
            }
            Spacer()
            Menu {
                if let t = player.current { TrackMenu(track: t) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold)).frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(Palette.text)
    }

    private func titleRow(_ t: Track) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(t.title).font(.tv(23, .bold)).tracking(-0.4).lineLimit(1)
                NavigationLinkLess(artist: t.primaryArtist) {
                    Text(t.artist).font(.tv(16)).foregroundStyle(Palette.muted).lineLimit(1)
                }
            }
            Spacer()
            Button { store.toggleLike(t) } label: {
                Image(systemName: store.isLiked(t) ? "heart.fill" : "heart")
                    .font(.tv(26))
                    .foregroundStyle(store.isLiked(t) ? accent : Palette.text)
                    .scaleEffect(store.isLiked(t) ? 1.08 : 1)
                    .animation(.spring(response: 0.3, dampingFraction: 0.5), value: store.isLiked(t))
            }
        }
    }

    private func progress(_ t: Track) -> some View {
        let pos = scrub ?? player.position
        let frac = t.duration > 0 ? min(max(pos / t.duration, 0), 1) : 0
        return VStack(spacing: 6) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25)).frame(height: 4)
                    Capsule().fill(.white).frame(width: g.size.width * frac, height: 4)
                    Circle().fill(.white).frame(width: scrub == nil ? 12 : 16, height: scrub == nil ? 12 : 16)
                        .offset(x: g.size.width * frac - (scrub == nil ? 6 : 8))
                }
                .frame(height: 20)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in scrub = min(max(v.location.x / g.size.width, 0), 1) * t.duration }
                        .onEnded { _ in
                            if let s = scrub { player.seek(to: s) }
                            scrub = nil
                        }
                )
            }
            .frame(height: 20)
            HStack {
                Text(fmtTime(pos))
                Spacer()
                Text("-" + fmtTime(max(t.duration - pos, 0)))
            }
            .font(.tv(12)).monospacedDigit().foregroundStyle(Palette.muted)
        }
    }

    private var controls: some View {
        HStack {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle").font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(player.shuffle ? accent : Palette.text)
            }
            Spacer()
            Button { player.previous() } label: { Image(systemName: "backward.end.fill").font(.system(size: 30)) }
            Spacer()
            Button { player.toggle() } label: {
                ZStack {
                    Circle().fill(.white).frame(width: 70, height: 70)
                    if player.buffering {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.black).offset(x: player.playing ? 0 : 2)
                    }
                }
            }
            .buttonStyle(ScalePress())
            Spacer()
            Button { player.next() } label: { Image(systemName: "forward.end.fill").font(.system(size: 30)) }
            Spacer()
            Button { player.cycleRepeat() } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat").font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(player.repeatMode == .off ? Palette.text : accent)
            }
        }
        .foregroundStyle(Palette.text)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button { showEq = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: player.correction != nil ? "headphones" : "slider.vertical.3")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(player.eqOn ? accent : Palette.muted)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(player.output).font(.tv(12.5, .semibold)).lineLimit(1)
                        Text(!player.eqOn ? "Эквалайзер выключен" : player.correction.map { "AutoEQ: \($0) · эквалайзер" } ?? "Эквалайзер")
                            .font(.tv(11.5)).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                }
                .foregroundStyle(Palette.text)
            }
            Spacer()
            Button { showQueue = true } label: {
                Image(systemName: "list.bullet").font(.system(size: 19, weight: .semibold)).frame(width: 40, height: 40)
            }
            .foregroundStyle(Palette.text)
        }
    }

    /// Background color from the cover (its average, made darker).
    private func pickTint() async {
        guard let t = player.current, t.cover, let img = await Covers.shared.image(.track(t.id)), let c = img.averageColor else {
            tint = Color(hex: 0x3a2b58)
            tintUI = nil
            return
        }
        tint = c
        tintUI = img.averageUIColor
    }
}

/// Artist name that opens the artist page (closes the player first).
struct NavigationLinkLess<L: View>: View {
    let artist: String
    @ViewBuilder let label: () -> L
    var body: some View { label() }
}

extension UIImage {
    var averageColor: Color? {
        guard let cg = cgImage else { return nil }
        let w = 8, h = 8
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var r = 0.0, g = 0.0, b = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            r += Double(px[i]); g += Double(px[i + 1]); b += Double(px[i + 2])
        }
        let n = Double(w * h) * 255
        var (hue, sat, bri, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(red: r / n, green: g / n, blue: b / n, alpha: 1).getHue(&hue, saturation: &sat, brightness: &bri, alpha: &a)
        // keep it deep enough for white text
        return Color(hue: Double(hue), saturation: Double(min(sat * 1.15, 0.85)), brightness: Double(min(max(bri, 0.25), 0.5)))
    }

    var averageUIColor: UIColor? {
        guard let cg = cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }
}

struct QueueView: View {
    @EnvironmentObject var player: Player
    @Environment(\.accent) var accent

    var body: some View {
        NavigationStack {
            List {
                if let t = player.current {
                    Section("Сейчас играет") {
                        row(t, current: true)
                    }
                }
                let upcoming = Array(player.queue.enumerated()).filter { $0.offset > player.index }
                if !upcoming.isEmpty {
                    Section("Далее") {
                        ForEach(upcoming, id: \.offset) { i, t in
                            Button { player.jump(to: i) } label: { row(t, current: false) }
                                .swipeActions {
                                    Button(role: .destructive) { player.remove(at: i) } label: { Label("Убрать", systemImage: "trash") }
                                }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Palette.panel)
            .navigationTitle("Очередь")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func row(_ t: Track, current: Bool) -> some View {
        HStack(spacing: 12) {
            CoverView(source: t.cover ? .track(t.id) : nil, seed: t.album + t.artist).frame(width: 40, height: 40)
                .nowPlaying(current, on: player.playing)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.title).font(.tv(15, .medium)).foregroundStyle(current ? accent : Palette.text).lineLimit(1)
                Text(t.artist).font(.tv(12.5)).foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer()
            Text(fmtTime(t.duration)).font(.tv(12.5)).monospacedDigit().foregroundStyle(Palette.dim)
        }
        .listRowBackground(Palette.raise)
    }
}
