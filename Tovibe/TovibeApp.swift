import SwiftUI

@main
struct TovibeApp: App {
    @StateObject private var server = Server.shared
    @StateObject private var store = Store.shared
    @StateObject private var player = Player.shared
    @AppStorage("accent") private var accentKey = "white"
    @Environment(\.scenePhase) private var phase

    init() {
        URLCache.shared = URLCache(memoryCapacity: 32 << 20, diskCapacity: 128 << 20)
        // iOS 26+: the system's Liquid Glass bars; earlier: our dark blurred ones
        if #unavailable(iOS 26.0) { Self.classicBars() }
        let titleFont = UIFont(name: "Onest-Bold", size: 17) ?? .boldSystemFont(ofSize: 17)
        let largeFont = UIFont(name: "Onest-ExtraBold", size: 32) ?? .boldSystemFont(ofSize: 32)
        UINavigationBar.appearance().titleTextAttributes = [.foregroundColor: UIColor.white, .font: titleFont]
        UINavigationBar.appearance().largeTitleTextAttributes = [.foregroundColor: UIColor.white, .font: largeFont]
    }

    static func classicBars() {
        let tab = UITabBarAppearance()
        tab.configureWithDefaultBackground()
        tab.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        tab.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        let tabFont = UIFont(name: "Onest-Medium", size: 10.5) ?? .systemFont(ofSize: 10.5)
        for l in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            l.normal.titleTextAttributes = [.font: tabFont]
            l.selected.titleTextAttributes = [.font: tabFont]
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        let titleFont = UIFont(name: "Onest-Bold", size: 17) ?? .boldSystemFont(ofSize: 17)
        let largeFont = UIFont(name: "Onest-ExtraBold", size: 32) ?? .boldSystemFont(ofSize: 32)
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white, .font: largeFont]
        nav.titleTextAttributes = [.foregroundColor: UIColor.white, .font: titleFont]
        UINavigationBar.appearance().standardAppearance = {
            let a = UINavigationBarAppearance()
            a.configureWithDefaultBackground()
            a.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
            a.titleTextAttributes = [.foregroundColor: UIColor.white, .font: titleFont]
            a.largeTitleTextAttributes = [.foregroundColor: UIColor.white, .font: largeFont]
            return a
        }()
        UINavigationBar.appearance().scrollEdgeAppearance = nav
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(server)
                .environmentObject(store)
                .environmentObject(player)
                .environment(\.accent, Palette.accent(accentKey))
                .tint(Palette.accent(accentKey))
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if let p = Pairing.parse(url.absoluteString) {
                        server.pairing = p
                        Task { await server.connect(); await store.refresh() }
                    }
                }
        }
        .onChange(of: phase) { p in
            if p == .active, server.pairing != nil {
                Task {
                    await server.connect()
                    await store.refresh()
                }
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var server: Server
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player

    var body: some View {
        Group {
            if server.pairing == nil {
                PairView()
            } else {
                MainView()
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .onAppear {
            if server.demo { Demo.prepare() }
        }
    }
}

struct MainView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var store: Store
    @EnvironmentObject var server: Server
    @State private var tab = Demo.screen == "search" ? 1 : (["library", "playlist"].contains(Demo.screen) ? 2 : 0)
    @State private var showNow = ["now", "lyrics"].contains(Demo.screen)
    @State private var showEqDemo = Demo.screen == "eq"

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { HomeView() }
                .tabItem { Label("Главная", systemImage: "house.fill") }
                .tag(0)
            NavigationStack { SearchView() }
                .tabItem { Label("Поиск", systemImage: "magnifyingglass") }
                .tag(1)
            NavigationStack { LibraryView() }
                .tabItem { Label("Медиатека", systemImage: "square.stack.fill") }
                .tag(2)
        }
        .modifier(MiniPlayerPlacement(showNow: $showNow))
        .fullScreenCover(isPresented: $showNow) {
            NowPlayingView()
        }
        .sheet(isPresented: $showEqDemo) { NavigationStack { EqView() } }
        .task {
            if !server.demo {
                await server.connect()
                await store.refresh()
            }
        }
    }
}

/// Room at the bottom of scrolling screens for the mini player.
extension View {
    func miniPlayerInset() -> some View {
        safeAreaInset(edge: .bottom) { Color.clear.frame(height: usesGlassAccessory ? 0 : 72) }
    }
}

/// Where the mini player lives: in the Liquid Glass accessory above the tab
/// bar on iOS 26+ (like Apple Music), floating over the content before.
struct MiniPlayerPlacement: ViewModifier {
    @Binding var showNow: Bool
    @EnvironmentObject var player: Player

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if player.current != nil {
                content
                    .tabViewBottomAccessory { MiniPlayer(glass: true) { showNow = true } }
                    .tabBarMinimizeBehavior(.onScrollDown)
            } else {
                content
            }
        } else {
            classic(content)
        }
        #else
        classic(content)
        #endif
    }

    private func classic(_ content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if player.current != nil {
                MiniPlayer { showNow = true }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 53)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

/// On iOS 26+ the system leaves room for the accessory; before, we do.
var usesGlassAccessory: Bool {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) { return true }
    #endif
    return false
}
