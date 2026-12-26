import AVFoundation
import MediaToolbox
import Observation
import os

/// Copies the audio of the player items into one WaveformBuffer for each stereo channel, while the
/// analyzer is on. The tap only reads the samples. When the analyzer is off, the items have no tap.
@Observable
@MainActor
final class WaveformTap {
    var isOn: Bool {
        didSet {
            UserDefaults.standard.set(isOn, forKey: "waveform")
            items.allObjects.forEach(apply)
        }
    }

    @ObservationIgnored private let items = NSHashTable<AVPlayerItem>.weakObjects()
    @ObservationIgnored private let buffer = OSAllocatedUnfairLock(initialState: [WaveformBuffer(), WaveformBuffer()])

    init(isOn: Bool = UserDefaults.standard.bool(forKey: "waveform")) {
        self.isOn = isOn
    }

    /// Call for each new player item. The item gets a tap now, or later when the waveform comes on.
    func watch(_ item: AVPlayerItem) {
        items.add(item)
        apply(item)
    }

    /// The samples of one channel that end at the playback time: 0 is left, 1 is right.
    func window(endingAt time: TimeInterval, count: Int, channel: Int = 0) -> [Float] {
        buffer.withLock { $0[channel].window(endingAt: time, count: count) }
    }

    var sampleRate: Double {
        buffer.withLock { $0[0].sampleRate }
    }

    private func apply(_ item: AVPlayerItem) {
        guard isOn else {
            item.audioMix = nil

            return
        }
        Task {
            // The audio track of a stream is known only after its header loads.
            guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first, isOn,
                  let tap = TapState.makeTap(writingTo: buffer)
            else {
                return
            }
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [parameters]
            item.audioMix = mix
        }
    }
}

/// What the tap callbacks keep between calls. The callbacks run on the audio thread.
private final class TapState: @unchecked Sendable {
    let buffer: OSAllocatedUnfairLock<[WaveformBuffer]>
    var format = AudioStreamBasicDescription()

    init(buffer: OSAllocatedUnfairLock<[WaveformBuffer]>) {
        self.buffer = buffer
    }

    /// Makes a tap that writes to the buffer. This function must stay out of the main-actor class:
    /// MediaToolbox calls the callbacks on its own queues, and a main-actor closure stops the process there.
    static func makeTap(writingTo buffer: OSAllocatedUnfairLock<[WaveformBuffer]>) -> MTAudioProcessingTap? {
        let state = Unmanaged.passRetained(TapState(buffer: buffer))
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: state.toOpaque(),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, format in
                TapState.of(tap).format = format.pointee
            },
            unprepare: nil,
            process: { tap, frames, _, bufferList, framesOut, flagsOut in
                var range = CMTimeRange.invalid
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, bufferList, flagsOut, &range, framesOut) == noErr
                else {
                    return
                }
                TapState.of(tap).write(bufferList, frames: framesOut.pointee, endTime: range.end.seconds)
            }
        )
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(
            kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap
        ) == noErr else {
            state.release()

            return nil
        }

        return tap
    }

    static func of(_ tap: MTAudioProcessingTap) -> TapState {
        Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    }

    /// Writes the left and right channels. A mono source goes to the two channels.
    /// AVPlayer gives 32-bit float samples, and other formats are ignored.
    func write(_ bufferList: UnsafeMutablePointer<AudioBufferList>, frames: CMItemCount, endTime: Double) {
        let isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        guard isFloat, frames > 0, !buffers.isEmpty else {
            return
        }
        let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        let channels = interleaved ? max(Int(format.mChannelsPerFrame), 1) : buffers.count
        let sampleRate = format.mSampleRate
        // note: the lock is held for one copy, on the audio thread. Use a lock-free ring if audio drops out.
        // Unchecked: the sample pointers are not Sendable, and they do not leave the closure.
        buffer.withLockUnchecked { rings in
            for index in rings.indices {
                let channel = min(index, channels - 1)
                guard let data = buffers[interleaved ? 0 : channel].mData else {
                    continue
                }
                let samples = data.assumingMemoryBound(to: Float.self)
                let first = interleaved ? channel : 0
                let step = interleaved ? channels : 1
                rings[index].write(
                    stride(from: first, to: first + frames * step, by: step).lazy.map { samples[$0] },
                    endTime: endTime,
                    sampleRate: sampleRate
                )
            }
        }
    }
}
