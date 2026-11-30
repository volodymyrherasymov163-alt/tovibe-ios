import AVFoundation
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var server: Server
    @EnvironmentObject var player: Player
    @EnvironmentObject var store: Store
    @AppStorage("accent") private var accentKey = "white"
    @AppStorage("cacheGB") private var cacheGB = 4
    @State private var used: Int64 = 0
    @State private var count = 0
    @State private var confirmUnpair = false
    @State private var rescan = false

    var body: some View {
        List {
            Section {
                HStack {
                    Circle().fill(server.online ? Color.green : Color.orange).frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(server.online ? "ПК на связи" : "ПК не отвечает").font(.tv(15, .semibold))
                        Text(server.pcName.isEmpty ? "Tovibe на ПК" : server.pcName).font(.tv(12.5)).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Button("Проверить") { Task { await server.connect(); await store.refresh() } }
                }
                if !server.online {
                    ForEach(server.problems, id: \.self) { Text($0).font(.tv(12.5)).foregroundStyle(.orange) }
                }
                if server.online && server.isOwner {
                    Label(server.spotify ? "Каталог подключён" : "Каталог не подключён — войди в аккаунт на ПК", systemImage: server.spotify ? "checkmark.circle" : "exclamationmark.circle")
                        .font(.tv(13.5)).foregroundStyle(Palette.muted)
                }
            } header: { Text("Компьютер") }

            Section {
                NavigationLink { MyAccountsView() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Мои аккаунты")
                        Text(server.isOwner ? "Spotify, SoundCloud, перенос медиатеки" : "\(server.userName): Spotify, SoundCloud, перенос медиатеки")
                            .font(.tv(12.5)).foregroundStyle(Palette.muted)
                    }
                }
            } header: { Text("Музыка") }

            Section {
                NavigationLink { EqView() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Эквалайзер")
                        Text(player.correction.map { "\(player.output): AutoEQ \($0)" } ?? "\(player.output): \(player.eqOn ? "без коррекции" : "выключен")")
                            .font(.tv(12.5)).foregroundStyle(Palette.muted)
                    }
                }
            } header: { Text("Звук") }

            Section {
                HStack {
                    Text("Сохранено на телефоне")
                    Spacer()
                    Text("\(tracksWord(count)), \(String(format: "%.1f", Double(used) / 1_073_741_824)) ГБ").foregroundStyle(Palette.muted)
                }
                Picker("Хранить до", selection: $cacheGB) {
                    ForEach([1, 2, 4, 8, 16, 32], id: \.self) { Text("\($0) ГБ").tag($0) }
                }
                Button("Очистить", role: .destructive) {
                    Task { await AudioCache.shared.clear(); await refreshCache() }
                }
            } header: { Text("Офлайн") } footer: {
                Text("Всё, что ты слушал, остаётся на телефоне и играет без интернета. Старое удаляется само, когда место кончается.")
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Palette.accents, id: \.key) { a in
                            Button { accentKey = a.key } label: {
                                Circle().fill(a.color).frame(width: 34, height: 34)
                                    .overlay(Circle().stroke(.white, lineWidth: accentKey == a.key ? 3 : 0).padding(-4))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 8).padding(.horizontal, 4)
                }
            } header: { Text("Цвет") }

            Section {
                Button("Отсканировать код ПК заново") { rescan = true }
                Button("Отвязать от ПК", role: .destructive) { confirmUnpair = true }
            } footer: {
                Text("Если ПК не находится вне дома: открой на ПК «Подключить телефон» и отсканируй код ещё раз.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle("Настройки")
        .task { await refreshCache() }
        .onChange(of: cacheGB) { _ in Task { await AudioCache.shared.trim(); await refreshCache() } }
        .sheet(isPresented: $rescan) {
            ScannerSheet { code in
                rescan = false
                if let p = Pairing.parse(code) {
                    server.pairing = p
                    Task { await server.connect(); await store.refresh() }
                }
            }
        }
        .confirmationDialog("Телефон забудет этот ПК. Чтобы снова слушать, отсканируй код ещё раз.", isPresented: $confirmUnpair, titleVisibility: .visible) {
            Button("Отвязать", role: .destructive) { server.unpair() }
        }
    }

    private func refreshCache() async {
        used = await AudioCache.shared.size()
        count = await AudioCache.shared.count()
    }
}

/// First launch: connect to the PC by its QR code.
struct PairView: View {
    @EnvironmentObject var server: Server
    @EnvironmentObject var store: Store
    @Environment(\.accent) var accent
    @State private var scanning = false
    @State private var status: String?
    @State private var busy = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            AppLogo().frame(width: 96, height: 96)
            Text("Tovibe").font(.tv(34, .heavy)).tracking(-1).padding(.top, 18)
            Text("Музыка с твоего ПК — где угодно")
                .font(.tv(15)).foregroundStyle(Palette.muted).padding(.top, 6)
            VStack(alignment: .leading, spacing: 12) {
                step(1, "На ПК открой Tovibe → «Аккаунты и импорт» → «Подключить телефон».")
                step(2, "Нажми кнопку ниже и наведи камеру на код.")
                step(3, "Чтобы слушать не только дома — Tailscale на iPhone (владелец ПК пришлёт приглашение).")
            }
            .padding(.top, 34)
            .padding(.horizontal, 28)
            Spacer()
            if let status {
                Text(status).font(.tv(13.5)).foregroundStyle(Palette.muted).multilineTextAlignment(.center).padding(.horizontal, 24).padding(.bottom, 12)
            }
            Button { scanning = true } label: {
                HStack {
                    if busy { ProgressView().tint(.black) } else { Image(systemName: "qrcode.viewfinder") }
                    Text("Отсканировать код")
                }
                .font(.tv(17, .bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity).frame(height: 54)
                .background(Capsule().fill(accent))
            }
            .buttonStyle(ScalePress())
            .padding(.horizontal, 24)
            .disabled(busy)
            Button("Вставить код из буфера") {
                if let s = UIPasteboard.general.string { use(s) } else { status = "В буфере ничего нет" }
            }
            .font(.tv(15, .semibold))
            .foregroundStyle(Palette.text)
            .padding(.vertical, 18)
        }
        .background(
            RadialGradient(colors: [accent.opacity(0.25), .black], center: .top, startRadius: 10, endRadius: 520).ignoresSafeArea()
        )
        .sheet(isPresented: $scanning) {
            ScannerSheet { code in
                scanning = false
                use(code)
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.tv(13, .bold)).foregroundStyle(.black)
                .frame(width: 22, height: 22).background(Circle().fill(Palette.text))
            Text(text).font(.tv(14.5)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func use(_ code: String) {
        guard let p = Pairing.parse(code) else {
            status = "Это не код Tovibe. Открой его на ПК: «Аккаунты и импорт» → «Подключить телефон»."
            return
        }
        busy = true
        status = "Ищу ПК…"
        Task {
            let old = server.pairing
            server.pairing = p
            if await server.connect() {
                status = nil
                await store.refresh()
            } else {
                server.pairing = old
                status = "ПК не нашёлся. Tovibe на ПК должен быть открыт; вне дома нужен Tailscale на обоих устройствах."
            }
            busy = false
        }
    }
}

/// The logo drawn in code (same shapes as the app icon).
struct AppLogo: View {
    var body: some View {
        GeometryReader { g in
            let s = g.size.width / 1024
            ZStack {
                RoundedRectangle(cornerRadius: 228 * s, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x17121f), Color(hex: 0x0c0a10)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Path { p in
                    p.move(to: CGPoint(x: 352 * s, y: 262 * s))
                    p.addCurve(to: CGPoint(x: 442 * s, y: 210 * s), control1: CGPoint(x: 352 * s, y: 216 * s), control2: CGPoint(x: 402 * s, y: 187 * s))
                    p.addLine(to: CGPoint(x: 774 * s, y: 402 * s))
                    p.addCurve(to: CGPoint(x: 774 * s, y: 506 * s), control1: CGPoint(x: 814 * s, y: 425 * s), control2: CGPoint(x: 814 * s, y: 483 * s))
                    p.addLine(to: CGPoint(x: 712 * s, y: 542 * s))
                    p.addCurve(to: CGPoint(x: 466 * s, y: 508 * s), control1: CGPoint(x: 642 * s, y: 496 * s), control2: CGPoint(x: 552 * s, y: 480 * s))
                    p.addCurve(to: CGPoint(x: 352 * s, y: 574 * s), control1: CGPoint(x: 418 * s, y: 524 * s), control2: CGPoint(x: 378 * s, y: 548 * s))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(hex: 0xb48cff), Color(hex: 0x7c3aed)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Path { p in
                    p.move(to: CGPoint(x: 352 * s, y: 650 * s))
                    p.addCurve(to: CGPoint(x: 512 * s, y: 572 * s), control1: CGPoint(x: 392 * s, y: 610 * s), control2: CGPoint(x: 450 * s, y: 580 * s))
                    p.addCurve(to: CGPoint(x: 712 * s, y: 618 * s), control1: CGPoint(x: 582 * s, y: 563 * s), control2: CGPoint(x: 652 * s, y: 578 * s))
                    p.addLine(to: CGPoint(x: 442 * s, y: 814 * s))
                    p.addCurve(to: CGPoint(x: 352 * s, y: 762 * s), control1: CGPoint(x: 402 * s, y: 837 * s), control2: CGPoint(x: 352 * s, y: 808 * s))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(hex: 0x6d28d9), Color(hex: 0x3b1a78)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct ScannerSheet: View {
    let found: (String) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var denied = false

    var body: some View {
        ZStack(alignment: .top) {
            QRScanner(found: found, denied: { denied = true }).ignoresSafeArea()
            VStack {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 36, height: 36).background(Circle().fill(.black.opacity(0.5)))
                    }
                }
                .padding(16)
                Spacer()
                RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.9), lineWidth: 3).frame(width: 250, height: 250)
                Spacer()
                Text(denied ? "Нет доступа к камере. Разреши в Настройках → Tovibe → Камера, или вставь код из буфера." : "Наведи на код на экране ПК")
                    .font(.tv(15, .semibold)).foregroundStyle(.white).multilineTextAlignment(.center)
                    .padding(14).background(Capsule().fill(.black.opacity(0.55))).padding(.bottom, 40).padding(.horizontal, 20)
            }
        }
        .background(Color.black)
    }
}

/// Camera QR reader.
struct QRScanner: UIViewControllerRepresentable {
    let found: (String) -> Void
    let denied: () -> Void

    func makeUIViewController(context: Context) -> ScannerVC {
        let vc = ScannerVC()
        vc.found = found
        vc.denied = denied
        return vc
    }
    func updateUIViewController(_ vc: ScannerVC, context: Context) {}
}

final class ScannerVC: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var found: ((String) -> Void)?
    var denied: (() -> Void)?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    private var done = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async { ok ? self.setup() : self.denied?() }
        }
    }

    private func setup() {
        guard let dev = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) else {
            denied?()
            return
        }
        session.addInput(input)
        let out = AVCaptureMetadataOutput()
        guard session.canAddOutput(out) else { return }
        session.addOutput(out)
        out.setMetadataObjectsDelegate(self, queue: .main)
        out.metadataObjectTypes = [.qr]
        let p = AVCaptureVideoPreviewLayer(session: session)
        p.videoGravity = .resizeAspectFill
        p.frame = view.bounds
        view.layer.addSublayer(p)
        preview = p
        DispatchQueue.global(qos: .userInitiated).async { self.session.startRunning() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if session.isRunning { session.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !done, let s = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue, s.hasPrefix("tovibe://") else { return }
        done = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        found?(s)
    }
}
