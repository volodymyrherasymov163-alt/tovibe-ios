import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: alpha)
    }
}

/// The same palette as Tovibe on the PC ("Чёрный" background).
enum Palette {
    static let bg = Color.black
    static let panel = Color(hex: 0x121212)
    static let raise = Color(hex: 0x1c1c1c)
    static let hover = Color(hex: 0x262626)
    static let line = Color(hex: 0x2a2a2a)
    static let text = Color(hex: 0xf5f5f5)
    static let muted = Color(hex: 0xa7a7a7)
    static let dim = Color(hex: 0x6e6e6e)

    static let accents: [(key: String, name: String, color: Color)] = [
        ("violet", "Фиолетовый", Color(hex: 0x9d6bff)),
        ("white", "Белый", Color(hex: 0xececec)),
        ("mint", "Мятный", Color(hex: 0x3ddc97)),
        ("blue", "Синий", Color(hex: 0x4c8dff)),
        ("red", "Красный", Color(hex: 0xff4d5e)),
        ("orange", "Оранжевый", Color(hex: 0xff8a3d)),
        ("pink", "Розовый", Color(hex: 0xff5fa2)),
        ("yellow", "Жёлтый", Color(hex: 0xffd23f)),
    ]

    static func accent(_ key: String) -> Color {
        accents.first { $0.key == key }?.color ?? accents[0].color
    }
}

/// Accent color as an environment value (chosen in Settings).
private struct AccentKey: EnvironmentKey {
    static let defaultValue = Palette.accent("white")
}
extension EnvironmentValues {
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}

/// Onest — the font Tovibe uses on the PC too.
extension Font {
    static func tv(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom(onestName(weight), size: size)
    }
}

func onestName(_ w: Font.Weight) -> String {
    switch w {
    case .medium: return "Onest-Medium"
    case .semibold: return "Onest-SemiBold"
    case .bold: return "Onest-Bold"
    case .heavy, .black: return "Onest-ExtraBold"
    default: return "Onest-Regular"
    }
}

func fmtTime(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "0:00" }
    let t = Int(s.rounded(.down))
    return "\(t / 60):" + String(format: "%02d", t % 60)
}

func fmtTotal(_ s: Double) -> String {
    let m = Int(s / 60)
    if m < 60 { return "\(m) мин" }
    return "\(m / 60) ч \(m % 60) мин"
}

func tracksWord(_ n: Int) -> String {
    let a = n % 100, b = n % 10
    if (11...14).contains(a) { return "\(n) треков" }
    if b == 1 { return "\(n) трек" }
    if (2...4).contains(b) { return "\(n) трека" }
    return "\(n) треков"
}

/// Deterministic gradient for things without a picture.
func seedGradient(_ seed: String) -> LinearGradient {
    var h: UInt64 = 1469598103934665603
    for b in seed.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
    let hue = Double(h % 360) / 360
    return LinearGradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.55), Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.22)],
                          startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// A cover from the PC (cached on the phone), with a gradient while loading.
struct CoverView: View {
    let source: Covers.Source?
    var seed: String = ""
    var corner: CGFloat = 4
    @State private var img: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(seedGradient(seed))
            if let img {
                Color.clear.overlay { Image(uiImage: img).resizable().scaledToFill() }
            } else {
                Image(systemName: "music.note").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white.opacity(0.35))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .task(id: source) {
            guard let source else { img = nil; return }
            if let c = Covers.shared.cachedImage(source) { img = c; return }
            img = await Covers.shared.image(source)
        }
    }
}

/// Playlist art: its own picture, or a 2×2 mosaic of track covers.
struct PlaylistArt: View {
    let playlist: Playlist
    var corner: CGFloat = 4
    @EnvironmentObject var store: Store

    var body: some View {
        GeometryReader { g in
            if playlist.cover {
                CoverView(source: .playlist(playlist.id), seed: playlist.name, corner: corner)
            } else {
                let covers = mosaic
                if covers.count >= 4 {
                    let s = g.size.width / 2
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            CoverView(source: .track(covers[0]), corner: 0).frame(width: s, height: s)
                            CoverView(source: .track(covers[1]), corner: 0).frame(width: s, height: s)
                        }
                        HStack(spacing: 0) {
                            CoverView(source: .track(covers[2]), corner: 0).frame(width: s, height: s)
                            CoverView(source: .track(covers[3]), corner: 0).frame(width: s, height: s)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                } else if let c = covers.first {
                    CoverView(source: .track(c), seed: playlist.name, corner: corner)
                } else {
                    CoverView(source: nil, seed: playlist.name, corner: corner)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var mosaic: [Int64] {
        var out: [Int64] = []
        var seenAlbums = Set<String>()
        for id in playlist.tracks {
            guard let t = store.track(id), t.cover else { continue }
            if seenAlbums.insert(t.album + t.primaryArtist).inserted { out.append(id) }
            if out.count == 4 { break }
        }
        return out
    }
}

/// "Любимые треки" tile: the gradient with a heart, like on the PC.
struct LikedArt: View {
    var corner: CGFloat = 4
    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0x4a2bd6), Color(hex: 0x9d8cf0)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(GeometryReader { g in
                Image(systemName: "heart.fill")
                    .font(.tv(max(g.size.width * 0.34, 12), .bold))
                    .foregroundStyle(.white)
                    .frame(width: g.size.width, height: g.size.height)
            })
            .aspectRatio(1, contentMode: .fit)
    }
}
