import Foundation

/// 10-band peaking EQ (RBJ biquads, transposed direct form II), run on the tap's real-time thread.
/// Coefficients live in two banks: the main thread fills the idle one, then flips `active`.
final class Equalizer {
    static let frequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let maxDB: Float = 12
    static let presets: [(name: String, gains: [Float])] = [
        ("Flat", [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("Bass", [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        ("Voice", [-3, -2, -1, 0, 2, 4, 4, 2, 0, -1]),
        ("Treble", [0, 0, 0, 0, 0, 0, 2, 4, 5, 6]),
    ]
    static func isFlat(_ gains: [Float]) -> Bool { gains.allSatisfy { $0 == 0 } }

    private static let bands = 10, stride = 5   // b0 b1 b2 a1 a2
    // Per bank: band count (as Float), preamp, then bands * stride coefficients.
    private static let bankSize = 2 + bands * stride
    private let banks = UnsafeMutablePointer<Float>.allocate(capacity: 2 * bankSize)
    private let active = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    /// z1 z2 per band per channel (stereo).
    private let state = UnsafeMutablePointer<Float>.allocate(capacity: bands * 2 * 2)

    init() {
        banks.initialize(repeating: 0, count: 2 * Self.bankSize)
        banks[1] = 1; banks[Self.bankSize + 1] = 1   // no band, unity preamp
        state.initialize(repeating: 0, count: Self.bands * 4)
        active.pointee = 0
    }

    deinit { banks.deallocate(); active.deallocate(); state.deallocate() }

    /// Main thread. Bands at 0 dB are skipped; boosts are offset by a preamp so they don't clip.
    // ponytail: flipping banks while a fast drag writes twice within one buffer can glitch one buffer; add a seqlock if heard.
    func set(_ gains: [Float], sampleRate: Float) {
        let next = 1 - active.pointee
        let bank = banks + Int(next) * Self.bankSize
        var n = 0
        for (f, db) in zip(Self.frequencies, gains) where db != 0 && f < sampleRate * 0.45 {
            let a = powf(10, db / 40), w0 = 2 * .pi * f / sampleRate
            let alpha = sinf(w0) / (2 * 1.41), c = cosf(w0)
            let a0 = 1 + alpha / a
            let k = bank + 2 + n * Self.stride
            k[0] = (1 + alpha * a) / a0
            k[1] = -2 * c / a0
            k[2] = (1 - alpha * a) / a0
            k[3] = -2 * c / a0
            k[4] = (1 - alpha / a) / a0
            n += 1
        }
        bank[0] = Float(n)
        bank[1] = powf(10, -max(gains.max() ?? 0, 0) / 20)
        active.pointee = next
    }

    /// Real-time thread: filters one stereo frame in place.
    @inline(__always) func process(_ l: inout Float, _ r: inout Float) {
        let bank = banks + Int(active.pointee) * Self.bankSize
        let n = Int(bank[0])
        for b in 0..<n {
            let k = bank + 2 + b * Self.stride, z = state + b * 4
            let yl = k[0] * l + z[0]
            z[0] = k[1] * l - k[3] * yl + z[1]
            z[1] = k[2] * l - k[4] * yl
            let yr = k[0] * r + z[2]
            z[2] = k[1] * r - k[3] * yr + z[3]
            z[3] = k[2] * r - k[4] * yr
            l = yl; r = yr
        }
        l *= bank[1]; r *= bank[1]
    }
}
