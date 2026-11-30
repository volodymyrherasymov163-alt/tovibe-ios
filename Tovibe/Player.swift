import AVFoundation
import MediaPlayer
import UIKit

enum RepeatMode: String {
    case off, all, one
}

/// Playback on the phone: AVAudioEngine → parametric EQ (headphone
/// correction from AutoEQ + the PC's own settings) → output.
/// Tracks follow each other without a gap (the next file is scheduled
/// right behind the current one), the lock screen and headphone buttons work.
@MainActor
final class Player: ObservableObject {
    static let shared = Player()

    @Published private(set) var queue: [Track] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    @Published private(set) var buffering = false
    @Published private(set) var position: Double = 0
    @Published private(set) var shuffle = false
    @Published var repeatMode: RepeatMode = .off
    @Published private(set) var context: String?
    /// What iOS calls the current output ("AirPods Pro", "Динамик iPhone")
    @Published private(set) var output = ""
    /// The phone's sound settings for the current output.
    @Published private(set) var peq = PhoneEq()
    /// AutoEQ profile found for the output by its name
    @Published private(set) var autoProfile: AutoEqProfile?
    /// Tone presets shared with the PC
    @Published private(set) var presets: [EqPreset] = {
        guard let d = UserDefaults.standard.data(forKey: "presets") else { return [] }
        return (try? JSONDecoder().decode([EqPreset].self, from: d)) ?? []
    }()

    var headphoneProfile: AutoEqProfile? { peq.model ?? autoProfile }
    /// AutoEQ model applied right now (nil: no correction)
    var correction: String? { peq.enabled && peq.autoeq ? headphoneProfile?.name : nil }
    var eqOn: Bool { peq.enabled }
    @Published var error: String?
    @Published private(set) var lyrics: Lyrics?
    @Published private(set) var lyricsLoading = false
    private var lyricsFor: Int64?

    var current: Track? { queue.indices.contains(index) ? queue[index] : nil }
    var duration: Double { current?.duration ?? 0 }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 32)
    private var format: AVAudioFormat?
    private var ordered: [Track] = []   // queue before shuffling

    /// What is scheduled on the node, in node time.
    private struct Item {
        let track: Track
        let file: AVAudioFile
        let startFrame: AVAudioFramePosition   // where in the file playback began
        let nodeStart: AVAudioFramePosition    // node sample time of that moment
        let frames: AVAudioFramePosition
    }
    private var items: [Item] = []
    private var gen = 0
    private var eqKey = ""
    private var saveTask: Task<Void, Never>?
    private var tick: Timer?
    private var wantPlay = false

    init() {
        engine.attach(node)
        engine.attach(eq)
        engine.connect(node, to: eq, format: nil)
        engine.connect(eq, to: engine.mainMixerNode, format: nil)
        for b in eq.bands { b.bypass = true }
        setupSession()
        setupRemote()
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.engineReset() }
        }
        tick = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updatePosition() }
        }
        routeChanged(initial: true)
    }

    // MARK: - queue control

    func play(_ tracks: [Track], at i: Int = 0, context: String? = nil, shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }
        ordered = tracks
        self.context = context
        var q = tracks
        var first = min(max(i, 0), tracks.count - 1)
        if shuffled {
            q = shuffledStart(tracks, at: i == 0 ? nil : first)
            first = 0
        }
        shuffle = shuffled
        queue = q
        index = first
        wantPlay = true
        start(at: 0)
    }

    private func shuffledStart(_ tracks: [Track], at i: Int?) -> [Track] {
        var rest = tracks
        var head: [Track] = []
        if let i, rest.indices.contains(i) { head = [rest.remove(at: i)] }
        return head + rest.shuffled()
    }

    func toggleShuffle() {
        guard let cur = current else { shuffle.toggle(); return }
        shuffle.toggle()
        let before = Array(queue[(index + 1)...])
        if shuffle {
            queue = Array(queue[...index]) + before.shuffled()
        } else {
            // back to the original order, continuing after the current track
            if let pos = ordered.firstIndex(of: cur) {
                queue = ordered
                index = pos
            } else {
                queue = [cur] + ordered
                index = 0
            }
        }
        rescheduleNext()
    }

    func cycleRepeat() {
        repeatMode = repeatMode == .off ? .all : repeatMode == .all ? .one : .off
        rescheduleNext()
    }

    func playNext(_ t: Track) {
        guard !queue.isEmpty else { play([t]); return }
        queue.insert(t, at: index + 1)
        rescheduleNext()
    }

    func addToQueue(_ t: Track) {
        guard !queue.isEmpty else { play([t]); return }
        queue.append(t)
        if items.count < 2 { rescheduleNext() }
    }

    func jump(to i: Int) {
        guard queue.indices.contains(i) else { return }
        index = i
        wantPlay = true
        start(at: 0)
    }

    func remove(at i: Int) {
        guard queue.indices.contains(i), i != index else { return }
        queue.remove(at: i)
        if i < index { index -= 1 }
        rescheduleNext()
    }

    func toggle() { playing ? pause() : resume() }

    func pause() {
        wantPlay = false
        node.pause()
        playing = false
        updateNowPlaying()
    }

    func resume() {
        guard current != nil else { return }
        wantPlay = true
        if items.isEmpty {
            start(at: position)
            return
        }
        activate()
        if !engine.isRunning { try? engine.start() }
        node.play()
        playing = true
        updateNowPlaying()
    }

    func next() {
        guard !queue.isEmpty else { return }
        if index + 1 < queue.count {
            index += 1
        } else if repeatMode != .off {
            index = 0
        } else {
            return
        }
        start(at: 0)
    }

    func previous() {
        if position > 3 || index == 0 {
            seek(to: 0)
            return
        }
        index -= 1
        start(at: 0)
    }

    func seek(to t: Double) {
        position = max(0, min(t, max(duration - 0.5, 0)))
        start(at: position)
    }

    // MARK: - scheduling

    private func nextIndex(after i: Int) -> Int? {
        if repeatMode == .one { return i }
        if i + 1 < queue.count { return i + 1 }
        return repeatMode == .all && !queue.isEmpty ? 0 : nil
    }

    /// Start the current track from `t` seconds (downloads it first if needed).
    private func start(at t: Double) {
        gen += 1
        let g = gen
        node.stop()
        items = []
        position = t
        guard let tr = current else { playing = false; return }
        if t == 0 { Self.played(tr.id) }
        buffering = true
        updateNowPlaying()
        Task {
            do {
                var url = try await AudioCache.shared.file(for: tr.id)
                guard g == gen else { return }
                var f: AVAudioFile
                do {
                    f = try AVAudioFile(forReading: url)
                } catch where url.pathExtension == "caf" {
                    // this iOS can't read Opus: from now on take AAC
                    UserDefaults.standard.set(true, forKey: "noCaf")
                    await AudioCache.shared.remove(tr.id)
                    url = try await AudioCache.shared.file(for: tr.id)
                    guard g == gen else { return }
                    f = try AVAudioFile(forReading: url)
                }
                try configure(for: f.processingFormat)
                let rate = f.processingFormat.sampleRate
                let startFrame = min(AVAudioFramePosition(t * rate), max(f.length - 1, 0))
                let frames = f.length - startFrame
                schedule(Item(track: tr, file: f, startFrame: startFrame, nodeStart: 0, frames: frames), gen: g)
                applyGain()
                buffering = false
                if wantPlay {
                    activate()
                    if !engine.isRunning { try engine.start() }
                    node.play()
                    playing = true
                } else {
                    playing = false
                }
                updateNowPlaying()
                scheduleFollowing()
                prefetch()
            } catch {
                guard g == gen else { return }
                buffering = false
                self.error = "Не играет «\(tr.title)»: \(error.localizedDescription)"
                // skip what can't be played, but don't spin through a dead queue
                if let e = error as? ApiError, case .offline = e { playing = false; return }
                if let n = nextIndex(after: index), n != index { index = n; start(at: 0) } else { playing = false }
            }
        }
    }

    private func schedule(_ it: Item, gen g: Int) {
        items.append(it)
        let id = it.track.id
        node.scheduleSegment(it.file, startingFrame: it.startFrame, frameCount: AVAudioFrameCount(it.frames), at: nil,
                             completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finished(id: id, gen: g) }
        }
    }

    /// Put the next track right behind the current one (gapless), if its file is here.
    private func scheduleFollowing() {
        guard items.count == 1, let cur = items.first, let n = nextIndex(after: index), queue.indices.contains(n) else { return }
        let tr = queue[n]
        let g = gen
        Task {
            guard let url = try? await AudioCache.shared.file(for: tr.id), g == gen, items.count == 1,
                  items.first?.track.id == cur.track.id, let f = try? AVAudioFile(forReading: url) else { return }
            // a different sample rate needs the chain rebuilt: that track starts on its own
            guard f.processingFormat == format else { return }
            schedule(Item(track: tr, file: f, startFrame: 0, nodeStart: cur.nodeStart + cur.frames, frames: f.length), gen: g)
        }
    }

    /// The queue changed around the current track: re-plan what plays next.
    private func rescheduleNext() {
        guard items.count > 1, let n = nextIndex(after: index), queue.indices.contains(n), items[1].track.id == queue[n].id else {
            if items.count > 1 { start(at: position) }
            else { scheduleFollowing() }
            return
        }
    }

    private func finished(id: Int64, gen g: Int) {
        guard g == gen, let first = items.first, first.track.id == id else { return }
        items.removeFirst()
        if let it = items.first {
            // the next track is already playing (gapless)
            if let n = nextIndex(after: index) { index = n }
            if queue.indices.contains(index), queue[index].id != it.track.id,
               let k = queue.firstIndex(where: { $0.id == it.track.id }) { index = k }
            Self.played(it.track.id)
            applyGain()
            updateNowPlaying()
            scheduleFollowing()
            prefetch()
            return
        }
        if let n = nextIndex(after: index) {
            index = n
            start(at: 0)
        } else {
            // end of the queue
            playing = false
            wantPlay = false
            position = 0
            index = 0
            items = []
            updateNowPlaying()
        }
    }

    /// "Recently played" and play counts on the PC (best effort).
    private static func played(_ id: Int64) {
        guard !Server.shared.demo else { return }
        Task { _ = try? await Server.shared.data("api/played/\(id)", method: "POST", body: Data("{}".utf8)) }
    }

    private func prefetch() {
        var ids: [Int64] = []
        var i = index
        for _ in 0..<3 {
            guard let n = nextIndex(after: i), n != i else { break }
            ids.append(queue[n].id)
            i = n
        }
        Task { await AudioCache.shared.prefetch(ids) }
    }

    private func configure(for f: AVAudioFormat) throws {
        if format == f, engine.isRunning || !items.isEmpty { return }
        if format != f {
            engine.stop()
            engine.disconnectNodeOutput(node)
            engine.disconnectNodeOutput(eq)
            engine.connect(node, to: eq, format: f)
            engine.connect(eq, to: engine.mainMixerNode, format: f)
            format = f
        }
        engine.prepare()
        if !engine.isRunning { try engine.start() }
    }

    private func updatePosition() {
        guard let it = items.first, node.isPlaying, let nt = node.lastRenderTime, let pt = node.playerTime(forNodeTime: nt) else { return }
        let rate = it.file.processingFormat.sampleRate
        let frame = pt.sampleTime - it.nodeStart + it.startFrame
        position = max(0, min(Double(frame) / rate, it.track.duration))
    }

    /// The engine stopped itself (route or format change): pick up where we were.
    private func engineReset() {
        guard !items.isEmpty else { return }
        let was = playing
        wantPlay = was
        format = nil
        start(at: position)
    }

    // MARK: - sound

    /// Change the EQ: applied at once, saved on the phone and on the PC.
    func updateEq(_ change: (inout PhoneEq) -> Void) {
        change(&peq)
        peq.updated = Date().timeIntervalSince1970
        applyEq()
        let key = eqKey, value = peq
        if let d = try? JSONEncoder().encode(value) { UserDefaults.standard.set(d, forKey: "peq." + key) }
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, !Server.shared.demo else { return }
            let _: Bool? = try? await Server.shared.post("api/peq", query: [URLQueryItem(name: "device", value: key)], body: value)
        }
    }

    func applyPreset(_ p: EqPreset) {
        updateEq { $0.bass = p.bass; $0.treble = p.treble; $0.bands = p.bands }
    }

    func savePreset(named name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        var list = presets.filter { $0.name != n }
        list.append(EqPreset(name: n, bass: peq.bass, treble: peq.treble, bands: peq.bands))
        setPresets(list)
    }

    func deletePreset(_ p: EqPreset) {
        setPresets(presets.filter { $0.name != p.name })
    }

    private func setPresets(_ list: [EqPreset]) {
        presets = list
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: "presets") }
        if Server.shared.demo { return }
        Task { let _: Bool? = try? await Server.shared.post("api/eq/presets", body: list) }
    }

    func loadPresets() async {
        guard !Server.shared.demo, let list: [EqPreset] = try? await Server.shared.get("api/eq/presets") else { return }
        presets = list
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: "presets") }
    }

    /// The PC's tone settings, copied to these headphones.
    func copyFromPC() async {
        struct PC: Codable { let bass: Double; let treble: Double; let bands: [Double]; let normalize: Bool }
        guard let pc: PC = try? await Server.shared.get("api/eq/pc") else { return }
        updateEq { $0.bass = pc.bass; $0.treble = pc.treble; $0.bands = pc.bands; $0.normalize = pc.normalize }
    }

    func pickModel(_ e: AutoEqEntry?) async throws {
        guard let e else { updateEq { $0.model = nil; $0.autoeq = true }; return }
        let prof: AutoEqProfile = try await Server.shared.post("api/eq/model", body: e)
        updateEq { $0.model = prof; $0.autoeq = true }
    }

    private func applyEq() {
        let (filters, preamp) = EqMath.compile(peq, headphones: headphoneProfile)
        for (i, b) in eq.bands.enumerated() {
            guard i < filters.count else { b.bypass = true; continue }
            let f = filters[i]
            switch f.kind {
            case "low_shelf": b.filterType = .lowShelf
            case "high_shelf": b.filterType = .highShelf
            case "low_pass": b.filterType = .lowPass
            case "high_pass": b.filterType = .highPass
            default: b.filterType = .parametric
            }
            b.frequency = Float(min(max(f.freq, 20), 20000))
            b.gain = Float(max(min(f.gain_db, 24), -96))
            // Q → bandwidth in octaves
            let q = max(f.q, 0.1)
            b.bandwidth = Float(max(min(2 * asinh(1 / (2 * q)) / log(2), 5), 0.05))
            b.bypass = false
        }
        self.preamp = preamp
        applyGain()
    }

    private var preamp: Double = 0

    /// Pre-gain against clipping + loudness matching (-14 LUFS, like the PC).
    private func applyGain() {
        var g = preamp
        if peq.normalize, let l = items.first?.track.loudness ?? current?.loudness {
            g += min(-14 - l, 6)
        }
        eq.globalGain = Float(max(min(g, 24), -96))
    }

    private func outputName() -> (String, Bool) {
        let s = AVAudioSession.sharedInstance()
        guard let o = s.currentRoute.outputs.first else { return ("Динамик iPhone", false) }
        switch o.portType {
        case .builtInSpeaker, .builtInReceiver: return ("Динамик iPhone", false)
        case .headphones: return (o.portName == "Headphones" ? "Проводные наушники" : o.portName, true)
        default:
            var n = o.portName
            if n.hasPrefix("LE_") { n.removeFirst(3) }
            for junk in [" - Find My", " – Find My"] where n.hasSuffix(junk) { n.removeLast(junk.count) }
            return (n.trimmingCharacters(in: .whitespaces), true)
        }
    }

    /// Output changed: load its settings (phone first, then the PC if newer)
    /// and find its AutoEQ profile by name.
    private func routeChanged(initial: Bool = false) {
        let (name, isHeadphones) = outputName()
        output = name
        eqKey = name
        if let d = UserDefaults.standard.data(forKey: "peq." + name), let e = try? JSONDecoder().decode(PhoneEq.self, from: d) {
            peq = e
        } else {
            peq = PhoneEq()
        }
        if let d = UserDefaults.standard.data(forKey: "hp." + name), let h = try? JSONDecoder().decode(AutoEqProfile.self, from: d) {
            autoProfile = h
        } else {
            autoProfile = nil
        }
        applyEq()
        if Server.shared.demo {
            autoProfile = isHeadphones ? AutoEqProfile(name: "Apple AirPods Pro", source: "oratory1990", preamp_db: -5,
                                                       filters: [EqFilter(kind: "low_shelf", freq: 105, gain_db: 4, q: 0.7),
                                                                 EqFilter(kind: "peak", freq: 3000, gain_db: -3, q: 2)]) : nil
            peq.bands = [3, 2.5, 1, 0, -1, -0.5, 0, 0.5, 1, 1]
            peq.bass = 6
            applyEq()
            return
        }
        Task {
            let q = [URLQueryItem(name: "device", value: name)]
            // settings saved on the PC (the newer side wins); none anywhere → start from the PC's own EQ
            let fresh = UserDefaults.standard.data(forKey: "peq." + name) == nil
            if let d = try? await Server.shared.data("api/peq", query: q), let e = try? JSONDecoder().decode(PhoneEq.self, from: d),
               e.updated > peq.updated, eqKey == name {
                peq = e
                UserDefaults.standard.set(d, forKey: "peq." + name)
                applyEq()
            } else if fresh, eqKey == name {
                await copyFromPC()
            }
            if isHeadphones, let d = try? await Server.shared.data("api/eq/auto", query: q), eqKey == name {
                autoProfile = try? JSONDecoder().decode(AutoEqProfile.self, from: d)
                if autoProfile != nil { UserDefaults.standard.set(d, forKey: "hp." + name) }
                applyEq()
            }
            await loadPresets()
        }
    }

    // MARK: - system

    private func setupSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [])
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: s, queue: .main) { [weak self] n in
            let type = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap { AVAudioSession.InterruptionType(rawValue: $0) }
            let opts = (n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map { AVAudioSession.InterruptionOptions(rawValue: $0) } ?? []
            Task { @MainActor in
                guard let self else { return }
                if type == .began {
                    if self.playing { self.node.pause(); self.playing = false; self.updateNowPlaying() }
                } else if type == .ended, opts.contains(.shouldResume), self.wantPlay {
                    self.resume()
                }
            }
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: s, queue: .main) { [weak self] n in
            let reason = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap { AVAudioSession.RouteChangeReason(rawValue: $0) }
            Task { @MainActor in
                guard let self else { return }
                // headphones pulled out: stop, like every player does
                if reason == .oldDeviceUnavailable, self.playing { self.pause() }
                self.routeChanged()
            }
        }
    }

    private func activate() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func setupRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: e.positionTime) }
            return .success
        }
    }

    private var artworkFor: Int64?
    private var artwork: MPMediaItemArtwork?

    private func updateNowPlaying() {
        guard let t = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyAlbumTitle: t.album,
            MPMediaItemPropertyPlaybackDuration: t.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        if artworkFor == t.id, let a = artwork { info[MPMediaItemPropertyArtwork] = a }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        if lyricsFor != t.id { loadLyrics(t) }
        if artworkFor != t.id {
            artworkFor = t.id
            artwork = nil
            Task {
                guard let img = await Covers.shared.image(.track(t.id)), current?.id == t.id else { return }
                let a = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                artwork = a
                var i = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                i[MPMediaItemPropertyArtwork] = a
                MPNowPlayingInfoCenter.default().nowPlayingInfo = i
            }
        }
    }

    private func loadLyrics(_ t: Track) {
        lyricsFor = t.id
        lyrics = nil
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("lyrics", isDirectory: true)
        let file = dir.appendingPathComponent("\(t.id).json")
        if let d = try? Data(contentsOf: file), let l = try? JSONDecoder().decode(Lyrics.self, from: d) {
            lyrics = l
            return
        }
        if Server.shared.demo {
            lyrics = Demo.lyrics
            return
        }
        lyricsLoading = true
        Task {
            defer { if lyricsFor == t.id { lyricsLoading = false } }
            guard let d = try? await Server.shared.data("api/lyrics/\(t.id)"), lyricsFor == t.id else { return }
            if let l = try? JSONDecoder().decode(Lyrics.self, from: d) {
                lyrics = l
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? d.write(to: file)
            }
        }
    }

    // MARK: - demo (simulator screenshots)

    func demo(_ tracks: [Track], index i: Int, at t: Double) {
        queue = tracks
        ordered = tracks
        index = i
        position = t
        playing = true
        context = "Любимые треки"
        output = "AirPods Pro"
        if let t = current { loadLyrics(t) }
    }
}
