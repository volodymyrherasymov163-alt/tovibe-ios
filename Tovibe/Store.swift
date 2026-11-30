import Foundation
import SwiftUI

/// The library as the PC has it, kept on the phone too so it opens instantly
/// and works offline (with the tracks that are cached).
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var lib = Library.empty
    @Published private(set) var byId: [Int64: Track] = [:]
    @Published private(set) var liked: Set<Int64> = []
    @Published private(set) var loading = false
    @Published var error: String?
    /// Catalog id → library id, for hits played since the search.
    @Published private(set) var resolved: [String: Int64] = [:]
    /// The account's library and home page, as the PC sees them (cached for offline).
    @Published private(set) var account: [LibItem] = []
    @Published private(set) var home: [HomeSection] = []

    private var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
    private var file: URL { dir.appendingPathComponent("library.json") }

    init() {
        if Server.shared.demo {
            apply(Demo.library)
            account = Demo.account
            home = Demo.home
            return
        }
        if let d = try? Data(contentsOf: file), let l = try? JSONDecoder().decode(Library.self, from: d) {
            apply(l)
        }
        if let d = try? Data(contentsOf: dir.appendingPathComponent("account.json")), let a = try? JSONDecoder().decode([LibItem].self, from: d) {
            account = a
        }
        if let d = try? Data(contentsOf: dir.appendingPathComponent("home.json")), let h = try? JSONDecoder().decode([HomeSection].self, from: d) {
            home = h
        }
    }

    private func apply(_ l: Library) {
        lib = l
        byId = Dictionary(l.tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        liked = Set(l.liked)
        syncAudio(l.tracks)
    }

    /// Copies of audio that was replaced on the PC are thrown away.
    private func syncAudio(_ ts: [Track]) {
        let revs = Dictionary(ts.map { ($0.id, $0.rev ?? "") }, uniquingKeysWith: { a, _ in a })
        Task { await AudioCache.shared.sync(revs) }
    }

    func refresh() async {
        if Server.shared.demo { return }
        loading = true
        defer { loading = false }
        do {
            let d = try await Server.shared.data("api/library")
            let l = try JSONDecoder().decode(Library.self, from: d)
            apply(l)
            error = nil
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: file, options: .atomic)
        } catch {
            self.error = error.localizedDescription
        }
        // the account's library and home (needs the PC to be logged in; fine if not)
        async let lib: Data? = try? Server.shared.data("api/sp/library")
        async let hm: Data? = try? Server.shared.data("api/sp/home")
        let (ld, hd) = await (lib, hm)
        if let ld, let a = try? JSONDecoder().decode([LibItem].self, from: ld) {
            account = a
            try? ld.write(to: dir.appendingPathComponent("account.json"), options: .atomic)
        }
        if let hd, let h = try? JSONDecoder().decode([HomeSection].self, from: hd) {
            home = h
            try? hd.write(to: dir.appendingPathComponent("home.json"), options: .atomic)
        }
    }

    /// Tovibe playlists that aren't in the account's library (mixes, top of the month…)
    var extraPlaylists: [Playlist] {
        let mapped = Set(account.compactMap(\.local))
        return lib.playlists.filter { !mapped.contains($0.id) }
    }

    func playlist(_ id: Int64) -> Playlist? { lib.playlists.first { $0.id == id } }

    func track(_ id: Int64) -> Track? { byId[id] }
    func tracks(_ ids: [Int64]) -> [Track] { ids.compactMap { byId[$0] } }

    var likedTracks: [Track] {
        // newest likes first, like on the PC
        tracks(lib.liked.reversed())
    }
    var recentTracks: [Track] { tracks(lib.recent) }
    var keptTracks: [Track] { lib.tracks.filter(\.kept).sorted { $0.added_at > $1.added_at } }
    var mixes: [Playlist] { lib.playlists.filter(\.isMix) }
    var ownPlaylists: [Playlist] { lib.playlists.filter { !$0.isMix } }

    struct Artist: Identifiable, Hashable {
        let name: String
        let tracks: [Track]
        var id: String { name }
    }
    struct Album: Identifiable, Hashable {
        let name: String
        let artist: String
        let tracks: [Track]
        var id: String { artist + "\u{1}" + name }
    }

    var artists: [Artist] {
        var m: [String: [Track]] = [:]
        for t in lib.tracks where t.kept { m[t.primaryArtist, default: []].append(t) }
        return m.map { Artist(name: $0.key, tracks: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var albums: [Album] {
        var m: [String: [Track]] = [:]
        for t in lib.tracks where t.kept && !t.album.isEmpty { m[t.primaryArtist + "\u{1}" + t.album, default: []].append(t) }
        return m.compactMap { k, v in
            let parts = k.components(separatedBy: "\u{1}")
            guard parts.count == 2 else { return nil }
            return Album(name: parts[1], artist: parts[0], tracks: v.sorted { $0.added_at < $1.added_at })
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func localSearch(_ q: String) -> [Track] {
        let q = q.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        return lib.tracks.filter {
            $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q) || $0.album.lowercased().contains(q)
        }
        .sorted { ($0.kept ? 0 : 1, -$0.plays) < ($1.kept ? 0 : 1, -$1.plays) }
    }

    func isLiked(_ t: Track) -> Bool { liked.contains(t.id) }

    func toggleLike(_ t: Track) {
        let on = !liked.contains(t.id)
        if on { liked.insert(t.id); lib.liked.append(t.id) } else { liked.remove(t.id); lib.liked.removeAll { $0 == t.id } }
        if on, var x = byId[t.id] { x.kept = true; byId[t.id] = x }
        Haptics.tap()
        if Server.shared.demo { return }
        Task {
            do {
                let _: Bool = try await Server.shared.post("api/like/\(t.id)", query: [URLQueryItem(name: "on", value: on ? "true" : "false")], body: [String]())
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    /// Tracks the PC just added (catalog → stream).
    func upsert(_ ts: [Track]) {
        for t in ts {
            if byId[t.id] == nil { lib.tracks.append(t) }
            byId[t.id] = t
        }
        syncAudio(ts)
    }

    /// Catalog hits → playable tracks (the PC finds the audio).
    func resolve(_ hits: [Hit]) async throws -> [Track] {
        var result: [Track?] = hits.map { h in h.local.flatMap { byId[$0] } }
        let missing = result.indices.filter { result[$0] == nil }
        if !missing.isEmpty {
            // the PC answers in the same order it was asked
            let got: [Track] = try await Server.shared.post("api/stream", body: missing.map { hits[$0].sp })
            upsert(got)
            for (k, i) in missing.enumerated() where k < got.count {
                result[i] = got[k]
                resolved[hits[i].id] = got[k].id
            }
        }
        return result.compactMap { $0 }
    }
}

enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
