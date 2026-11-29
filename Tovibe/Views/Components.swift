import SwiftUI

/// One track in a list: cover, title (accent when playing), artist, length.
struct TrackRow: View {
    let track: Track
    var showCover = true
    var number: Int? = nil
    let onTap: () -> Void
    @EnvironmentObject var player: Player
    @EnvironmentObject var store: Store
    @Environment(\.accent) var accent

    var body: some View {
        let isCurrent = player.current?.id == track.id
        Button(action: onTap) {
            HStack(spacing: 12) {
                if let number {
                    Text("\(number)").font(.tv(15, .medium)).monospacedDigit()
                        .foregroundStyle(isCurrent ? accent : Palette.muted).frame(width: 26)
                }
                if showCover {
                    CoverView(source: track.cover ? .track(track.id) : nil, seed: track.album + track.artist)
                        .frame(width: 48, height: 48)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title).font(.tv(16, .medium))
                        .foregroundStyle(isCurrent ? accent : Palette.text).lineLimit(1)
                    HStack(spacing: 5) {
                        if store.isLiked(track) {
                            Image(systemName: "heart.fill").font(.system(size: 10)).foregroundStyle(accent)
                        }
                        Text(track.artist).font(.tv(13.5)).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if isCurrent && player.playing {
                    Image(systemName: "waveform").font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                        .symbolEffectIfAvailable()
                }
                Text(fmtTime(track.duration)).font(.tv(13)).monospacedDigit().foregroundStyle(Palette.dim)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
        .contextMenu { TrackMenu(track: track) }
    }
}

struct TrackMenu: View {
    let track: Track
    @EnvironmentObject var player: Player
    @EnvironmentObject var store: Store

    var body: some View {
        Button { store.toggleLike(track) } label: {
            store.isLiked(track) ? Label("Убрать из любимых", systemImage: "heart.slash") : Label("В любимые", systemImage: "heart")
        }
        Button { player.playNext(track) } label: { Label("Играть следующим", systemImage: "text.insert") }
        Button { player.addToQueue(track) } label: { Label("В очередь", systemImage: "text.append") }
    }
}

extension View {
    @ViewBuilder func symbolEffectIfAvailable() -> some View {
        if #available(iOS 17.0, *) {
            self.symbolEffect(.variableColor.iterative, options: .repeating)
        } else {
            self
        }
    }
}

struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Palette.hover : Color.clear)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct ScalePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Section title like on the PC.
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.tv(22, .bold)).tracking(-0.4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 22)
            .padding(.bottom, 10)
    }
}

/// Square card for horizontal shelves.
struct Card<Art: View>: View {
    let title: String
    let subtitle: String
    var size: CGFloat = 148
    @ViewBuilder let art: () -> Art

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            art().frame(width: size, height: size)
                .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
            Text(title).font(.tv(14, .semibold)).foregroundStyle(Palette.text).lineLimit(1)
            Text(subtitle).font(.tv(12.5)).foregroundStyle(Palette.muted).lineLimit(2)
        }
        .frame(width: size, alignment: .leading)
    }
}

/// The bar above the tabs: what's playing, tap to open.
struct MiniPlayer: View {
    var glass = false
    let open: () -> Void
    @EnvironmentObject var player: Player
    @EnvironmentObject var store: Store
    @Environment(\.accent) var accent

    var body: some View {
        if let t = player.current {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    CoverView(source: t.cover ? .track(t.id) : nil, seed: t.album + t.artist)
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(.tv(14, .semibold)).lineLimit(1)
                        Text(player.buffering ? "Загружаю с ПК…" : t.artist).font(.tv(12.5)).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Button { store.toggleLike(t) } label: {
                        Image(systemName: store.isLiked(t) ? "heart.fill" : "heart")
                            .font(.tv(20)).foregroundStyle(store.isLiked(t) ? accent : Palette.text)
                            .frame(width: 40, height: 40)
                    }
                    Button { player.toggle() } label: {
                        ZStack {
                            if player.buffering {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 22))
                            }
                        }
                        .foregroundStyle(Palette.text)
                        .frame(width: 40, height: 40)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.2))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white).frame(width: g.size.width * CGFloat(t.duration > 0 ? player.position / t.duration : 0))
                        }
                }
                .frame(height: 2)
                .padding(.horizontal, 8)
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(glass ? Color.clear : Color(hex: 0x2a2236))
                    .shadow(color: .black.opacity(glass ? 0 : 0.5), radius: 12, y: 4)
            )
            .clipShape(RoundedRectangle(cornerRadius: glass ? 30 : 8, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
        }
    }
}

/// Big round play button.
struct PlayButton: View {
    var size: CGFloat = 52
    let playing: Bool
    let action: () -> Void
    @Environment(\.accent) var accent

    var body: some View {
        Button(action: action) {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.tv(size * 0.42, .bold))
                .foregroundStyle(.black)
                .offset(x: playing ? 0 : size * 0.03)
                .frame(width: size, height: size)
                .background(Circle().fill(accent))
        }
        .buttonStyle(ScalePress())
    }
}

struct ErrorBanner: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
            Text(text).font(.tv(13)).lineLimit(2)
        }
        .foregroundStyle(Palette.text)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x3a1f24)))
        .padding(.horizontal, 16)
    }
}
