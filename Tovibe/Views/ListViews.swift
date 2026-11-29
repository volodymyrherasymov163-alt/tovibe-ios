import SwiftUI

/// A list of tracks with a big header: playlists, likes, albums, all tracks.
struct TrackListScreen<Art: View>: View {
    let title: String
    let subtitle: String
    let tracks: [Track]
    var numbered = false
    @ViewBuilder let art: () -> Art
    @EnvironmentObject var player: Player
    @Environment(\.accent) var accent
    @State private var filter = ""

    private var shown: [Track] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return tracks }
        return tracks.filter { $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q) }
    }

    private var isThisPlaying: Bool {
        player.playing && player.context == title
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                art()
                    .frame(width: 230, height: 230)
                    .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
                    .padding(.top, 8)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 24, weight: .bold)).tracking(-0.5).lineLimit(2)
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 18)

                HStack(spacing: 18) {
                    Button {
                        player.play(tracks, at: 0, context: title, shuffled: true)
                    } label: {
                        Image(systemName: "shuffle").font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(player.shuffle && player.context == title ? accent : Palette.muted)
                    }
                    Spacer()
                    PlayButton(playing: isThisPlaying) {
                        if player.context == title, player.current != nil {
                            player.toggle()
                        } else {
                            player.play(tracks, at: 0, context: title)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if tracks.count > 15 {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(Palette.dim)
                        TextField("Найти здесь", text: $filter).textInputAutocapitalization(.never)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Palette.raise))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }

                LazyVStack(spacing: 0) {
                    let list = shown
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                        TrackRow(track: t, showCover: !numbered, number: numbered ? i + 1 : nil) {
                            player.play(list, at: i, context: title)
                        }
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .miniPlayerInset()
        .background(
            LinearGradient(colors: [Color(hex: 0x3a2b58), .black], startPoint: .top, endPoint: .init(x: 0.5, y: 0.45))
                .ignoresSafeArea()
        )
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PlaylistView: View {
    let playlist: Playlist
    @EnvironmentObject var store: Store

    var body: some View {
        let live = store.lib.playlists.first { $0.id == playlist.id } ?? playlist
        let tracks = store.tracks(live.tracks)
        TrackListScreen(title: live.name, subtitle: "\(tracksWord(tracks.count)) · \(fmtTotal(tracks.reduce(0) { $0 + $1.duration }))", tracks: tracks) {
            PlaylistArt(playlist: live, corner: 6)
        }
    }
}

struct LikedView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let tracks = store.likedTracks
        TrackListScreen(title: "Любимые треки", subtitle: tracksWord(tracks.count), tracks: tracks) {
            LikedArt(corner: 6)
        }
    }
}

struct AllTracksView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let tracks = store.keptTracks
        TrackListScreen(title: "Все треки", subtitle: tracksWord(tracks.count), tracks: tracks) {
            RoundedRectangle(cornerRadius: 6).fill(seedGradient("all"))
                .overlay(Image(systemName: "music.note.list").font(.system(size: 64, weight: .semibold)).foregroundStyle(.white.opacity(0.85)))
        }
    }
}

struct AlbumView: View {
    let album: Store.Album
    var body: some View {
        let first = album.tracks.first
        TrackListScreen(title: album.name, subtitle: "\(album.artist) · \(tracksWord(album.tracks.count))", tracks: album.tracks, numbered: true) {
            CoverView(source: first.flatMap { $0.cover ? Covers.Source.track($0.id) : nil }, seed: album.name + album.artist, corner: 6)
        }
    }
}

struct LocalLibraryView: View {
    @EnvironmentObject var store: Store
    @State private var mode = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Медиатека").font(.system(size: 26, weight: .bold)).tracking(-0.6)
                    .padding(.horizontal, 16).padding(.top, 8)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("Плейлисты", 0)
                        chip("Исполнители", 1)
                        chip("Альбомы", 2)
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.vertical, 12)

                LazyVStack(spacing: 0) {
                    switch mode {
                    case 1:
                        ForEach(store.artists) { a in
                            NavigationLink { ArtistView(name: a.name) } label: {
                                row(title: a.name, sub: "Исполнитель · \(tracksWord(a.tracks.count))", round: true) {
                                    CoverView(source: a.tracks.first(where: \.cover).map { Covers.Source.track($0.id) }, seed: a.name)
                                }
                            }
                            .buttonStyle(RowPress())
                        }
                    case 2:
                        ForEach(store.albums) { al in
                            NavigationLink { AlbumView(album: al) } label: {
                                row(title: al.name, sub: "Альбом · \(al.artist)", round: false) {
                                    CoverView(source: al.tracks.first(where: \.cover).map { Covers.Source.track($0.id) }, seed: al.name)
                                }
                            }
                            .buttonStyle(RowPress())
                        }
                    default:
                        NavigationLink { LikedView() } label: {
                            row(title: "Любимые треки", sub: "Плейлист · \(tracksWord(store.lib.liked.count))", round: false) { LikedArt() }
                        }
                        .buttonStyle(RowPress())
                        NavigationLink { AllTracksView() } label: {
                            row(title: "Все треки", sub: tracksWord(store.keptTracks.count), round: false) {
                                RoundedRectangle(cornerRadius: 4).fill(seedGradient("all"))
                                    .overlay(Image(systemName: "music.note.list").foregroundStyle(.white))
                            }
                        }
                        .buttonStyle(RowPress())
                        ForEach(store.lib.playlists) { p in
                            NavigationLink { PlaylistView(playlist: p) } label: {
                                row(title: p.name, sub: "Плейлист · \(tracksWord(p.tracks.count))", round: false) { PlaylistArt(playlist: p) }
                            }
                            .buttonStyle(RowPress())
                        }
                    }
                }
            }
        }
        .refreshable { await store.refresh() }
        .miniPlayerInset()
        .toolbar(.hidden, for: .navigationBar)
    }

    private func chip(_ t: String, _ m: Int) -> some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { mode = m } } label: {
            Text(t).font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(mode == m ? .black : Palette.text)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(mode == m ? Palette.text : Palette.hover))
        }
    }

    private func row<A: View>(title: String, sub: String, round: Bool, @ViewBuilder art: () -> A) -> some View {
        HStack(spacing: 12) {
            art().frame(width: 60, height: 60).clipShape(RoundedRectangle(cornerRadius: round ? 30 : 4, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.text).lineLimit(1)
                Text(sub).font(.system(size: 13)).foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
