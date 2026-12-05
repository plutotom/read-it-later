import AVFoundation
import CoreMedia
import ReadingCore

/// One render queue spans chunk boundaries. Network callbacks feed buffers; UI ticks never schedule audio.
@MainActor final class PCMPlaybackTransport: StreamingSpeechTransport {
    private let policy = NarrationAudioSessionPolicy.standard
    private static let sampleRate = CMTimeScale(ListeningPlaybackRate.sourceSampleRate)
    private static let bytesPerFrame = MemoryLayout<Int16>.size
    private var renderer: AVSampleBufferAudioRenderer?
    private var synchronizer: AVSampleBufferRenderSynchronizer?
    private var format: CMAudioFormatDescription?
    private var queueObservers: QueueObservers?
    private var rendererGeneration = UUID()
    private var queuedBuffers: [CMSampleBuffer] = []
    private var clockAnchor: ClockAnchor?

    private struct ClockAnchor {
        let frame: Int64
        let hostTime: CMTime
        let rate: Float

        @MainActor var expectedFrame: Int64 {
            let elapsed = CMClock.hostTimeClock.time - hostTime
            return frame + Int64(max(0, elapsed.seconds) * Double(rate) * Double(PCMPlaybackTransport.sampleRate))
        }
    }

    private final class QueueObservers {
        var tokens: [NSObjectProtocol] = []
        deinit {
            for token in tokens { NotificationCenter.default.removeObserver(token) }
        }
    }
    private struct Segment {
        var bytes = Data(); var scheduled = 0; var finished = false
        var skip: Int; var start: Int64?; var end: Int64?
    }
    private var segments: [Int: Segment] = [:]
    private var order: [Int] = []
    private var scheduling = 0
    private var scheduledFrames: Int64 = 0
    private var playing = false
    private var sessionActive = false
    private var currentRate: Float = 1
    private var playbackError: String?
    var onRenderChange: (@MainActor () -> Void)?

    var failureMessage: String? { playbackError ?? renderer?.error?.localizedDescription }

    private var clockFrame: Int64 {
        guard let synchronizer else { return 0 }
        let current = Self.sourceFrame(at: synchronizer.currentTime())
        guard let clockAnchor else { return current }
        // The renderer applies the new time asynchronously. Until it catches up, do
        // not use the old, potentially past-the-end position to schedule or stop audio.
        let expected = clockAnchor.expectedFrame
        if current >= clockAnchor.frame, current <= expected {
            self.clockAnchor = nil
            return current
        }
        return clockAnchor.frame
    }

    private static func sourceFrame(at time: CMTime) -> Int64 {
        max(0, time.convertScale(sampleRate, method: .roundTowardZero).value)
    }

    private var frame: Int64 { min(scheduledFrames, clockFrame) }
    var renderIndex: Int? {
        let time = frame
        for index in order {
            guard let value = segments[index], let start = value.start else { continue }
            if let end = value.end, time >= end { continue }
            if time >= start { return index }
        }
        // Retain the last section until controller observes final completion.
        return order.first(where: { segments[$0]?.start == nil }) ?? order.last
    }
    var position: TimeInterval {
        guard let index = renderIndex, let segment = segments[index], let start = segment.start else { return 0 }
        return Double(max(0, frame - start) + Int64(segment.skip / Self.bytesPerFrame)) / ListeningPlaybackRate.sourceSampleRate
    }
    var ended: Bool {
        guard let index = order.last, let end = segments[index]?.end else { return false }
        return frame >= end
    }
    var waitingForAudio: Bool { !ended && frame >= scheduledFrames }
    func begin(index: Int, at time: TimeInterval) throws {
        guard segments[index] == nil else { return }
        guard time.isFinite, time >= 0 else { throw SpeechError.invalidResponse }
        segments[index] = Segment(skip: Int(time * ListeningPlaybackRate.sourceSampleRate) * Self.bytesPerFrame); order.append(index); order.sort()
        try flush()
    }
    func append(_ data: Data, index: Int) throws {
        guard var segment = segments[index], !segment.finished, segment.bytes.count + data.count <= 20_000_000 else { throw SpeechError.invalidResponse }
        segment.bytes.append(data); segments[index] = segment; try flush()
    }
    func finish(index: Int) throws {
        guard var segment = segments[index], !segment.finished, !segment.bytes.isEmpty, segment.bytes.count % Self.bytesPerFrame == 0 else { throw SpeechError.invalidResponse }
        segment.finished = true
        segment.skip = min(segment.skip, max(0, segment.bytes.count - Self.bytesPerFrame))
        segments[index] = segment; try flush()
    }
    private func flush() throws {
        let current = clockFrame
        let underrunFrame = current > scheduledFrames ? scheduledFrames : nil
        prunePlayedBuffers(through: min(current, scheduledFrames))
        try schedulePending()
        updatePlaybackRate(anchoredAt: underrunFrame)
    }

    private func prunePlayedBuffers(through frame: Int64) {
        let consumed = queuedBuffers.prefix {
            Self.sourceFrame(at: $0.presentationTimeStamp) + Int64($0.numSamples) <= frame
        }.count
        queuedBuffers.removeFirst(consumed)
    }

    private func schedulePending() throws {
        guard let renderer, let format else { return }
        while scheduling < order.count {
            let index = order[scheduling]
            guard var segment = segments[index] else { return }
            if segment.bytes.count <= segment.skip && !segment.finished { return }
            if segment.start == nil { segment.start = scheduledFrames; segment.scheduled = segment.skip }
            let available = segment.bytes.count - segment.bytes.count % Self.bytesPerFrame
            while segment.scheduled < available {
                let count = min(Int(Self.sampleRate), (available - segment.scheduled) / Self.bytesPerFrame)
                let buffer = try sampleBuffer(for: segment, frameCount: count, format: format)
                renderer.enqueue(buffer)
                queuedBuffers.append(buffer)
                scheduledFrames += Int64(count)
                segment.scheduled += count * Self.bytesPerFrame
            }
            if segment.finished { segment.end = scheduledFrames; segment.bytes = Data(); scheduling += 1 }
            segments[index] = segment
            if !segment.finished { break }
        }
    }

    private func sampleBuffer(for segment: Segment, frameCount: Int, format: CMAudioFormatDescription) throws -> CMSampleBuffer {
        let byteCount = frameCount * Self.bytesPerFrame
        var block: CMBlockBuffer?
        let allocation = CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: byteCount,
            blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
            dataLength: byteCount, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        )
        guard allocation == noErr, let block else { throw SpeechError.invalidResponse }
        let copy = segment.bytes.withUnsafeBytes { bytes in
            CMBlockBufferReplaceDataBytes(
                with: bytes.baseAddress!.advanced(by: segment.scheduled),
                blockBuffer: block, offsetIntoDestination: 0, dataLength: byteCount
            )
        }
        guard copy == noErr else { throw SpeechError.invalidResponse }
        var sample: CMSampleBuffer?
        let status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: frameCount,
            presentationTimeStamp: CMTime(value: scheduledFrames, timescale: Self.sampleRate),
            packetDescriptions: nil, sampleBufferOut: &sample
        )
        guard status == noErr, let sample else { throw SpeechError.invalidResponse }
        return sample
    }

    private func ensureRenderer() throws {
        guard renderer == nil, policy.shouldCreateAudioGraph(for: .play) else { return }
        // The provider and offline cache both supply 24 kHz little-endian signed PCM.
        guard let pcm = AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: Double(Self.sampleRate), channels: 1, interleaved: true
        ) else { throw SpeechError.invalidResponse }
        var description = pcm.streamDescription.pointee
        var format: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &description, layoutSize: 0, layout: nil,
            magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format
        )
        guard status == noErr, let format else { throw SpeechError.invalidResponse }

        let renderer = AVSampleBufferAudioRenderer()
        renderer.audioTimePitchAlgorithm = .timeDomain
        let synchronizer = AVSampleBufferRenderSynchronizer()
        synchronizer.delaysRateChangeUntilHasSufficientMediaData = false
        synchronizer.addRenderer(renderer)
        synchronizer.setRate(0, time: .zero)
        self.format = format
        self.renderer = renderer
        self.synchronizer = synchronizer
        observeQueueChanges(for: renderer)
    }

    private func observeQueueChanges(for renderer: AVSampleBufferAudioRenderer) {
        let generation = rendererGeneration
        let observers = QueueObservers()
        for name in [Notification.Name.AVSampleBufferAudioRendererWasFlushedAutomatically,
                     .AVSampleBufferAudioRendererOutputConfigurationDidChange] {
            let token = NotificationCenter.default.addObserver(forName: name, object: renderer, queue: nil) { [weak self] notification in
                let flushTime = (notification.userInfo?[AVSampleBufferAudioRendererFlushTimeKey] as? NSValue)?.timeValue
                Task { @MainActor [weak self] in
                    guard let self, self.rendererGeneration == generation else { return }
                    self.restoreQueue(from: flushTime)
                }
            }
            observers.tokens.append(token)
        }
        queueObservers = observers
    }

    private func restoreQueue(from flushTime: CMTime?) {
        guard let renderer, let synchronizer else { return }
        let current = frame
        let flushedFrame = flushTime.flatMap { $0.isNumeric ? Self.sourceFrame(at: $0) : nil } ?? current
        let firstAvailable = queuedBuffers.first.map { Self.sourceFrame(at: $0.presentationTimeStamp) } ?? scheduledFrames
        let resumeFrame = max(firstAvailable, min(flushedFrame, current))
        synchronizer.setRate(0, time: .invalid)
        // Serialize this flush and re-enqueue with incoming packets on the main actor.
        renderer.flush()
        prunePlayedBuffers(through: resumeFrame)
        for buffer in queuedBuffers {
            let skip = max(0, resumeFrame - Self.sourceFrame(at: buffer.presentationTimeStamp))
            if skip == 0 {
                renderer.enqueue(buffer)
            } else {
                let range = CFRange(location: Int(skip), length: buffer.numSamples - Int(skip))
                var suffix: CMSampleBuffer?
                let status = CMSampleBufferCopySampleBufferForRange(
                    allocator: nil, sampleBuffer: buffer, sampleRange: range, sampleBufferOut: &suffix
                )
                guard status == noErr, let suffix else {
                    playbackError = SpeechError.invalidResponse.localizedDescription
                    onRenderChange?()
                    return
                }
                renderer.enqueue(suffix)
            }
        }
        updatePlaybackRate(anchoredAt: resumeFrame)
        onRenderChange?()
    }

    private func activateSession() throws {
        guard !sessionActive, policy.shouldActivate(for: .play) else { return }
        let session = AVAudioSession.sharedInstance()
        // Playback already supports AirPlay and A2DP. Their explicit options
        // are for playAndRecord and can fail with paramErr (-50) on iPhone.
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
        sessionActive = true
    }
    private func updatePlaybackRate(anchoredAt anchor: Int64? = nil) {
        guard let synchronizer else { return }
        let position = anchor ?? frame
        let rate = playing && position < scheduledFrames ? currentRate : 0
        if anchor != nil || (clockAnchor != nil && synchronizer.rate != rate) {
            let hostTime = CMClock.hostTimeClock.time
            clockAnchor = ClockAnchor(frame: position, hostTime: hostTime, rate: rate)
            synchronizer.setRate(rate, time: CMTime(value: position, timescale: Self.sampleRate), atHostTime: hostTime)
        } else if synchronizer.rate != rate {
            synchronizer.setRate(rate, time: .invalid)
        }
    }

    func play(rate: Double) {
        currentRate = Float(ListeningPlaybackRate(rate).value)
        playing = true
        do {
            try activateSession()
            try ensureRenderer()
            try flush()
        } catch {
            playbackError = error.localizedDescription
        }
    }
    func pause() {
        playing = false
        updatePlaybackRate()
    }
    func unload() {
        pause()
        rendererGeneration = UUID()
        queueObservers = nil
        renderer?.flush()
        renderer = nil
        synchronizer = nil
        format = nil
        segments = [:]; order = []; scheduling = 0
        scheduledFrames = 0; playbackError = nil
        queuedBuffers.removeAll()
        clockAnchor = nil
        if sessionActive, policy.shouldDeactivate(for: .unload) {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            sessionActive = false
        }
    }
    func load(_ response: SpeechResponse, at time: TimeInterval) throws {
        guard case .encoded(let data, let type) = response.audio, type == "audio/pcm" else { throw SpeechError.unsupportedAudio }
        unload(); try begin(index: 0, at: time); try append(data, index: 0); try finish(index: 0)
    }
    func seek(to time: TimeInterval) { /* Controller rebuilds the selected section from the cached PCM. */ }
}
