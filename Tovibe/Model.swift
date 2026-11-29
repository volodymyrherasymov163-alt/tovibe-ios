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
