import AVFoundation
import Foundation

protocol AudioPreviewPlaying: AnyObject {
    func enqueue(sampleBuffer: CMSampleBuffer) throws -> Bool
    func stop()
}

final class AudioPreviewPCMPlayer: AudioPreviewPlaying {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let playbackFormat: AVAudioFormat
    private var converter: AVAudioConverter?
    private var converterInputFormat: AVAudioFormat?

    init() throws {
        guard let playbackFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 2,
            interleaved: false
        ) else { throw AudioPreviewPlaybackError.invalidFormat }
        self.playbackFormat = playbackFormat
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playbackFormat)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            throw AudioPreviewPlaybackError.engineStartFailed
        }
        player.play()
    }

    func stop() {
        player.stop()
        engine.stop()
        converter = nil
        converterInputFormat = nil
    }

    func enqueue(sampleBuffer: CMSampleBuffer) throws -> Bool {
        guard engine.isRunning, player.isPlaying else {
            throw AudioPreviewPlaybackError.engineStopped
        }
        let sampleCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard sampleCount > 0 else { return false }
        guard sampleCount <= Int(Int32.max),
              let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let streamDescription =
                CMAudioFormatDescriptionGetStreamBasicDescription(
                    formatDescription
                ),
              let format = AVAudioFormat(streamDescription: streamDescription),
              format.sampleRate.isFinite, format.sampleRate > 0
        else { throw AudioPreviewPlaybackError.invalidFormat }
        let frameCount = AVAudioFrameCount(sampleCount)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)
        else { throw AudioPreviewPlaybackError.invalidFormat }
        buffer.frameLength = frameCount
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer,
            at: 0,
            frameCount: Int32(frameCount),
            into: buffer.mutableAudioBufferList
        )
        guard status == noErr else { throw AudioPreviewPlaybackError.invalidFormat }

        let inputDescription = format.streamDescription.pointee
        let previousDescription = converterInputFormat?.streamDescription.pointee
        let inputFormatChanged = previousDescription?.mSampleRate != inputDescription.mSampleRate
            || previousDescription?.mChannelsPerFrame != inputDescription.mChannelsPerFrame
            || previousDescription?.mFormatID != inputDescription.mFormatID
            || previousDescription?.mFormatFlags != inputDescription.mFormatFlags
            || previousDescription?.mBytesPerFrame != inputDescription.mBytesPerFrame
            || previousDescription?.mBytesPerPacket != inputDescription.mBytesPerPacket
            || previousDescription?.mBitsPerChannel != inputDescription.mBitsPerChannel
        if converter == nil || inputFormatChanged {
            converter = AVAudioConverter(from: format, to: playbackFormat)
            converterInputFormat = format
        }
        guard let converter else { throw AudioPreviewPlaybackError.invalidFormat }

        let required = ceil(Double(frameCount) * playbackFormat.sampleRate / format.sampleRate) + 32
        guard let capacity = AVAudioFrameCount(exactly: required),
              let playbackBuffer = AVAudioPCMBuffer(pcmFormat: playbackFormat, frameCapacity: capacity)
        else { throw AudioPreviewPlaybackError.invalidFormat }

        var supplied = false
        var conversionError: NSError?
        let conversionStatus = converter.convert(
            to: playbackBuffer,
            error: &conversionError
        ) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        guard conversionError == nil,
              conversionStatus == .haveData || conversionStatus == .inputRanDry
        else { throw AudioPreviewPlaybackError.invalidFormat }
        guard playbackBuffer.frameLength > 0 else { return false }
        player.scheduleBuffer(playbackBuffer)
        return true
    }
}

private enum AudioPreviewPlaybackError: Error {
    case engineStopped
    case engineStartFailed
    case invalidFormat
}
