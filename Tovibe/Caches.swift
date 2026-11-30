import Foundation
import UIKit

/// Audio files on the phone. Everything played stays here (oldest go first
/// past the limit), so the music you listen to plays offline too.
actor AudioCache {
    static let shared = AudioCache()

    let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private var inflight: [Int64: Task<URL, Error>] = [:]

    /// Which version of each track's audio the phone has ("" = the first one),
    /// and which one the PC has now.
    private lazy var have: [Int64: String] = (try? JSONDecoder().decode([Int64: String].self, from: Data(contentsOf: revFile))) ?? [:]
    private var want: [Int64: String] = [:]
    private var revFile: URL { dir.deletingLastPathComponent().appendingPathComponent("audio-versions.json") }

    private func saveHave() {
        if let d = try? JSONEncoder().encode(have) { try? d.write(to: revFile, options: .atomic) }
    }

    func sync(_ revs: [Int64: String]) {
        want.merge(revs) { _, new in new }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var changed = false
        for id in files.compactMap({ Int64($0.prefix { $0 != "." }) }) {
            // only tracks this answer is about
            guard let now = revs[id], now != have[id] ?? "" else { continue }
            remove(id)
            have[id] = nil
            changed = true
        }
        if changed { saveHave() }
    }

    var limitBytes: Int64 {
        let gb = UserDefaults.standard.object(forKey: "cacheGB") as? Int ?? 4
        return Int64(gb) * 1_073_741_824
    }

    func cached(_ id: Int64) -> URL? {
        for ext in ["m4a", "mp3", "caf"] {
            let u = dir.appendingPathComponent("\(id).\(ext)")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    /// The track's file — from the phone, or downloaded from the PC now.
    func file(for id: Int64) async throws -> URL {
        if let u = cached(id) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: u.path)
            return u
        }
        if let t = inflight[id] { return try await t.value }
        let dir = self.dir
        // Opus in CAF would be lossless, but AVAudioFile can't decode it (checked on
        // macOS/iOS 18): the PC sends AAC 256 instead
        let caf = UserDefaults.standard.bool(forKey: "tryCaf")
        let t = Task<URL, Error> {
            let (tmp, ext) = try await Server.shared.download("api/audio/\(id)", query: caf ? [URLQueryItem(name: "fmt", value: "caf")] : [])
            let dest = dir.appendingPathComponent("\(id).\(["mp3", "caf"].contains(ext) ? ext : "m4a")")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            return dest
        }
        inflight[id] = t
        defer { inflight[id] = nil }
        let rev = want[id] ?? ""
        let u = try await t.value
        if (have[id] ?? "") != rev {
            have[id] = rev
            saveHave()
        }
        trim()
        return u
    }

    /// Start downloading without waiting (next tracks in the queue).
    func prefetch(_ ids: [Int64]) {
        for id in ids where cached(id) == nil && inflight[id] == nil {
            Task { _ = try? await self.file(for: id) }
        }
    }

    func size() -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    func count() -> Int {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") }.count
    }

    func trim() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard var files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return }
        func info(_ u: URL) -> (Int64, Date) {
            let v = try? u.resourceValues(forKeys: Set(keys))
            return (Int64(v?.fileSize ?? 0), v?.contentModificationDate ?? .distantPast)
        }
        var total = files.reduce(Int64(0)) { $0 + info($1).0 }
        guard total > limitBytes else { return }
        files.sort { info($0).1 < info($1).1 }
        for f in files where total > limitBytes {
            total -= info(f).0
            try? FileManager.default.removeItem(at: f)
        }
    }

    func remove(_ id: Int64) {
        for ext in ["m4a", "mp3", "caf"] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(id).\(ext)"))
        }
    }

    func clear() {
        for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: f)
        }
    }
}

/// Covers: memory + disk, keyed by what they show (track id, playlist id, catalog URL).
@MainActor
final class Covers {
    static let shared = Covers()
    private let mem = NSCache<NSString, UIImage>()
    private var inflight: [String: Task<UIImage?, Never>] = [:]
    private let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    enum Source: Hashable {
        case track(Int64)
        case playlist(Int64)
        case web(String)

        var key: String {
            switch self {
            case .track(let id): return "t\(id)"
            case .playlist(let id): return "p\(id)"
            case .web(let u):
                // stable across launches (hashValue is not)
                var h: UInt64 = 0xcbf29ce484222325
                for b in u.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
                return "w" + String(h, radix: 36)
            }
        }
    }

    func cachedImage(_ s: Source) -> UIImage? { mem.object(forKey: s.key as NSString) }

    func image(_ s: Source) async -> UIImage? {
        let key = s.key
        if let i = mem.object(forKey: key as NSString) { return i }
        if let t = inflight[key] { return await t.value }
        let file = dir.appendingPathComponent(key + ".jpg")
        let t = Task<UIImage?, Never> {
            if let d = try? Data(contentsOf: file), let i = UIImage(data: d) { return i.preparingForDisplay() ?? i }
            if Server.shared.demo { return nil }
            var data: Data?
            switch s {
            case .track(let id): data = try? await Server.shared.data("api/cover/\(id)")
            case .playlist(let id): data = try? await Server.shared.data("api/pcover/\(id)")
            case .web(let u):
                if let url = URL(string: u) { data = try? await URLSession.shared.data(from: url).0 }
            }
            guard let d = data, let i = UIImage(data: d) else { return nil }
            try? d.write(to: file)
            return i.preparingForDisplay() ?? i
        }
        inflight[key] = t
        let img = await t.value
        inflight[key] = nil
        if let img { mem.setObject(img, forKey: key as NSString) }
        return img
    }
}
