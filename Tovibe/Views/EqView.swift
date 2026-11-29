import SwiftUI

/// The phone's own equalizer: headphone correction, tone, presets — saved
/// for these headphones and synced with the PC.
struct EqView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var server: Server
    @Environment(\.accent) var accent
    @State private var naming = false
    @State private var newName = ""
    @State private var picking = false
    @State private var busyPC = false

    private var allPresets: [EqPreset] { EqPreset.builtin + player.presets }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headphones
                curve
                toggles
                presets
                tone
                bands
                HStack(spacing: 10) {
                    Button {
                        busyPC = true
                        Task { await player.copyFromPC(); busyPC = false }
                    } label: {
                        HStack(spacing: 6) {
                            if busyPC { ProgressView().scaleEffect(0.7) } else { Image(systemName: "desktopcomputer") }
                            Text("Как на ПК")
                        }
                        .font(.tv(14, .semibold))
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(Capsule().fill(Palette.hover))
                    }
                    .disabled(!server.online)
                    Button { player.applyPreset(EqPreset.builtin[0]) } label: {
                        Text("Сбросить").font(.tv(14, .semibold))
                            .frame(maxWidth: .infinity).frame(height: 42)
                            .background(Capsule().fill(Palette.hover))
                    }
                }
                .foregroundStyle(Palette.text)
                Text("Настройки сохраняются отдельно для каждых наушников и синхронизируются с ПК. Свои пресеты видны и там, и тут.")
                    .font(.tv(12.5)).foregroundStyle(Palette.dim)
            }
            .padding(16)
            .padding(.bottom, 40)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Эквалайзер")
        .navigationBarTitleDisplayMode(.inline)
        .task { await player.loadPresets() }
        .alert("Название пресета", isPresented: $naming) {
            TextField("Например, «Для зала»", text: $newName)
            Button("Сохранить") { player.savePreset(named: newName); newName = "" }
            Button("Отмена", role: .cancel) { newName = "" }
        }
        .sheet(isPresented: $picking) { ModelPicker().presentationDetents([.large]) }
    }

    private var headphones: some View {
        HStack(spacing: 12) {
            Image(systemName: player.headphoneProfile != nil ? "headphones" : "speaker.wave.2.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(accent.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(player.output).font(.tv(16, .bold)).lineLimit(1)
                Text(player.headphoneProfile.map { "AutoEQ: \($0.name)" + (player.peq.model != nil ? " · выбрано вручную" : "") } ?? "Профиль наушников не найден")
                    .font(.tv(12.5)).foregroundStyle(Palette.muted).lineLimit(2)
            }
            Spacer()
            Button("Модель") { picking = true }
                .font(.tv(13.5, .semibold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().stroke(Palette.line))
                .foregroundStyle(Palette.text)
                .disabled(!server.online)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.raise))
    }

    /// What the EQ does: the tone curve (accent) and the total with the correction (faint).
    private var curve: some View {
        let tone = EqMath.response(EqMath.userFilters(player.peq))
        let total = EqMath.response(EqMath.compile(player.peq, headphones: player.headphoneProfile).filters)
        return ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Palette.panel)
            GeometryReader { g in
                let h = g.size.height, w = g.size.width
                let y: (Double) -> CGFloat = { db in h / 2 - CGFloat(max(min(db, 15), -15) / 15) * (h / 2 - 8) }
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                }
                .stroke(Palette.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                if player.peq.enabled && player.peq.autoeq && player.headphoneProfile != nil {
                    line(total, w: w, y: y).stroke(Palette.muted.opacity(0.45), lineWidth: 1.5)
                }
                line(tone, w: w, y: y).stroke(player.peq.enabled ? accent : Palette.dim, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            .padding(.horizontal, 10)
        }
        .frame(height: 130)
    }

    private func line(_ v: [Double], w: CGFloat, y: (Double) -> CGFloat) -> Path {
        Path { p in
            for (i, db) in v.enumerated() {
                let pt = CGPoint(x: w * CGFloat(i) / CGFloat(max(v.count - 1, 1)), y: y(db))
                i == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
        }
    }

    private var toggles: some View {
        VStack(spacing: 0) {
            toggle("Эквалайзер", "Всё, что ниже", \.enabled)
            Divider().background(Palette.line)
            toggle("Коррекция наушников", "Делает звук этих наушников ровным (AutoEQ)", \.autoeq)
            Divider().background(Palette.line)
            toggle("Одинаковая громкость", "Тихие и громкие треки звучат ровно", \.normalize)
        }
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.raise))
    }

    private func toggle(_ title: String, _ sub: String, _ kp: WritableKeyPath<PhoneEq, Bool>) -> some View {
        Toggle(isOn: Binding(get: { player.peq[keyPath: kp] }, set: { v in player.updateEq { $0[keyPath: kp] = v } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.tv(15, .semibold))
                Text(sub).font(.tv(12)).foregroundStyle(Palette.muted)
            }
        }
        .tint(accent)
        .padding(.vertical, 10)
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Пресеты").font(.tv(17, .bold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(allPresets) { p in
                        let on = player.peq.matches(p)
                        let mine = player.presets.contains(p)
                        Button { player.applyPreset(p) } label: {
                            Text(p.name).font(.tv(13.5, .medium))
                                .foregroundStyle(on ? .black : Palette.text)
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Capsule().fill(on ? accent : Palette.hover))
                        }
                        .contextMenu {
                            if mine {
                                Button(role: .destructive) { player.deletePreset(p) } label: { Label("Удалить", systemImage: "trash") }
                            }
                        }
                    }
                    Button { naming = true } label: {
                        Label("Сохранить", systemImage: "plus").font(.tv(13.5, .medium))
                            .foregroundStyle(Palette.text)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().stroke(Palette.line))
                    }
                }
            }
        }
        .disabled(!player.peq.enabled)
        .opacity(player.peq.enabled ? 1 : 0.45)
    }

    private var tone: some View {
        VStack(spacing: 14) {
            slider("Бас", \.bass)
            slider("Верхние частоты", \.treble)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.raise))
        .disabled(!player.peq.enabled)
        .opacity(player.peq.enabled ? 1 : 0.45)
    }

    private func slider(_ title: String, _ kp: WritableKeyPath<PhoneEq, Double>) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title).font(.tv(14, .semibold))
                Spacer()
                Text(db(player.peq[keyPath: kp])).font(.tv(13)).monospacedDigit().foregroundStyle(Palette.muted)
            }
            Slider(value: Binding(get: { player.peq[keyPath: kp] }, set: { v in player.updateEq { $0[keyPath: kp] = (v * 2).rounded() / 2 } }), in: -12...12)
                .tint(accent)
        }
    }

    private var bands: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Полосы").font(.tv(17, .bold))
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(0..<10, id: \.self) { i in
                    VStack(spacing: 6) {
                        Text(db(player.peq.bands[i], short: true)).font(.tv(10.5)).monospacedDigit().foregroundStyle(Palette.muted)
                        VSlider(value: Binding(get: { player.peq.bands[i] }, set: { v in player.updateEq { $0.bands[i] = v } }), accent: accent)
                            .frame(height: 170)
                        Text(EqMath.bandLabels[i]).font(.tv(10.5, .medium)).foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.raise))
        }
        .disabled(!player.peq.enabled)
        .opacity(player.peq.enabled ? 1 : 0.45)
    }

    private func db(_ v: Double, short: Bool = false) -> String {
        let s = v == v.rounded() ? String(format: "%.0f", v) : String(format: "%.1f", v)
        return (v > 0 ? "+" : "") + s + (short ? "" : " дБ")
    }
}

/// A vertical ±12 dB slider (drag anywhere on it; double tap = 0).
struct VSlider: View {
    @Binding var value: Double
    let accent: Color
    var range: ClosedRange<Double> = -12...12

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let frac = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            let y = h * (1 - frac)
            ZStack(alignment: .top) {
                Capsule().fill(Palette.hover).frame(width: 4)
                // fill from the 0 dB line to the value
                Capsule().fill(accent)
                    .frame(width: 4, height: abs(y - h / 2))
                    .offset(y: min(y, h / 2))
                Circle().fill(.white).frame(width: 18, height: 18)
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                    .offset(y: y - 9)
            }
            .frame(width: g.size.width, height: h, alignment: .top)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let f = 1 - min(max(v.location.y / h, 0), 1)
                let raw = range.lowerBound + f * (range.upperBound - range.lowerBound)
                value = (raw * 2).rounded() / 2
            })
            .onTapGesture(count: 2) { value = 0 }
        }
    }
}

/// Pick the headphone model by hand (when the name didn't match).
struct ModelPicker: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) var dismiss
    @State private var q = ""
    @State private var found: [AutoEqEntry] = []
    @State private var err: String?

    var body: some View {
        NavigationStack {
            List {
                Button("Определять автоматически по названию") {
                    Task { try? await player.pickModel(nil); dismiss() }
                }
                ForEach(found) { e in
                    Button {
                        Task {
                            do { try await player.pickModel(e); dismiss() } catch { err = error.localizedDescription }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.name).font(.tv(15, .medium)).foregroundStyle(Palette.text)
                            Text([e.source, e.rig].compactMap { $0 }.joined(separator: " · ")).font(.tv(12)).foregroundStyle(Palette.muted)
                        }
                    }
                }
                if let err { Text(err).foregroundStyle(.red) }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.panel)
            .navigationTitle("Модель наушников")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Например, Sony WH-1000XM4")
            .task(id: q) {
                let text = q.trimmingCharacters(in: .whitespaces)
                guard text.count >= 2 else { found = []; return }
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                found = (try? await Server.shared.get("api/eq/search", query: [URLQueryItem(name: "q", value: text)])) ?? []
            }
        }
    }
}
