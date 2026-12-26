import Accelerate

/// Frequency and level analysis of a block of samples, for the analyzer.
/// Each result is a level from 0 to 1 on a dB scale.
enum Spectrum {
    /// The FFT size. A larger block gives better resolution in the bass, and a slower response.
    static let size = 4096
    private static let log2Size = vDSP_Length(12)
    private static let window = vDSP.window(
        ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false
    )
    // Unsafe is correct here: an FFT setup does not change after its creation, and vDSP permits shared use.
    private nonisolated(unsafe) static let fft = vDSP.FFT(log2n: log2Size, radix: .radix2, ofType: DSPSplitComplex.self)

    /// The edges of `count` bands with equal width on a logarithmic scale, in Hz.
    static func edges(count: Int, sampleRate: Double) -> [Double] {
        let low = 30.0
        let high = min(20000, sampleRate / 2)

        return (0 ... count).map { low * pow(high / low, Double($0) / Double(count)) }
    }

    /// The level of each band, for a block of `size` samples. Each band shows its loudest FFT bin.
    static func bands(_ samples: [Float], sampleRate: Double, count: Int) -> [Float] {
        guard samples.count == size, let magnitudes = magnitudes(samples) else {
            return [Float](repeating: 0, count: count)
        }
        let binWidth = sampleRate / Double(size)
        let edges = edges(count: count, sampleRate: sampleRate)
        let lastBin = magnitudes.count - 1

        return (0 ..< count).map { band in
            let first = min(Int(edges[band] / binWidth), lastBin)
            let last = min(max(first, Int((edges[band + 1] / binWidth).rounded(.up)) - 1), lastBin)

            return unit(magnitudes[first ... last].max() ?? 0, floor: -80)
        }
    }

    /// The peak level and the RMS level of a block.
    static func level(_ samples: [Float]) -> (peak: Float, rms: Float) {
        guard !samples.isEmpty else {
            return (0, 0)
        }

        return (unit(vDSP.maximumMagnitude(samples), floor: -60), unit(vDSP.rootMeanSquare(samples), floor: -60))
    }

    /// Maps an amplitude to 0...1: 0 at the floor (in dB) and below, 1 at full scale.
    private static func unit(_ amplitude: Float, floor: Float) -> Float {
        guard amplitude > 0 else {
            return 0
        }

        return max(0, min(1, 1 - 20 * log10(amplitude) / floor))
    }

    /// The amplitude of each FFT bin. A full-scale tone gives 1.
    private static func magnitudes(_ samples: [Float]) -> [Float]? {
        guard let fft else {
            return nil
        }
        let half = size / 2
        let windowed = vDSP.multiply(samples, window)
        var real = [Float](repeating: 0, count: half)
        var imaginary = [Float](repeating: 0, count: half)
        var magnitudes = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { realPointer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryPointer in
                guard let realp = realPointer.baseAddress, let imagp = imaginaryPointer.baseAddress else {
                    return
                }
                var split = DSPSplitComplex(realp: realp, imagp: imagp)
                // The real FFT reads the block as pairs: even samples are real parts, odd samples are imaginary.
                windowed.withUnsafeBytes {
                    vDSP.convert(
                        interleavedComplexVector: Array($0.bindMemory(to: DSPComplex.self)),
                        toSplitComplexVector: &split
                    )
                }
                fft.forward(input: split, output: &split)
                vDSP.absolute(split, result: &magnitudes)
            }
        }

        // The vDSP real FFT gives two times the DFT, and the Hann window halves a tone: size / 2 in total.
        return vDSP.divide(magnitudes, Float(half))
    }
}
