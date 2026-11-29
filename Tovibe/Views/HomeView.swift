import SwiftUI

struct LocalHomeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player
    @EnvironmentObject var server: Server
    @Environment(\.accent) var accent

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Доброе утро"
        case 12..<18: return "Добрый день"
        case 18..<23: return "Добрый вечер"
        default: return "Доброй ночи"
        }
    }

    /// The 2×3 grid at the top: likes + playlists played lately.
    private var quick: [QuickItem] {
        var out: [QuickItem] = [.liked]
        for p in store.lib.playlists.prefix(5) { out.append(.playlist(p)) }
        return out
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(greeting).font(.system(size: 26, weight: .bold)).tracking(-0.6)
                    Spacer()
                    NavigationLink { SettingsView() } label: {
                        Image(systemName: "gearshape").font(.system(size: 20)).foregroundStyle(Palette.text)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if !server.online && !server.demo {
                    ErrorBanner(text: "ПК не на связи — играет то, что уже на телефоне").padding(.top, 12)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(quick) { q in
                        NavigationLink { q.destination } label: { QuickTile(item: q) }
                            .buttonStyle(ScalePress())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)

                if !store.recentTracks.isEmpty {
                    SectionTitle(text: "Недавно играли")
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(Array(store.recentTracks.prefix(20).enumerated()), id: \.element.id) { i, t in
                                Button {
                                    player.play(store.recentTracks, at: i, context: "Недавно играли")
                                } label: {
                                    Card(title: t.title, subtitle: t.artist) {
                                        CoverView(source: t.cover ? .track(t.id) : nil, seed: t.album + t.artist)
                                    }
                                }
                                .buttonStyle(ScalePress())
                                .contextMenu { TrackMenu(track: t) }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                if !store.mixes.isEmpty {
                    SectionTitle(text: "Подборки для тебя")
                    shelf(store.mixes)
                }
                if !store.ownPlaylists.isEmpty {
                    SectionTitle(text: "Твои плейлисты")
                    shelf(store.ownPlaylists)
                }
                if store.lib.tracks.isEmpty && !store.loading {
                    Text("Библиотека пустая. Открой Tovibe на ПК — всё, что там есть, появится здесь.")
                        .font(.system(size: 14)).foregroundStyle(Palette.muted)
                        .padding(16)
                }
            }
            .padding(.bottom, 16)
        }
        .refreshable { await store.refresh() }
        .miniPlayerInset()
        .background(
            LinearGradient(colors: [accent.opacity(0.22), .black], startPoint: .top, endPoint: .init(x: 0.5, y: 0.35))
                .ignoresSafeArea()
        )
        .toolbar(.hidden, for: .navigationBar)
    }

    private func shelf(_ list: [Playlist]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(list) { p in
                    NavigationLink {
                        PlaylistView(playlist: p)
                    } label: {
                        Card(title: p.name, subtitle: tracksWord(p.tracks.count)) { PlaylistArt(playlist: p) }
                    }
                    .buttonStyle(ScalePress())
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

enum QuickItem: Identifiable {
    case liked
    case playlist(Playlist)

    var id: String {
        switch self {
        case .liked: return "liked"
        case .playlist(let p): return "p\(p.id)"
        }
    }

    @MainActor @ViewBuilder var destination: some View {
        switch self {
        case .liked: LikedView()
        case .playlist(let p): PlaylistView(playlist: p)
        }
    }
}

struct QuickTile: View {
    let item: QuickItem
    var body: some View {
        HStack(spacing: 10) {
            Group {
                switch item {
                case .liked: LikedArt(corner: 0)
                case .playlist(let p): PlaylistArt(playlist: p, corner: 0)
                }
            }
            .frame(width: 54, height: 54)
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text)
                .lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 4)
        }
        .frame(height: 54)
        .background(Color.white.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private var title: String {
        switch item {
        case .liked: return "Любимые треки"
        case .playlist(let p): return p.name
        }
    }
}
