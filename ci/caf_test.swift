// Can AVAudioFile read Opus in CAF as ffmpeg writes it? (the PC sends Opus to the phone this way)
import AVFoundation
let url = URL(fileURLWithPath: CommandLine.arguments[1])
do {
    let f = try AVAudioFile(forReading: url)
    let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 48000)!
    try f.read(into: buf)
    var peak: Float = 0
    if let ch = buf.floatChannelData { for i in 0..<Int(buf.frameLength) { peak = max(peak, abs(ch[0][i])) } }
    print("CAF-OPUS OK: \(f.fileFormat.settings[AVFormatIDKey] ?? "?") \(f.processingFormat.sampleRate) Hz, \(f.length) frames, read \(buf.frameLength), peak \(peak)")
} catch {
    print("CAF-OPUS FAIL: \(error)")
}
