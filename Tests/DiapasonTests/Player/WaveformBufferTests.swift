@testable import Diapason
import Testing

@Suite("WaveformBuffer")
struct WaveformBufferTests {
    /// Ten samples per second, so sample n plays at n / 10 seconds.
    private func buffer(capacity: Int = 16, writing chunks: [Range<Int>]) -> WaveformBuffer {
        var buffer = WaveformBuffer(capacity: capacity)
        for chunk in chunks {
            buffer.write(chunk.map(Float.init), endTime: Double(chunk.upperBound) / 10, sampleRate: 10)
        }

        return buffer
    }

    @Test("window returns the samples that end at the playback time")
    func windowAtTime() {
        #expect(buffer(writing: [0 ..< 10]).window(endingAt: 0.5, count: 3) == [2, 3, 4])
    }

    @Test("window reads across the wrap of the ring")
    func windowAcrossWrap() {
        #expect(buffer(capacity: 8, writing: [0 ..< 6, 6 ..< 12]).window(endingAt: 1.2, count: 4) == [8, 9, 10, 11])
    }

    @Test("window is silent when the time is outside the buffered audio")
    func windowOutsideRange() {
        let buffer = buffer(writing: [0 ..< 10])
        #expect(buffer.window(endingAt: 5, count: 3) == [0, 0, 0])
        #expect(buffer.window(endingAt: -5, count: 3) == [0, 0, 0])
    }

    @Test("window returns the newest samples when the time is unknown")
    func windowWithoutTime() {
        #expect(buffer(writing: [0 ..< 10]).window(endingAt: .nan, count: 2) == [8, 9])
    }

    @Test("triggered starts at the first rising zero crossing")
    func triggered() {
        #expect(WaveformBuffer.triggered([1, -1, 1, 2, 3], count: 2) == [1, 2])
    }

    @Test("triggered returns the newest samples when there is no crossing")
    func triggeredWithoutCrossing() {
        #expect(WaveformBuffer.triggered([1, 2, 3, 4], count: 2) == [3, 4])
    }
}
