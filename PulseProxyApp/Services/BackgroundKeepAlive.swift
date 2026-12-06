import AVFoundation
import Foundation
import UIKit

/// Keeps the Main App's local HTTP/HTTPS MITM proxy server (`127.0.0.1:9090`) alive in the
/// background while switching to Safari or other apps — the exact proven technique used by
/// open-source iOS capture apps like `wanghongenpin/proxypin`.
final class BackgroundKeepAlive: NSObject, @unchecked Sendable {
    static let shared = BackgroundKeepAlive()

    private let audioSession = AVAudioSession.sharedInstance()
    private var audioPlayer: AVAudioPlayer?
    private var isEnabled = false

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func start() {
        isEnabled = true
        preparePlayerIfNeeded()
        // If already in background, start immediately
        if UIApplication.shared.applicationState == .background {
            activateSilentAudio()
        }
    }

    func stop() {
        isEnabled = false
        audioPlayer?.stop()
        audioPlayer = nil
        try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func preparePlayerIfNeeded() {
        guard audioPlayer == nil else { return }
        do {
            try audioSession.setCategory(.playback, options: [.mixWithOthers])
            let wavData = Self.makeSilentWAVData(durationSeconds: 1, sampleRate: 8000)
            let player = try AVAudioPlayer(data: wavData)
            player.numberOfLoops = -1
            player.volume = 0.0
            player.prepareToPlay()
            audioPlayer = player
        } catch {
            // Best-effort keep-alive
        }
    }

    private func activateSilentAudio() {
        guard isEnabled else { return }
        preparePlayerIfNeeded()
        try? audioSession.setCategory(.playback, options: [.mixWithOthers])
        try? audioSession.setActive(true)
        audioPlayer?.play()
    }

    @objc private func handleDidEnterBackground() {
        guard isEnabled else { return }
        activateSilentAudio()
    }

    @objc private func handleDidBecomeActive() {
        guard isEnabled else { return }
        audioPlayer?.pause()
        try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard isEnabled,
              let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }
        if type == .ended && UIApplication.shared.applicationState == .background {
            activateSilentAudio()
        }
    }

    /// Generates a valid 16-bit mono PCM silent WAV in memory (zero bundled asset required).
    private static func makeSilentWAVData(durationSeconds: Int, sampleRate: Int) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = UInt32(sampleRate * durationSeconds) * UInt32(blockAlign)
        let chunkSize = 36 + dataSize

        var wav = Data(capacity: Int(44 + dataSize))
        wav.append(contentsOf: "RIFF".utf8)
        wav.append(contentsOf: withUnsafeBytes(of: chunkSize.littleEndian) { Array($0) })
        wav.append(contentsOf: "WAVE".utf8)
        wav.append(contentsOf: "fmt ".utf8)
        wav.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) }) // PCM
        wav.append(contentsOf: withUnsafeBytes(of: numChannels.littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: UInt32(sampleRate).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: bitsPerSample.littleEndian) { Array($0) })
        wav.append(contentsOf: "data".utf8)
        wav.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })
        wav.append(Data(count: Int(dataSize)))
        return wav
    }
}
