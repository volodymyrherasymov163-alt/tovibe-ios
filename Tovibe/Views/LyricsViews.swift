import SwiftUI

/// Lyrics background from the cover's color: a mid tone that white text reads on.
func lyricBackground(_ c: UIColor?) -> Color {
    guard let c else { return Color(hex: 0x4a3a6a) }
    var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    let sat = min(max(s, 0.25), 0.75) * 0.75
    return Color(hue: Double(h), saturation: Double(sat), brightness: 0.52)
}

/// "Предпросмотр текста" under the player: a few lines around the sung one.
struct LyricsCard: View {
    let color: Color
    let open: () -> Void
    @EnvironmentObject var player: Player

    var body: some View {
        if let ly = player.lyrics {
            let cur = ly.index(at: player.position * 1000 + 250)
            let from = max(0, min(cur, ly.lines.count - 4))
            Button(action: open) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ly.synced ? "Текст" : "Предпросмотр текста").font(.tv(15, .bold)).foregroundStyle(.white)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(ly.lines[from..<min(from + 4, ly.lines.count)].enumerated()), id: \.offset) { k, l in
                            Text(l.text.isEmpty ? "♪" : l.text)
                                .font(.tv(22, .heavy))
                                .foregroundStyle(from + k == cur ? .white : (from + k < cur ? .white.opacity(0.6) : .black.opacity(0.7)))
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .animation(.easeOut(duration: 0.25), value: cur)
                    Text("Весь текст").font(.tv(13, .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glassOrMaterial(Capsule())
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(color))
            }
            .buttonStyle(ScalePress())
        } else if player.lyricsLoading {
            HStack { ProgressView().tint(.white); Text("Ищу текст…").font(.tv(14)).foregroundStyle(Palette.muted) }
                .frame(maxWidth: .infinity).padding(24)
        }
    }
}

/// The whole text: the sung line lights up and stays in view; tap a line to jump there.
struct LyricsScreen: View {
    let color: Color
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) var dismiss
    @State private var userScrolledAt = Date.distantPast

    var body: some View {
        let ly = player.lyrics
        let cur = ly?.index(at: player.position * 1000 + 250) ?? -1
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down").font(.system(size: 18, weight: .bold))
                        .frame(width: 40, height: 40).glassOrMaterial(Circle())
                }
                Spacer()
                if let t = player.current {
                    VStack(spacing: 1) {
                        Text(t.title).font(.tv(15, .bold)).lineLimit(1)
                        Text(t.artist).font(.tv(12.5)).opacity(0.75).lineLimit(1)
                    }
                }
                Spacer()
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 16, weight: .bold))
                        .frame(width: 40, height: 40).glassOrMaterial(Circle())
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.top, 8)

            if let ly {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(Array(ly.lines.enumerated()), id: \.offset) { i, l in
                                Text(l.text.isEmpty ? "♪" : l.text)
                                    .font(.tv(28, .heavy))
                                    .tracking(-0.3)
                                    .foregroundStyle(i == cur ? .white : (ly.synced && i < cur ? .white.opacity(0.55) : .black.opacity(0.72)))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(i)
                                    .onTapGesture {
                                        if ly.synced { player.seek(to: Double(l.t) / 1000) }
                                    }
                            }
                            Text("Текст: \(ly.provider)").font(.tv(12.5)).foregroundStyle(.white.opacity(0.6)).padding(.top, 20)
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 30)
                        .padding(.bottom, 300)
                        .animation(.easeOut(duration: 0.25), value: cur)
                    }
                    .simultaneousGesture(DragGesture().onChanged { _ in userScrolledAt = Date() })
                    .onChange(of: cur) { i in
                        guard i >= 0, Date().timeIntervalSince(userScrolledAt) > 3 else { return }
                        withAnimation(.easeInOut(duration: 0.45)) { proxy.scrollTo(i, anchor: UnitPoint(x: 0, y: 0.3)) }
                    }
                    .onAppear { if cur >= 0 { proxy.scrollTo(cur, anchor: UnitPoint(x: 0, y: 0.3)) } }
                }
            } else {
                Spacer()
                Text(player.lyricsLoading ? "Ищу текст…" : "Для этого трека текста не нашлось.")
                    .font(.tv(20, .bold)).foregroundStyle(.white.opacity(0.8))
                Spacer()
            }
        }
        .background(color.ignoresSafeArea())
    }
}

extension View {
    /// Liquid Glass on iOS 26+, frosted material before.
    @ViewBuilder func glassOrMaterial<S: Shape>(_ shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
        #endif
    }
}
