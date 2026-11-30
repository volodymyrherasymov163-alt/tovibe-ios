import SwiftUI
import WebKit

/// This phone's own Spotify and SoundCloud: log in right here (the password
/// stays on the phone; only the login cookie goes to the PC), then bring
/// the likes and playlists over to Tovibe.
struct MyAccountsView: View {
    @EnvironmentObject var server: Server
    @EnvironmentObject var store: Store
    @Environment(\.accent) var accent
    @State private var me: MeInfo?
    @State private var error: String?
    @State private var login: WebLogin.Kind?
    @State private var busy = false
    @State private var scLink = ""
    @State private var wantSpotify = true
    @State private var wantSoundcloud = true
    @State private var poll: Task<Void, Never>?

    var body: some View {
        List {
            if let me {
                Section {
                    row(title: "Spotify", value: me.spotify, kind: .spotify)
                } header: { Text("Spotify") } footer: {
                    Text("Вход нужен, чтобы перенести любимые треки и плейлисты, а на главной были твои подборки. Premium не нужен.")
                }

                Section {
                    row(title: "SoundCloud", value: me.soundcloud, kind: .soundcloud)
                    if me.soundcloud == nil {
                        HStack {
                            TextField("или ссылка на профиль", text: $scLink)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                            Button("Добавить") { Task { await linkSoundcloud() } }.disabled(scLink.isEmpty || busy)
                        }
                    }
                } header: { Text("SoundCloud") } footer: {
                    Text("По ссылке видны только открытые лайки и плейлисты; со входом — все.")
                }

                Section {
                    if me.spotify != nil { Toggle("Из Spotify", isOn: $wantSpotify) }
                    if me.soundcloud != nil { Toggle("Из SoundCloud", isOn: $wantSoundcloud) }
                    Button {
                        Task { await startImport() }
                    } label: {
                        HStack {
                            if me.job.running { ProgressView().padding(.trailing, 6) }
                            Text(me.job.running ? "Переношу…" : (me.job.finished ? "Перенести ещё раз" : "Перенести медиатеку"))
                        }
                    }
                    .disabled(me.job.running || busy || !canImport(me))
                    if !me.job.phase.isEmpty {
                        Text(progress(me.job)).font(.tv(13.5)).foregroundStyle(Palette.muted)
                    }
                } header: { Text("Перенос") } footer: {
                    Text("Любимые треки и плейлисты появятся в Медиатеке сразу и играют с ПК. Любимые ещё и скачиваются на ПК — это может идти долго, телефон можно убрать.")
                }
            } else if error == nil {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }
            if let error {
                Section { Text(error).foregroundStyle(.orange).font(.tv(14)) }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(me.map { $0.owner ? "Мои аккаунты" : $0.name } ?? "Мои аккаунты")
        .task { await load() }
        .onDisappear { poll?.cancel() }
        .sheet(item: $login) { kind in
            NavigationStack {
                WebLogin(kind: kind) { result in
                    login = nil
                    Task { await send(kind, result) }
                }
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(kind == .spotify ? "Вход в Spotify" : "Вход в SoundCloud")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { login = nil } } }
            }
        }
    }

    @ViewBuilder
    private func row(title: String, value: String?, kind: WebLogin.Kind) -> some View {
        if let value {
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
                Text(value)
                Spacer()
                Button("Выйти", role: .destructive) { Task { await logout(kind) } }.disabled(busy)
            }
        } else {
            Button {
                login = kind
            } label: {
                HStack {
                    if busy { ProgressView().padding(.trailing, 6) }
                    Text("Войти в \(title)")
                }
            }
            .disabled(busy)
        }
    }

    private func canImport(_ m: MeInfo) -> Bool {
        (m.spotify != nil && wantSpotify) || (m.soundcloud != nil && wantSoundcloud)
    }

    private func progress(_ i: ImportInfo) -> String {
        var s = i.phase
        if i.finished || i.tracks > 0 { s += "\nПесен: \(i.tracks), плейлистов: \(i.playlists)" }
        if !i.errors.isEmpty { s += "\nНе вышло: \(i.errors.count)" }
        return s
    }

    private func load() async {
        do {
            me = try await server.get("api/me")
            error = nil
            server.setSpotify(me?.spotify != nil)
            if me?.job.running == true { watch() }
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// While the import runs: refresh every few seconds; the library when it's done.
    private func watch() {
        poll?.cancel()
        poll = Task {
            var wasRunning = true
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let m: MeInfo = try? await server.get("api/me") else { continue }
                me = m
                if m.job.tracks > 0 && wasRunning { await store.refresh() }
                wasRunning = m.job.running
                if !m.job.running { await store.refresh(); break }
            }
        }
    }

    private func send(_ kind: WebLogin.Kind, _ r: WebLogin.Result) async {
        busy = true
        defer { busy = false }
        do {
            switch (kind, r) {
            case (.spotify, .cookies(let cs)):
                let _: String = try await server.post("api/account/spotify", body: SpotifyLogin(cookies: cs))
            case (.soundcloud, .token(let t)):
                let _: String = try await server.post("api/account/soundcloud", body: ScLogin(token: t, link: nil))
            default:
                return
            }
            Haptics.tap()
            await load()
            await store.refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func linkSoundcloud() async {
        busy = true
        defer { busy = false }
        do {
            let _: String = try await server.post("api/account/soundcloud", body: ScLogin(token: nil, link: scLink))
            scLink = ""
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func logout(_ kind: WebLogin.Kind) async {
        busy = true
        defer { busy = false }
        _ = try? await server.data(kind == .spotify ? "api/account/spotify" : "api/account/soundcloud", method: "DELETE")
        await load()
    }

    private func startImport() async {
        guard let m = me else { return }
        do {
            let _: Bool = try await server.post("api/import", body: ImportWhat(spotify: m.spotify != nil && wantSpotify, soundcloud: m.soundcloud != nil && wantSoundcloud))
            await load()
            watch()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct SpotifyLogin: Encodable { let cookies: [WebLogin.Cookie] }
private struct ScLogin: Encodable { let token: String?; let link: String? }
private struct ImportWhat: Encodable { let spotify: Bool; let soundcloud: Bool }

/// The service's own login page. Once it lets the user in, the login cookie
/// is taken (Spotify: everything of spotify.com; SoundCloud: `oauth_token`).
/// The page lives in memory only: nothing stays on the phone.
struct WebLogin: UIViewRepresentable {
    enum Kind: String, Identifiable {
        case spotify, soundcloud
        var id: String { rawValue }
    }
    enum Result {
        case cookies([Cookie])
        case token(String)
    }
    struct Cookie: Encodable {
        let name: String
        let value: String
        let domain: String
        let path: String
        let expires: Double?
        let secure: Bool
        let http_only: Bool
    }

    let kind: Kind
    let done: (Result) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(kind: kind, done: done) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let w = WKWebView(frame: .zero, configuration: cfg)
        // a plain Safari: Google and Apple sign-in refuse "embedded" browsers
        w.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        w.navigationDelegate = context.coordinator
        w.backgroundColor = .black
        let url = kind == .spotify
            ? "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F"
            : "https://soundcloud.com/signin"
        w.load(URLRequest(url: URL(string: url)!))
        context.coordinator.start(w)
        return w
    }

    func updateUIView(_ w: WKWebView, context: Context) {}

    static func dismantleUIView(_ w: WKWebView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let kind: Kind
        let done: (Result) -> Void
        private var timer: Timer?
        private var sent = false

        init(kind: Kind, done: @escaping (Result) -> Void) {
            self.kind = kind
            self.done = done
        }

        func start(_ w: WKWebView) {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self, weak w] _ in
                guard let self, let w else { return }
                self.look(w)
            }
        }

        func stop() {
            timer?.invalidate()
            timer = nil
        }

        func webView(_ w: WKWebView, didFinish navigation: WKNavigation!) { look(w) }

        /// Don't let the page hand off to the Spotify / SoundCloud apps.
        func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let scheme = action.request.url?.scheme ?? "https"
            decisionHandler(["http", "https", "about", "blob", "data"].contains(scheme) ? .allow : .cancel)
        }

        private func look(_ w: WKWebView) {
            guard !sent else { return }
            w.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] all in
                guard let self, !self.sent else { return }
                switch self.kind {
                case .spotify:
                    let mine = all.filter { $0.domain.hasSuffix("spotify.com") }
                    guard mine.contains(where: { $0.name == "sp_dc" && !$0.value.isEmpty }) else { return }
                    self.finish(.cookies(mine.map {
                        Cookie(name: $0.name, value: $0.value, domain: $0.domain, path: $0.path,
                               expires: $0.expiresDate?.timeIntervalSince1970, secure: $0.isSecure, http_only: $0.isHTTPOnly)
                    }))
                case .soundcloud:
                    guard let t = all.first(where: { $0.domain.hasSuffix("soundcloud.com") && $0.name == "oauth_token" && !$0.value.isEmpty }) else { return }
                    self.finish(.token(t.value))
                }
            }
        }

        private func finish(_ r: Result) {
            sent = true
            stop()
            DispatchQueue.main.async { self.done(r) }
        }
    }
}
