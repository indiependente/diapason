@testable import Diapason
import Foundation
import Testing

@Suite("Spectrum")
struct SpectrumTests {
    private let sampleRate = 44100.0

    private func sine(_ frequency: Double, amplitude: Float) -> [Float] {
        (0 ..< Spectrum.size).map { amplitude * Float(sin(2 * .pi * frequency * Double($0) / sampleRate)) }
    }

    @Test("the loudest band is the band of the tone, at the level of the tone")
    func bandsOfTone() throws {
        let bands = Spectrum.bands(sine(1000, amplitude: 0.5), sampleRate: sampleRate, count: 48)
        let edges = Spectrum.edges(count: 48, sampleRate: sampleRate)
        let expected = try #require(edges.lastIndex { $0 <= 1000 })
        #expect(bands.count == 48)
        #expect(bands.firstIndex(of: bands.max() ?? 0) == expected)
        // Half scale is -6 dB. The floor of the spectrum is -80 dB, so the level is near 74 / 80.
        #expect(abs(bands[expected] - 0.925) < 0.02)
        #expect(bands[0] < 0.5)
    }

    @Test("silence gives empty bands and empty levels")
    func silence() {
        let silence = [Float](repeating: 0, count: Spectrum.size)
        #expect(Spectrum.bands(silence, sampleRate: sampleRate, count: 8) == [Float](repeating: 0, count: 8))
        #expect(Spectrum.level(silence).peak == 0)
        #expect(Spectrum.level(silence).rms == 0)
    }

    @Test("bands are empty when the block does not have the FFT size")
    func wrongSize() {
        #expect(Spectrum.bands([1, 2, 3], sampleRate: sampleRate, count: 4) == [0, 0, 0, 0])
    }

    @Test("a full-scale tone has a peak of 0 dB and an RMS of -3 dB")
    func levelOfTone() {
        let level = Spectrum.level(sine(1000, amplitude: 1))
        // The floor of the meters is -60 dB.
        #expect(abs(level.peak - 1) < 0.01)
        #expect(abs(level.rms - 57.0 / 60) < 0.01)
    }

    @Test("band edges go from 30 Hz to 20 kHz, or to half the sample rate")
    func bandEdges() {
        let edges = Spectrum.edges(count: 4, sampleRate: sampleRate)
        #expect(edges.count == 5)
        #expect(abs(edges[0] - 30) < 0.001)
        #expect(abs(edges[4] - 20000) < 0.001)
        #expect(abs((Spectrum.edges(count: 4, sampleRate: 22050).last ?? 0) - 11025) < 0.001)
    }
}
