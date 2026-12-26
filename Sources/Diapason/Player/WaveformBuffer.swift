/// A ring of the newest audio samples, with the playback time of its end.
/// The audio tap gets samples some time before they play, so a reader asks for a playback time.
struct WaveformBuffer: Sendable {
    private var ring: [Float]
    /// The index of the next write.
    private var head = 0
    /// The playback time, in seconds, of the sample after the newest one.
    private var endTime = Double.nan
    private(set) var sampleRate = 44100.0

    /// The default holds 5.9 s at 44.1 kHz and 1.3 s at 192 kHz.
    init(capacity: Int = 1 << 18) {
        ring = [Float](repeating: 0, count: capacity)
    }

    mutating func write(_ samples: some Sequence<Float>, endTime: Double, sampleRate: Double) {
        for sample in samples {
            ring[head] = sample
            head = (head + 1) % ring.count
        }
        self.endTime = endTime
        self.sampleRate = sampleRate
    }

    /// The `count` samples that end at the playback time. Silence when the ring does not hold that time.
    /// If a time is not known, the newest samples.
    func window(endingAt time: Double, count: Int) -> [Float] {
        var back = 0
        if time.isFinite, endTime.isFinite {
            let offset = ((endTime - time) * sampleRate).rounded()
            guard offset >= 0, offset <= Double(ring.count - count) else {
                return [Float](repeating: 0, count: count)
            }
            back = Int(offset)
        }
        let start = ((head - back - count) % ring.count + ring.count) % ring.count

        return (0 ..< count).map { ring[(start + $0) % ring.count] }
    }

    /// Cuts `count` samples that start at the first rising zero crossing, as an oscilloscope trigger does.
    /// A periodic signal then stays in place between frames. Without a crossing, the newest samples.
    static func triggered(_ samples: [Float], count: Int) -> [Float] {
        let last = max(samples.count - count, 0)
        let start = (1 ..< max(last, 1)).first { samples[$0 - 1] < 0 && samples[$0] >= 0 } ?? last

        return Array(samples[start...].prefix(count))
    }
}
