import Foundation

/// Made-up library for simulator screenshots (launch with `-demo 1 -screen now`).
enum Demo {
    static let screen = UserDefaults.standard.string(forKey: "screen") ?? ""

    static let library: Library = {
        let rows: [(String, String, String, Double)] = [
            ("Вечно в дороге", "OG Buda", "Опг сити", 182),
            ("Ночной город", "Платина", "Sport Car", 164),
            ("Холодный свет", "Heronwater", "Sunset", 201),
            ("Не звони", "Toxi$", "Pink Paradise", 147),
            ("Пыль", "GONE.Fludd", "Voodoo Child", 175),
            ("Север", "jtim", "Север", 192),
            ("Сигналы", "Noggano", "Первый холостой", 210),
            ("Неон", "Mayot", "Ghetto Garden", 158),
            ("Километры", "OG Buda", "Опг сити", 171),
            ("Тихо", "Heronwater", "Sunset", 186),
            ("Волны", "Платина", "Sport Car", 199),
            ("Утро", "jtim", "Север", 177),
        ]
        let tracks = rows.enumerated().map { i, r in
            Track(id: Int64(i + 1), title: r.0, artist: r.1, album: r.2, duration: r.3, kept: true, cover: false,
                  loudness: -9, added_at: Int64(1_700_000_000 + i * 1000), plays: Int64(20 - i))
        }
        let ids = tracks.map(\.id)
        return Library(
            tracks: tracks,
            liked: Array(ids.prefix(9)),
            playlists: [
                Playlist(id: 1, name: "Микс дня 1", tracks: Array(ids.shuffled().prefix(8)), cover: false, created_at: 1),
                Playlist(id: 2, name: "Открытия недели", tracks: Array(ids.reversed()), cover: false, created_at: 2),
                Playlist(id: 3, name: "Радар новинок", tracks: Array(ids.prefix(6)), cover: false, created_at: 3),
                Playlist(id: 4, name: "В машину", tracks: Array(ids.suffix(7)), cover: false, created_at: 4),
                Playlist(id: 5, name: "Ночь", tracks: Array(ids.prefix(5)), cover: false, created_at: 5),
                Playlist(id: 6, name: "Зал", tracks: ids, cover: false, created_at: 6),
            ],
            recent: Array(ids.prefix(8))
        )
    }()

    static func item(_ kind: String, _ id: String, _ name: String, _ sub: String, pinned: Bool = false, local: Int64? = nil) -> LibItem {
        LibItem(kind: kind, id: id, name: name, subtitle: sub, image: nil, color: nil, pinned: pinned, count: nil, local: local)
    }

    static let account: [LibItem] = [
        item("playlist", "p1", "мой список", "Плейлист • XOMYK", pinned: true, local: 6),
        item("artist", "a1", "zhanulka", "Исполнитель"),
        item("artist", "a2", "Nikow", "Исполнитель"),
        item("liked", "liked", "Любимые треки", "Плейлист • 164"),
        item("playlist", "p2", "2 трека", "Плейлист • XOMYK"),
        item("playlist", "p3", "Мои", "Плейлист • XOMYK", local: 5),
        item("album", "al1", "POX VAWË 0.5", "Альбом • OG Buda"),
        item("playlist", "p4", "Па приколу", "Плейлист • XOMYK"),
        item("album", "al2", "Скучаю, Но Работаю", "Альбом • OG Buda"),
        item("album", "al3", "SZN", "Альбом • OG Buda"),
    ]

    static let home: [HomeSection] = [
        HomeSection(kind: "grid", title: "", header: nil, items: Array(account.prefix(8))),
        HomeSection(kind: "spotlight", title: "Basta", header: item("artist", "a3", "Basta", "Исполнитель"),
                    items: [item("album", "al4", "По краю", "Сингл • MONA, Basta")]),
        HomeSection(kind: "shelf", title: "Специально для XOMYK", header: nil,
                    items: (1...6).map { item("playlist", "m\($0)", "Микс дня \($0)", "Плейлист") }),
        HomeSection(kind: "shelf", title: "Слушать снова", header: nil, items: Array(account.suffix(4))),
    ]

    static let lyrics = Lyrics(synced: true, lines: (0..<24).map { i in
        LyricLine(t: UInt64(i * 4000), text: ["Ночной город шепчет мне", "Огни уходят в небо", "Я снова не один", "Кто-то ждёт меня там", "Где кончается дорога"][i % 5])
    }, provider: "Musixmatch")

    @MainActor static func prepare() {
        if ["now", "home", "library", "search", "playlist", "settings", "lyrics", "eq"].contains(screen) {
            Player.shared.demo(Array(library.tracks.prefix(9)), index: 0, at: 64)
        }
    }
}
