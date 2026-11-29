import SwiftUI

/// Picture of a library item (round for artists).
struct ItemArt: View {
    let item: LibItem
    var corner: CGFloat = 4

    var body: some View {
        Group {
            if item.kind == "liked" {
                LikedArt(corner: corner)
            } else {
                CoverView(source: item.image.map { Covers.Source.web($0) }, seed: item.name, corner: item.isArtist ? 999 : corner)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Where tapping a library item leads.
struct ItemDestination: View {
    let item: LibItem
    @EnvironmentObject var store: Store

    var body: some View {
        switch item.kind {
        case "liked":
            LikedView()
        case "artist":
            ArtistView(name: item.name, id: item.id)
        case "album":
            CatalogAlbumView(id: item.id, name: item.name)
        default:
            if let lid = item.local, let p = store.playlist(lid) {
                PlaylistView(playlist: p)
            } else {
                SpPlaylistView(item: item)
            }
        }
    }
}

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var server: Server
    @Environment(\.accent) var accent

    var body: some View {
        if store.home.isEmpty {
            LocalHomeView()
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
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

                    ForEach(Array(store.home.enumerated()), id: \.offset) { _, sec in
                        switch sec.kind {
                        case "grid": grid(sec.items)
                        case "spotlight": spotlight(sec)
                        default: shelf(sec)
                        }
                    }

                    if !store.mixes.isEmpty {
                        SectionTitle(text: "Сохранено в Tovibe")
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 14) {
                                ForEach(store.mixes) { p in
                                    NavigationLink { PlaylistView(playlist: p) } label: {
                                        Card(title: p.name, subtitle: tracksWord(p.tracks.count)) { PlaylistArt(playlist: p) }
                                    }
                                    .buttonStyle(ScalePress())
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            .refreshable { await store.refresh() }
            .miniPlayerInset()
            .background(
                LinearGradient(colors: [accent.opacity(0.16), .black], startPoint: .top, endPoint: .init(x: 0.5, y: 0.3)).ignoresSafeArea()
            )
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Доброе утро"
        case 12..<18: return "Добрый день"
        case 18..<23: return "Добрый вечер"
        default: return "Доброй ночи"
        }
    }

    private func grid(_ items: [LibItem]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(items.prefix(8)) { it in
                NavigationLink { ItemDestination(item: it) } label: {
                    HStack(spacing: 10) {
                        ItemArt(item: it, corner: 0).frame(width: 54, height: 54)
                        Text(it.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text)
                            .lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                    }
                    .frame(height: 54)
                    .background(Color.white.opacity(0.09))
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(ScalePress())
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }

    @ViewBuilder private func spotlight(_ sec: HomeSection) -> some View {
        if let it = sec.items.first {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    if let h = sec.header {
                        ItemArt(item: h).frame(width: 48, height: 48)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Новый релиз").font(.system(size: 13)).foregroundStyle(Palette.muted)
                        Text(sec.title).font(.system(size: 22, weight: .bold))
                    }
                }
                NavigationLink { ItemDestination(item: it) } label: {
                    HStack(spacing: 0) {
                        ItemArt(item: it, corner: 0).frame(width: 140, height: 140)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(it.subtitle.components(separatedBy: " • ").first ?? "").font(.system(size: 13)).foregroundStyle(Palette.muted)
                            Text(it.name).font(.system(size: 17, weight: .bold)).foregroundStyle(Palette.text).lineLimit(2).multilineTextAlignment(.leading)
                            Text(it.subtitle.components(separatedBy: " • ").dropFirst().joined()).font(.system(size: 13.5)).foregroundStyle(Palette.muted).lineLimit(1)
                            Spacer()
                            HStack {
                                Spacer()
                                Image(systemName: "play.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
                                    .frame(width: 38, height: 38).background(Circle().fill(.white))
                            }
                        }
                        .padding(12)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 140)
                    .background(it.color.flatMap(Color.init(hexString:)) ?? Palette.raise)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(ScalePress())
            }
            .padding(.horizontal, 16)
            .padding(.top, 26)
        }
    }

    private func shelf(_ sec: HomeSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(text: sec.title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(sec.items) { it in
                        NavigationLink { ItemDestination(item: it) } label: {
                            Card(title: it.name, subtitle: it.isArtist ? "Исполнитель" : it.subtitle) { ItemArt(item: it) }
                        }
                        .buttonStyle(ScalePress())
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

extension Color {
    /// "#183040" → color
    init?(hexString: String) {
        let h = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(hex: v)
    }
}

// MARK: - Library

struct LibraryView: View {
    @EnvironmentObject var store: Store
    @Environment(\.accent) var accent
    @State private var filter = ""
    @State private var sort = 0

    private var items: [LibItem] {
        let list = filter.isEmpty ? store.account : store.account.filter { $0.kind == filter || (filter == "playlist" && $0.kind == "liked") }
        switch sort {
        case 1: return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        default: return list
        }
    }

    var body: some View {
        if store.account.isEmpty {
            LocalLibraryView()
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("Медиатека").font(.system(size: 26, weight: .bold)).tracking(-0.6)
                        .padding(.horizontal, 16).padding(.top, 8)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            if !filter.isEmpty {
                                Button { withAnimation(.easeOut(duration: 0.15)) { filter = "" } } label: {
                                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.text)
                                        .frame(width: 32, height: 32).background(Circle().fill(Palette.hover))
                                }
                            }
                            chip("Плейлисты", "playlist")
                            chip("Альбомы", "album")
                            chip("Исполнители", "artist")
                        }
                        .padding(.horizontal, 16)
                    }
                    .padding(.vertical, 12)

                    Button { sort = sort == 0 ? 1 : 0 } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.arrow.down").font(.system(size: 12, weight: .semibold))
                            Text(sort == 0 ? "Недавние" : "По алфавиту").font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(Palette.text)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)

                    ForEach(items, id: \.uid) { it in
                        NavigationLink { ItemDestination(item: it) } label: { row(it) }
                            .buttonStyle(RowPress())
                    }
                    if filter.isEmpty || filter == "playlist" {
                        let extra = store.extraPlaylists
                        if !extra.isEmpty {
                            SectionTitle(text: "Сохранено в Tovibe")
                            ForEach(extra) { p in
                                NavigationLink { PlaylistView(playlist: p) } label: {
                                    HStack(spacing: 12) {
                                        PlaylistArt(playlist: p).frame(width: 64, height: 64)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(p.name).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.text).lineLimit(1)
                                            Text("Плейлист • \(tracksWord(p.tracks.count))").font(.system(size: 13)).foregroundStyle(Palette.muted).lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 16).padding(.vertical, 6).contentShape(Rectangle())
                                }
                                .buttonStyle(RowPress())
                            }
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            .refreshable { await store.refresh() }
            .miniPlayerInset()
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func chip(_ t: String, _ k: String) -> some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { filter = filter == k ? "" : k } } label: {
            Text(t).font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(filter == k ? .black : Palette.text)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(filter == k ? accent : Palette.hover))
        }
    }

    private func row(_ it: LibItem) -> some View {
        HStack(spacing: 12) {
            ItemArt(item: it).frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(it.name).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.text).lineLimit(1)
                HStack(spacing: 4) {
                    if it.pinned {
                        Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(accent).rotationEffect(.degrees(45))
                    }
                    if it.local != nil || it.kind == "liked" {
                        Image(systemName: "arrow.down.circle.fill").font(.system(size: 11)).foregroundStyle(accent)
                    }
                    Text(it.subtitle).font(.system(size: 13)).foregroundStyle(Palette.muted).lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

// MARK: - A playlist from the account that isn't in Tovibe yet

struct SpPlaylistView: View {
    let item: LibItem
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player
    @State private var hits: [Hit] = []
    @State private var loading = true
    @State private var err: String?
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ItemArt(item: item, corner: 6)
                    .frame(width: 230, height: 230)
                    .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
                    .padding(.top, 8)
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.name).font(.system(size: 24, weight: .bold)).tracking(-0.5).lineLimit(2)
                    Text(loading ? item.subtitle : "\(item.subtitle) · \(tracksWord(hits.count))").font(.system(size: 13)).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                if !hits.isEmpty {
                    HStack {
                        Spacer()
                        if busy { ProgressView().padding(.trailing, 12) }
                        PlayButton(playing: false) { Task { await playAll() } }
                    }
                    .padding(.horizontal, 16)
                }
                if loading { ProgressView().padding(30) }
                LazyVStack(spacing: 0) {
                    ForEach(hits) { h in HitRow(hit: h, context: item.name, siblings: hits) }
                }
                if let err { ErrorBanner(text: err).padding(.top, 12) }
            }
            .padding(.bottom, 12)
        }
        .miniPlayerInset()
        .background(
            LinearGradient(colors: [(item.color.flatMap(Color.init(hexString:)) ?? Color(hex: 0x2b2b3a)), .black], startPoint: .top, endPoint: .init(x: 0.5, y: 0.45))
                .ignoresSafeArea()
        )
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard hits.isEmpty else { return }
            defer { loading = false }
            do {
                let p: SpPlaylist = try await Server.shared.get("api/sp/playlist/\(item.id)")
                hits = p.tracks
            } catch {
                err = error.localizedDescription
            }
        }
    }

    private func playAll() async {
        busy = true
        defer { busy = false }
        do {
            guard let first = hits.first else { return }
            let t = try await store.resolve([first])
            player.play(t, context: item.name)
            // the rest in chunks, so music starts at once
            var rest = Array(hits.dropFirst())
            while !rest.isEmpty {
                let chunk = Array(rest.prefix(10))
                rest.removeFirst(chunk.count)
                if let more = try? await store.resolve(chunk) {
                    for m in more { player.addToQueue(m) }
                }
            }
        } catch {
            err = error.localizedDescription
        }
    }
}
