import Foundation

/// A headphone correction from AutoEQ (found on the PC).
struct AutoEqProfile: Codable, Hashable {
    let name: String
    let source: String
    let preamp_db: Double
    let filters: [EqFilter]
}

/// AutoEQ search result.
struct AutoEqEntry: Codable, Hashable, Identifiable {
    let name: String
    let source: String
    let rig: String?
    let path: String
    var id: String { path }
}

/// Tone preset, the same format the PC uses (shared both ways).
struct EqPreset: Codable, Hashable, Identifiable {
    var name: String
    var bass: Double
    var treble: Double
    var bands: [Double]
    var id: String { name }

    static let builtin: [EqPreset] = [
        EqPreset(name: "Ровно", bass: 0, treble: 0, bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EqPreset(name: "Бас+", bass: 4, treble: 0, bands: [1.5, 1, 0, 0, 0, 0, 0, 0, 0, 0]),
        EqPreset(name: "Глубокий бас", bass: 6, treble: 0, bands: [3, 2, 0, -0.5, -0.5, 0, 0, 0, 0, 0]),
        EqPreset(name: "Фонк / рэп", bass: 6, treble: 1, bands: [3, 2.5, 1, 0, -1, -0.5, 0, 0.5, 1, 1]),
        EqPreset(name: "Клубный V", bass: 4, treble: 3, bands: [1, 0.5, 0, -1, -2, -2, -1, 0, 1, 1]),
        EqPreset(name: "Вокал", bass: -1, treble: 0, bands: [-1, -1, -0.5, 0, 1, 2, 2.5, 1.5, 0, 0]),
        EqPreset(name: "Детали", bass: 0, treble: 3, bands: [0, 0, 0, 0, 0, 0, 0.5, 1.5, 2, 1.5]),
        EqPreset(name: "Тёплый", bass: 2, treble: -2, bands: [0, 0.5, 1, 1, 0.5, 0, -0.5, -1, -1, -1]),
        EqPreset(name: "Тихо, ночью", bass: 5, treble: 3, bands: [2, 1, 0, 0, 0, 0, 0, 0.5, 1, 1.5]),
    ]
}

/// The phone's sound settings for one output (headphones), kept on the
/// phone and on the PC.
struct PhoneEq: Codable, Equatable {
    var enabled = true
    var autoeq = true
    var normalize = true
    var bass: Double = 0
    var treble: Double = 0
    var bands: [Double] = Array(repeating: 0, count: 10)
    /// Picked by hand; nil = found by the headphones' name
    var model: AutoEqProfile?
    /// When it was changed (seconds since 1970), the newer side wins
    var updated: Double = 0

    func matches(_ p: EqPreset) -> Bool {
        abs(bass - p.bass) < 0.01 && abs(treble - p.treble) < 0.01 && zip(bands, p.bands).allSatisfy { abs($0 - $1) < 0.01 }
    }
}

/// The same chain as Tovibe on the PC: headphone correction → bass shelf →
/// treble shelf → 10 peaks, then the whole thing pulled down by its
/// highest boost so it never clips.
enum EqMath {
    static let bandFreqs: [Double] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandLabels = ["31", "62", "125", "250", "500", "1к", "2к", "4к", "8к", "16к"]
    static let freqs: [Double] = (0..<200).map { 20 * pow(1000, Double($0) / 199) }

    static func userFilters(_ e: PhoneEq) -> [EqFilter] {
        var f = [
            EqFilter(kind: "low_shelf", freq: 105, gain_db: e.bass, q: 0.7),
            EqFilter(kind: "high_shelf", freq: 8000, gain_db: e.treble, q: 0.7),
        ]
        for (i, fr) in bandFreqs.enumerated() {
            f.append(EqFilter(kind: "peak", freq: fr, gain_db: i < e.bands.count ? e.bands[i] : 0, q: 1.41))
        }
        return f
    }

    static func compile(_ e: PhoneEq, headphones: AutoEqProfile?) -> (filters: [EqFilter], preamp: Double) {
        guard e.enabled else { return ([], 0) }
        var f: [EqFilter] = []
        if e.autoeq, let h = headphones { f += h.filters }
        f += userFilters(e)
        let peak = response(f).max() ?? 0
        return (f, -max(peak, 0))
    }

    /// Summed response in dB at `freqs`.
    static func response(_ filters: [EqFilter], fs: Double = 48000) -> [Double] {
        var out = [Double](repeating: 0, count: freqs.count)
        for flt in filters where abs(flt.gain_db) > 0.001 || flt.kind == "low_pass" || flt.kind == "high_pass" {
            let c = coefs(flt, fs: fs)
            for (i, f) in freqs.enumerated() {
                out[i] += magDb(c, w: 2 * .pi * f / fs)
            }
        }
        return out
    }

    private struct C { var b0, b1, b2, a0, a1, a2: Double }

    private static func coefs(_ f: EqFilter, fs: Double) -> C {
        let a = pow(10, f.gain_db / 40)
        let w0 = 2 * .pi * min(f.freq, fs * 0.49) / fs
        let cs = cos(w0), sn = sin(w0)
        let alpha = sn / (2 * max(f.q, 0.05))
        let sa = 2 * sqrt(a) * alpha
        switch f.kind {
        case "low_shelf":
            return C(b0: a * ((a + 1) - (a - 1) * cs + sa), b1: 2 * a * ((a - 1) - (a + 1) * cs), b2: a * ((a + 1) - (a - 1) * cs - sa),
                     a0: (a + 1) + (a - 1) * cs + sa, a1: -2 * ((a - 1) + (a + 1) * cs), a2: (a + 1) + (a - 1) * cs - sa)
        case "high_shelf":
            return C(b0: a * ((a + 1) + (a - 1) * cs + sa), b1: -2 * a * ((a - 1) + (a + 1) * cs), b2: a * ((a + 1) + (a - 1) * cs - sa),
                     a0: (a + 1) - (a - 1) * cs + sa, a1: 2 * ((a - 1) - (a + 1) * cs), a2: (a + 1) - (a - 1) * cs - sa)
        case "low_pass":
            return C(b0: (1 - cs) / 2, b1: 1 - cs, b2: (1 - cs) / 2, a0: 1 + alpha, a1: -2 * cs, a2: 1 - alpha)
        case "high_pass":
            return C(b0: (1 + cs) / 2, b1: -(1 + cs), b2: (1 + cs) / 2, a0: 1 + alpha, a1: -2 * cs, a2: 1 - alpha)
        default:
            return C(b0: 1 + alpha * a, b1: -2 * cs, b2: 1 - alpha * a, a0: 1 + alpha / a, a1: -2 * cs, a2: 1 - alpha / a)
        }
    }

    private static func magDb(_ c: C, w: Double) -> Double {
        // |b0 + b1 e^-jw + b2 e^-2jw| / |a0 + a1 e^-jw + a2 e^-2jw|
        let c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w)
        let nr = c.b0 + c.b1 * c1 + c.b2 * c2, ni = -(c.b1 * s1 + c.b2 * s2)
        let dr = c.a0 + c.a1 * c1 + c.a2 * c2, di = -(c.a1 * s1 + c.a2 * s2)
        let num = nr * nr + ni * ni, den = dr * dr + di * di
        guard num > 0, den > 0 else { return 0 }
        return 10 * log10(num / den)
    }
}
