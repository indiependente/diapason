import SwiftUI

/// A live view of the audio that plays now: a waveform, a spectrum, and level meters for left and right.
struct AnalyzerView: View {
    @Environment(Player.self) private var player

    var body: some View {
        TimelineView(.animation(paused: !player.isPlaying)) { _ in
            let time = player.preciseTime
            let left = player.waveform.window(endingAt: time, count: Spectrum.size, channel: 0)
            let right = player.waveform.window(endingAt: time, count: Spectrum.size, channel: 1)
            let mono = zip(left, right).map { ($0 + $1) / 2 }
            HStack(spacing: 16) {
                waveform(WaveformBuffer.triggered(Array(left.suffix(2048)), count: 1024))
                spectrum(Spectrum.bands(mono, sampleRate: player.waveform.sampleRate, count: 48))
                // The meters show the newest 1024 samples: about 23 ms at 44.1 kHz.
                meters([left, right].map { Spectrum.level(Array($0.suffix(1024))) })
                    .frame(width: 20)
            }
        }
        .frame(height: 72)
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func waveform(_ samples: [Float]) -> some View {
        Canvas { context, size in
            guard samples.count > 1 else {
                return
            }
            var path = Path()
            for (index, sample) in samples.enumerated() {
                let point = CGPoint(
                    x: size.width * CGFloat(index) / CGFloat(samples.count - 1),
                    y: size.height / 2 * (1 - CGFloat(max(-1, min(1, sample))))
                )
                if index == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
            context.stroke(path, with: .color(.accentColor), lineWidth: 1)
        }
        .signalAccessibility("Waveform", identifier: "waveform", hasSignal: samples.contains { $0 != 0 })
    }

    private func spectrum(_ bands: [Float]) -> some View {
        Canvas { context, size in
            let width = size.width / CGFloat(max(bands.count, 1))
            for (index, level) in bands.enumerated() {
                let height = max(size.height * CGFloat(level), 1)
                let bar = CGRect(x: CGFloat(index) * width, y: size.height - height, width: width - 1, height: height)
                context.fill(Path(bar), with: .color(.accentColor))
            }
        }
        .signalAccessibility("Spectrum", identifier: "spectrum", hasSignal: bands.contains { $0 > 0 })
    }

    /// One vertical bar for each channel. The bar is the RMS level, and the line is the peak level.
    private func meters(_ levels: [(peak: Float, rms: Float)]) -> some View {
        Canvas { context, size in
            let width = size.width / CGFloat(max(levels.count, 1))
            for (index, level) in levels.enumerated() {
                let left = CGFloat(index) * width
                let rms = size.height * CGFloat(level.rms)
                let peak = size.height * (1 - CGFloat(level.peak))
                context.fill(
                    Path(CGRect(x: left, y: 0, width: width - 2, height: size.height)),
                    with: .color(.gray.opacity(0.2))
                )
                context.fill(
                    Path(CGRect(x: left, y: size.height - rms, width: width - 2, height: rms)),
                    with: .color(.accentColor)
                )
                // A peak at full scale can be a clipped sample.
                context.fill(
                    Path(CGRect(x: left, y: peak, width: width - 2, height: 1.5)),
                    with: .color(level.peak >= 1 ? .red : .primary)
                )
            }
        }
        .signalAccessibility("Level meters", identifier: "levelMeters", hasSignal: levels.contains { $0.peak > 0 })
    }
}

private extension View {
    /// Makes a canvas one accessibility element that says if it shows audio.
    func signalAccessibility(_ label: String, identifier: String, hasSignal: Bool) -> some View {
        accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(hasSignal ? "Signal" : "Silent")
            .accessibilityIdentifier(identifier)
    }
}
