import SwiftUI

struct SearchView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player
    @EnvironmentObject var server: Server
    @State private var q = Demo.screen == "search" ? "OG Buda" : ""
    @State private var online: SearchOut?
    @State private var searching = false
    @State private var err: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                let local = store.localSearch(q)
                if q.isEmpty {
                    Text("Ищи по своей медиатеке и по всему каталогу. Нашлось — нажми, и трек заиграет.")
                        .font(.tv(14)).foregroundStyle(Palette.muted).padding(16)
                }
                if !local.isEmpty {
                    SectionTitle(text: "В медиатеке")
                    ForEach(Array(local.prefix(8).enumerated()), id: \.element.id) { i, t in
                        TrackRow(track: t) { player.play(Array(local.prefix(30)), at: i, context: "Поиск") }
                    }
                }
                if let o = online {
                    if !o.artists.isEmpty {
                        SectionTitle(text: "Исполнители")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(o.artists.prefix(10)) { a in
                                    NavigationLink { ArtistView(name: a.name, id: a.id) } label: {
                                        VStack(spacing: 8) {
                                            CoverView(source: a.image.map { Covers.Source.web($0) }, seed: a.name, corner: 60)
                                                .frame(width: 112, height: 112)
                                            Text(a.name).font(.tv(13, .semibold)).foregroundStyle(Palette.text).lineLimit(1)
                                        }
                                        .frame(width: 112)
                                    }
                                    .buttonStyle(ScalePress())
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    if !o.tracks.isEmpty {
                        SectionTitle(text: o.catalog ? "Каталог" : "На YouTube Music")
                        ForEach(o.tracks.prefix(20)) { h in
                            HitRow(hit: h, context: "Поиск")
                        }
                    }
                    if !o.albums.isEmpty {
                        SectionTitle(text: "Альбомы")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(o.albums.prefix(12)) { al in
                                    NavigationLink { CatalogAlbumView(id: al.id, name: al.name) } label: {
                                        Card(title: al.name, subtitle: [al.artists.joined(separator: ", "), al.year.map(String.init)].compactMap { $0 }.joined(separator: " · ")) {
                                            CoverView(source: al.cover.map { Covers.Source.web($0) }, seed: al.name)
                                        }
                                    }
                                    .buttonStyle(ScalePress())
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                if searching {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding(24)
                }
                if let err {
                    ErrorBanner(text: err).padding(.top, 12)
                }
            }
            .padding(.bottom, 12)
        }
        .scrollDismissesKeyboard(.immediately)
        .miniPlayerInset()
        .navigationTitle("Поиск")
        .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Что хочешь послушать?")
        .task(id: q) {
            let text = q.trimmingCharacters(in: .whitespaces)
            guard text.count >= 2, !server.demo else { online = nil; err = nil; return }
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            searching = true
            defer { searching = false }
            do {
                let r: SearchOut = try await Server.shared.get("api/search", query: [URLQueryItem(name: "q", value: text)])
                guard !Task.isCancelled else { return }
                online = r
                err = nil
            } catch {
                if !Task.isCancelled { err = error.localizedDescription }
            }
        }
    }
}

/// A catalog track: plays at once (the PC finds the audio and streams it).
struct HitRow: View {
    let hit: Hit
    let context: String
    var siblings: [Hit] = []
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player
    @Environment(\.accent) var accent
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        let known = hit.local ?? store.resolved[hit.id]
        let isCurrent = known != nil && player.current?.id == known
        Button {
            if isCurrent { player.toggle() } else { Task { await play() } }
        } label: {
            HStack(spacing: 12) {
                CoverView(source: hit.cover_url.map { Covers.Source.web($0) }, seed: (hit.album ?? "") + hit.artistLine)
                    .frame(width: 48, height: 48)
                    .nowPlaying(isCurrent, on: player.playing)
                VStack(alignment: .leading, spacing: 3) {
                    Text(hit.title).font(.tv(16, isCurrent ? .bold : .medium)).foregroundStyle(isCurrent ? accent : Palette.text).lineLimit(1)
                    HStack(spacing: 5) {
                        if hit.explicit == true {
                            Text("E").font(.tv(9, .heavy)).foregroundStyle(.black)
                                .frame(width: 14, height: 14).background(RoundedRectangle(cornerRadius: 2).fill(Palette.muted))
                        }
                        if hit.kept {
                            Image(systemName: "arrow.down.circle.fill").font(.system(size: 11)).foregroundStyle(accent)
                        }
                        if let from = hit.from {
                            Text(from).font(.tv(10, .semibold)).foregroundStyle(Palette.text).fixedSize()
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.14)))
                        }
                        Text(hit.artistLine).font(.tv(13.5)).foregroundStyle(failed ? .red : Palette.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if busy {
                    ProgressView()
                } else {
                    if isCurrent {
                        Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(accent)
                    }
                    Text(fmtTime(Double(hit.duration_ms) / 1000)).font(.tv(13)).monospacedDigit().foregroundStyle(Palette.dim)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(isCurrent ? Color.white.opacity(0.09) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
        .disabled(busy)
    }

    private func play() async {
        busy = true
        failed = false
        defer { busy = false }
        do {
            let ts = try await store.resolve([hit])
            guard let t = ts.first else { failed = true; return }
            player.play([t], context: context)
            // the rest of the list follows in the background
            let rest = siblings.drop { $0.id != hit.id }.dropFirst().prefix(10)
            if !rest.isEmpty, let more = try? await store.resolve(Array(rest)) {
                for m in more { player.addToQueue(m) }
            }
        } catch {
            failed = true
            store.error = error.localizedDescription
        }
    }
}

struct ArtistView: View {
    let name: String
    var id: String? = nil
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player
    @State private var page: ArtistPage?
    @State private var err: String?

    private var localTracks: [Track] {
        store.lib.tracks.filter { $0.kept && $0.artist.components(separatedBy: ", ").contains(name) }
            .sorted { $0.plays > $1.plays }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    CoverView(source: (page?.header ?? page?.image).map { Covers.Source.web($0) }, seed: name, corner: 0)
                        .frame(height: 300)
                        .clipped()
                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(page?.name ?? name).font(.tv(40, .heavy)).tracking(-1).lineLimit(2).minimumScaleFactor(0.6)
                        if let l = page?.listeners, l > 0 {
                            Text("\(l.formatted()) слушателей в месяц").font(.tv(13)).foregroundStyle(Palette.muted)
                        }
                    }
                    .padding(16)
                }
                .frame(height: 300)

                if let p = page, !p.top_hits.isEmpty {
                    SectionTitle(text: "Популярные треки")
                    ForEach(p.top_hits.prefix(10)) { h in
                        HitRow(hit: h, context: p.name, siblings: Array(p.top_hits.prefix(10)))
                    }
                }
                if !localTracks.isEmpty {
                    SectionTitle(text: "В медиатеке · \(localTracks.count)")
                    ForEach(Array(localTracks.prefix(15).enumerated()), id: \.element.id) { i, t in
                        TrackRow(track: t) { player.play(localTracks, at: i, context: name) }
                    }
                }
                if let p = page {
                    albumShelf("Альбомы", p.albums)
                    albumShelf("Синглы и EP", p.singles)
                    if !p.related.isEmpty {
                        SectionTitle(text: "Похожие исполнители")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(p.related.prefix(12)) { a in
                                    NavigationLink { ArtistView(name: a.name, id: a.id) } label: {
                                        VStack(spacing: 8) {
                                            CoverView(source: a.image.map { Covers.Source.web($0) }, seed: a.name, corner: 56)
                                                .frame(width: 112, height: 112)
                                            Text(a.name).font(.tv(13, .semibold)).foregroundStyle(Palette.text).lineLimit(1)
                                        }
                                        .frame(width: 112)
                                    }
                                    .buttonStyle(ScalePress())
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                if let err {
                    ErrorBanner(text: err).padding(.top, 16)
                }
            }
            .padding(.bottom, 12)
        }
        .ignoresSafeArea(edges: .top)
        .miniPlayerInset()
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard page == nil, !Server.shared.demo else { return }
            do {
                var q = [URLQueryItem]()
                if let id { q.append(URLQueryItem(name: "id", value: id)) } else { q.append(URLQueryItem(name: "name", value: name)) }
                page = try await Server.shared.get("api/artist", query: q)
            } catch {
                err = error.localizedDescription
            }
        }
    }

    @ViewBuilder private func albumShelf(_ title: String, _ list: [AlbumHit]) -> some View {
        if !list.isEmpty {
            SectionTitle(text: title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(list.prefix(20)) { al in
                        NavigationLink { CatalogAlbumView(id: al.id, name: al.name) } label: {
                            Card(title: al.name, subtitle: [al.year.map(String.init), al.id.hasPrefix("sc-") ? "SoundCloud" : nil].compactMap { $0 }.joined(separator: " · ")) {
                                CoverView(source: al.cover.map { Covers.Source.web($0) }, seed: al.name)
                            }
                        }
                        .buttonStyle(ScalePress())
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

struct CatalogAlbumView: View {
    let id: String
    let name: String
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player
    @State private var page: AlbumPage?
    @State private var err: String?
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                CoverView(source: page?.cover.map { Covers.Source.web($0) }, seed: name, corner: 6)
                    .frame(width: 230, height: 230)
                    .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
                    .padding(.top, 8)
                VStack(alignment: .leading, spacing: 6) {
                    Text(page?.name ?? name).font(.tv(24, .bold)).lineLimit(2)
                    if let p = page {
                        Text("\(p.tracks.first?.artistLine ?? "") · \(tracksWord(p.tracks.count))").font(.tv(13)).foregroundStyle(Palette.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                if let p = page {
                    HStack {
                        Spacer()
                        if busy { ProgressView().padding(.trailing, 12) }
                        PlayButton(playing: false) { Task { await playAll(p) } }
                    }
                    .padding(.horizontal, 16)
                    LazyVStack(spacing: 0) {
                        ForEach(p.tracks) { h in HitRow(hit: h, context: p.name, siblings: p.tracks) }
                    }
                }
                if let err { ErrorBanner(text: err).padding(.top, 12) }
            }
            .padding(.bottom, 12)
        }
        .miniPlayerInset()
        .background(LinearGradient(colors: [Color(hex: 0x2b2b3a), .black], startPoint: .top, endPoint: .init(x: 0.5, y: 0.45)).ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard page == nil, !Server.shared.demo else { return }
            do { page = try await Server.shared.get("api/album/\(id)") } catch { err = error.localizedDescription }
        }
    }

    private func playAll(_ p: AlbumPage) async {
        busy = true
        defer { busy = false }
        do {
            guard let first = p.tracks.first else { return }
            let t = try await store.resolve([first])
            player.play(t, context: p.name)
            if let more = try? await store.resolve(Array(p.tracks.dropFirst())) {
                for m in more { player.addToQueue(m) }
            }
        } catch {
            err = error.localizedDescription
        }
    }
}
