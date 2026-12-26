import AVFoundation
@testable import Diapason
import Testing

@Suite("WaveformTap")
@MainActor
struct WaveformTapTests {
    /// The tap must be on each item from the start, also with the analyzer off: a tap that comes or
    /// goes while a song plays stops the audio for a moment.
    @Test("the tap gives the samples of an item that plays, with the analyzer on or off", arguments: [true, false])
    func tapsPlayingItem(isOn: Bool) async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try Self.writeSine(to: url, seconds: 10)
        let tap = WaveformTap(isOn: isOn)
        let item = AVPlayerItem(url: url)
        tap.watch(item)
        let player = AVPlayer(playerItem: item)
        // The tap is before the volume, so the test makes no sound.
        player.volume = 0
        player.play()
        defer { player.pause() }
        var heard = false
        for _ in 0 ..< 100 where !heard {
            try await Task.sleep(for: .milliseconds(50))
            let time = player.currentTime().seconds
            // The file is mono, so the right channel is a copy of the left channel.
            heard = (0 ... 1).allSatisfy { channel in
                tap.window(endingAt: time, count: 1024, channel: channel).contains { $0 != 0 }
            }
        }
        #expect(heard)
        #expect(tap.sampleRate == 44100)
    }

    private static func writeSine(to url: URL, seconds: Double) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let frames = AVAudioFrameCount(seconds * format.sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let samples = try #require(buffer.floatChannelData?[0])
        for frame in 0 ..< Int(frames) {
            samples[frame] = sin(2 * .pi * 440 * Float(frame) / Float(format.sampleRate)) / 2
        }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }
}
