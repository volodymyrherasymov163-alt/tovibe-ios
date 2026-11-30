import Foundation

/// Where the PC is and the key to talk to it (from the QR code).
struct Pairing: Codable, Equatable {
    var urls: [String]
    var token: String

    /// tovibe://pair?u=http://100.x.y.z:8417&u=http://192.168.1.5:8417&t=TOKEN
    static func parse(_ text: String) -> Pairing? {
        guard let c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme == "tovibe", c.host == "pair" else { return nil }
        let items = c.queryItems ?? []
        let urls = items.filter { $0.name == "u" }.compactMap { $0.value }.filter { !$0.isEmpty }
        guard let t = items.first(where: { $0.name == "t" })?.value, !t.isEmpty, !urls.isEmpty else { return nil }
        return Pairing(urls: urls, token: t)
    }
}

enum ApiError: LocalizedError {
    case notPaired
    case offline
    case unauthorized
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notPaired: return "Телефон не связан с ПК"
        case .offline: return "ПК не отвечает. Включи Tovibe на ПК и проверь Tailscale."
        case .unauthorized: return "ПК не узнал телефон — отсканируй код заново"
        case .server(let s): return s
        }
    }
}

/// Talks to Tovibe on the PC. Tries every address from the QR code and
/// sticks to the first one that answers (Tailscale first, then home Wi‑Fi).
@MainActor
final class Server: ObservableObject {
    static let shared = Server()

    @Published var pairing: Pairing? {
        didSet {
            if let p = pairing, let d = try? JSONEncoder().encode(p) {
                UserDefaults.standard.set(d, forKey: "pairing")
            } else {
                UserDefaults.standard.removeObject(forKey: "pairing")
            }
            base = nil
        }
    }
    @Published private(set) var online = false
    @Published private(set) var pcName = ""
    @Published private(set) var spotify = false
    /// Whose account this phone is in ("Ты" = the PC's owner)
    @Published private(set) var userName = ""
    @Published private(set) var isOwner = true
    /// Why the last search for the PC failed, per address (shown in Settings)
    @Published private(set) var problems: [String] = []

    private var base: URL?
    private var connecting: Task<Bool, Never>?
    let demo = UserDefaults.standard.bool(forKey: "demo")

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 25
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()
    private let probe: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        // through Tailscale's relay the first answer can take several seconds
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()
    let downloads: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 90
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    init() {
        if let d = UserDefaults.standard.data(forKey: "pairing"), let p = try? JSONDecoder().decode(Pairing.self, from: d) {
            pairing = p
        }
        if demo && Demo.screen != "pair" {
            pairing = Pairing(urls: ["http://demo"], token: "demo")
            pcName = "DESKTOP"
            online = true
        }
    }

    /// Find a working address. Several callers share one attempt.
    @discardableResult
    func connect() async -> Bool {
        if demo { return true }
        if let t = connecting { return await t.value }
        let t = Task<Bool, Never> { [weak self] in
            guard let self else { return false }
            defer { self.connecting = nil }
            guard let p = self.pairing else { return false }
            var why: [String] = []
            let found: (URL, Hello)? = await withTaskGroup(of: ((URL, Hello)?, String?).self) { g in
                for u in p.urls {
                    guard let url = URL(string: u) else { continue }
                    g.addTask { [probe = self.probe] in
                        var rq = URLRequest(url: url.appendingPathComponent("api/hello"))
                        rq.setValue("Bearer \(p.token)", forHTTPHeaderField: "Authorization")
                        let host = url.host ?? u
                        do {
                            let (d, r) = try await probe.data(for: rq)
                            let code = (r as? HTTPURLResponse)?.statusCode ?? 0
                            guard code == 200 else { return (nil, "\(host): ПК ответил \(code)\(code == 401 ? " — ключ не подходит, отсканируй код заново" : "")") }
                            guard let h = try? JSONDecoder().decode(Hello.self, from: d) else { return (nil, "\(host): непонятный ответ") }
                            return ((url, h), nil)
                        } catch {
                            let e = error as NSError
                            return (nil, "\(host): \(e.localizedDescription) (\(e.code))")
                        }
                    }
                }
                // prefer the first address in the list (Tailscale) when several answer
                var all: [(URL, Hello)] = []
                for await (x, w) in g {
                    if let x { all.append(x) }
                    if let w { why.append(w) }
                }
                return all.min { a, b in
                    (p.urls.firstIndex(of: a.0.absoluteString) ?? 99) < (p.urls.firstIndex(of: b.0.absoluteString) ?? 99)
                }
            }
            self.problems = found == nil ? why.sorted() : []
            if let f = found {
                let (url, h) = f
                // learn the PC's other addresses (e.g. Tailscale when paired at home)
                if let fresh = h.urls, !fresh.isEmpty {
                    let merged = fresh + p.urls.filter { !fresh.contains($0) }
                    if merged != p.urls { self.pairing = Pairing(urls: merged, token: p.token) }
                }
                self.base = url
                self.pcName = h.pc
                self.spotify = h.spotify
                self.userName = h.user ?? ""
                self.isOwner = h.owner ?? true
                self.online = true
                return true
            }
            self.base = nil
            self.online = false
            return false
        }
        connecting = t
        return await t.value
    }

    private func makeRequest(_ path: String, query: [URLQueryItem], method: String, body: Data?) async throws -> URLRequest {
        guard let p = pairing else { throw ApiError.notPaired }
        if base == nil, !(await connect()) { throw ApiError.offline }
        guard let b = base, var c = URLComponents(url: b.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw ApiError.offline
        }
        if !query.isEmpty { c.queryItems = query }
        var rq = URLRequest(url: c.url!)
        rq.httpMethod = method
        rq.setValue("Bearer \(p.token)", forHTTPHeaderField: "Authorization")
        if let body {
            rq.httpBody = body
            rq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return rq
    }

    private func check(_ data: Data, _ resp: URLResponse) throws {
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw ApiError.unauthorized }
        if !(200..<300).contains(code) {
            let msg = (try? JSONDecoder().decode(ApiErrorBody.self, from: data))?.error ?? "ПК ответил \(code)"
            throw ApiError.server(msg)
        }
    }

    /// One request; on a network error looks for the PC again and retries once.
    func data(_ path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil) async throws -> Data {
        for attempt in 0..<2 {
            let rq = try await makeRequest(path, query: query, method: method, body: body)
            do {
                let (d, r) = try await session.data(for: rq)
                try check(d, r)
                online = true
                return d
            } catch let e as URLError {
                base = nil
                online = false
                if attempt == 1 { throw ApiError.offline }
                _ = e
            }
        }
        throw ApiError.offline
    }

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        let d = try await data(path, query: query)
        return try JSONDecoder().decode(T.self, from: d)
    }

    func post<T: Decodable, B: Encodable>(_ path: String, query: [URLQueryItem] = [], body: B) async throws -> T {
        let d = try await data(path, query: query, method: "POST", body: try JSONEncoder().encode(body))
        return try JSONDecoder().decode(T.self, from: d)
    }

    /// Download a file (audio) to a temporary place; returns it with the extension the PC suggests.
    func download(_ path: String, query: [URLQueryItem] = []) async throws -> (URL, String) {
        for attempt in 0..<2 {
            let rq = try await makeRequest(path, query: query, method: "GET", body: nil)
            do {
                let (tmp, r) = try await downloads.download(for: rq)
                let code = (r as? HTTPURLResponse)?.statusCode ?? 0
                if code == 401 { throw ApiError.unauthorized }
                if !(200..<300).contains(code) {
                    let d = (try? Data(contentsOf: tmp)) ?? Data()
                    try check(d, r)
                }
                let ext = (r as? HTTPURLResponse)?.value(forHTTPHeaderField: "x-tovibe-ext") ?? "m4a"
                return (tmp, ext)
            } catch is URLError {
                base = nil
                online = false
                if attempt == 1 { throw ApiError.offline }
            }
        }
        throw ApiError.offline
    }

    /// After logging in or out on the phone.
    func setSpotify(_ on: Bool) { spotify = on }

    func unpair() {
        pairing = nil
        online = false
    }
}
