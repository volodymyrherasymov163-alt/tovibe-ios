import Foundation

/// A track in the library on the PC (kept or streamed).
struct Track: Codable, Identifiable, Hashable {
    let id: Int64
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var kept: Bool
    var cover: Bool
    var loudness: Double?
    var added_at: Int64
    var plays: Int64
    /// Changes when the PC replaced the audio (censored or fake → the real one).
    var rev: String? = nil
    /// How the audio compared with other uploads: fixed, replaced, censored, same, unknown.
    var check: String? = nil

    /// "OG Buda, Toxi$" → "OG Buda"
    var primaryArtist: String {
        artist.components(separatedBy: ", ").first ?? artist
    }
}

struct Playlist: Codable, Identifiable, Hashable {
    let id: Int64
    var name: String
    var tracks: [Int64]
    var cover: Bool
    var created_at: Int64

    /// Generated for the listener (mixes, weekly picks).
    var isMix: Bool {
        let n = name
        return n.hasPrefix("Микс") || n.hasPrefix("Открытия") || n.hasPrefix("Радар") || n.hasPrefix("Топ месяца")
            || n.hasPrefix("На повторе") || n.hasPrefix("Радио")
    }
}

struct Library: Codable {
    var tracks: [Track]
    var liked: [Int64]
    var playlists: [Playlist]
    var recent: [Int64]

    static let empty = Library(tracks: [], liked: [], playlists: [], recent: [])
}

struct Hello: Codable {
    let name: String
    let pc: String
    let tracks: Int
    let spotify: Bool
    var urls: [String]?
    /// whose account this phone is in (the PC owner's or a friend's)
    var user: String?
    var owner: Bool?
}

/// This phone's account on the PC: its Spotify / SoundCloud and how bringing them over goes.
struct MeInfo: Codable {
    let name: String
    let owner: Bool
    let spotify: String?
    let soundcloud: String?
    let job: ImportInfo

    enum CodingKeys: String, CodingKey {
        case name, owner, spotify, soundcloud
        case job = "import"
    }
}

struct ImportInfo: Codable {
    let running: Bool
    let finished: Bool
    let phase: String
    let tracks: Int
    let playlists: Int
    let saved: Int
    let to_save: Int
    let errors: [String]
}

/// A catalog track (what Spotify knows), as the PC sends it back.
struct SpTrack: Codable, Hashable {
    let id: String
    let title: String
    let artists: [String]
    let duration_ms: UInt64
    let album: String?
    let cover_url: String?
    var explicit: Bool?
}

/// Catalog search hit: the track + whether the library has it.
struct Hit: Codable, Hashable, Identifiable {
    let id: String
    let title: String
    let artists: [String]
    let duration_ms: UInt64
    let album: String?
    let cover_url: String?
    var explicit: Bool?
    var local: Int64?
    var kept: Bool

    var sp: SpTrack {
        SpTrack(id: id, title: title, artists: artists, duration_ms: duration_ms, album: album, cover_url: cover_url, explicit: explicit)
    }
    var artistLine: String { artists.joined(separator: ", ") }
    /// Where it was found, if not in the Spotify catalog.
    var from: String? { id.hasPrefix("sc:") ? "SoundCloud" : id.hasPrefix("yt:") ? "YouTube" : nil }
}

struct AlbumHit: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let artists: [String]
    let cover: String?
    let year: Int?
}

struct ArtistHit: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let image: String?
}

struct SearchOut: Codable {
    var tracks: [Hit]
    var albums: [AlbumHit]
    var artists: [ArtistHit]
    var catalog: Bool
}

struct ArtistPage: Codable {
    let id: String
    let name: String
    let image: String?
    let header: String?
    let listeners: UInt64?
    let albums: [AlbumHit]
    let singles: [AlbumHit]
    let related: [ArtistHit]
    let top_hits: [Hit]
}

struct AlbumPage: Codable {
    let id: String
    let name: String
    let cover: String?
    let tracks: [Hit]
}

struct EqFilter: Codable, Hashable {
    let kind: String
    let freq: Double
    let gain_db: Double
    let q: Double
}

struct DspConfig: Codable, Hashable {
    let enabled: Bool
    let preamp_db: Double
    let filters: [EqFilter]
}

/// Sound settings for the current output: the PC's own EQ + the headphone correction.
struct EqOut: Codable, Hashable {
    let headphones: String?
    let dsp: DspConfig
    let normalize: Bool
}

struct ApiErrorBody: Codable {
    let error: String
}

/// Something in the account's library or on its home page.
struct LibItem: Codable, Hashable, Identifiable {
    let kind: String      // playlist | album | artist | liked
    let id: String
    let name: String
    let subtitle: String
    let image: String?
    let color: String?
    let pinned: Bool
    let count: UInt64?
    let local: Int64?

    var isArtist: Bool { kind == "artist" }
    var uid: String { kind + ":" + id }
}

struct HomeSection: Codable, Hashable {
    let kind: String      // grid | spotlight | shelf
    let title: String
    let header: LibItem?
    let items: [LibItem]
}

struct SpPlaylist: Codable {
    let id: String
    let tracks: [Hit]
}

struct LyricLine: Codable, Hashable {
    let t: UInt64
    let text: String
}

/// Lyrics from the PC (Spotify's synced ones, or LRCLIB).
struct Lyrics: Codable, Hashable {
    let synced: Bool
    let lines: [LyricLine]
    let provider: String

    /// The line being sung at `ms` (-1 before the first).
    func index(at ms: Double) -> Int {
        guard synced else { return -1 }
        var lo = 0, hi = lines.count - 1, ans = -1
        while lo <= hi {
            let m = (lo + hi) / 2
            if Double(lines[m].t) <= ms { ans = m; lo = m + 1 } else { hi = m - 1 }
        }
        return ans
    }
}
