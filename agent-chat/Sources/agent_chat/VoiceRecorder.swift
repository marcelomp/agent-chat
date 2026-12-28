#if canImport(AVFAudio) && canImport(Speech)
@preconcurrency import AVFAudio
import CoreGraphics
import Foundation
@preconcurrency import Speech

public enum VoiceRecorderError: Error, Sendable {
    case microphonePermissionDenied
    case speechPermissionDenied
    case speechRecognizerUnavailable
    case invalidInputFormat
}

@MainActor
public final class VoiceRecorder {
    public let levels: AsyncStream<CGFloat>
    public let transcriptions: AsyncStream<String>

    public private(set) var isRecording = false

    private let levelsContinuation: AsyncStream<CGFloat>.Continuation
    private let transcriptionsContinuation: AsyncStream<String>.Continuation
    private let locale: Locale

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var latestTranscript = ""
    private var isStopping = false
    private var stopContinuation: CheckedContinuation<String, Never>?

    public init(locale: Locale = .current) {
        self.locale = locale

        let (levelsStream, levelsContinuation) = AsyncStream.makeStream(of: CGFloat.self)
        self.levels = levelsStream
        self.levelsContinuation = levelsContinuation

        let (transcriptionsStream, transcriptionsContinuation) = AsyncStream.makeStream(of: String.self)
        self.transcriptions = transcriptionsStream
        self.transcriptionsContinuation = transcriptionsContinuation
    }

    deinit {
        levelsContinuation.finish()
        transcriptionsContinuation.finish()
    }

    public func start() async throws {
        guard !isRecording else { return }

        let microphoneGranted = await Self.requestMicrophonePermission()
        guard microphoneGranted else {
            throw VoiceRecorderError.microphonePermissionDenied
        }

        let speechStatus = await Self.requestSpeechPermission()
        guard speechStatus == .authorized else {
            throw VoiceRecorderError.speechPermissionDenied
        }

        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw VoiceRecorderError.speechRecognizerUnavailable
        }

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        #endif

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw VoiceRecorderError.invalidInputFormat
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true

        latestTranscript = ""
        isStopping = false
        audioEngine = engine
        recognitionRequest = request

        let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let result {
                    let formatted = result.bestTranscription.formattedString
                    self.latestTranscript = formatted
                    if result.isFinal {
                        self.transcriptionsContinuation.yield(formatted)
                        self.resumeStopIfNeeded(with: formatted)
                    }
                }
                if error != nil {
                    self.resumeStopIfNeeded(with: self.latestTranscript)
                }
            }
        }
        recognitionTask = task

        let levelsCont = levelsContinuation
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            let normalized = Self.normalizedLevel(from: buffer)
            levelsCont.yield(normalized)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            cleanupAudioPipeline()
            task.cancel()
            recognitionTask = nil
            throw error
        }

        isRecording = true
    }

    @discardableResult
    public func stop() async -> String {
        guard isRecording, !isStopping else {
            return latestTranscript
        }
        isStopping = true
        isRecording = false

        let request = recognitionRequest
        cleanupAudioPipeline()
        levelsContinuation.yield(0)
        request?.endAudio()

        guard recognitionTask != nil else {
            let finalText = latestTranscript
            transcriptionsContinuation.yield(finalText)
            isStopping = false
            return finalText
        }

        let finalText = await withCheckedContinuation { continuation in
            stopContinuation = continuation
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                guard let self, self.stopContinuation != nil else { return }
                self.transcriptionsContinuation.yield(self.latestTranscript)
                self.resumeStopIfNeeded(with: self.latestTranscript)
            }
        }

        recognitionTask?.cancel()
        recognitionTask = nil
        isStopping = false
        return finalText
    }

    public func cancel() {
        isRecording = false
        isStopping = false
        cleanupAudioPipeline()
        recognitionTask?.cancel()
        recognitionTask = nil
        latestTranscript = ""
        levelsContinuation.yield(0)
        resumeStopIfNeeded(with: "")
    }

    private func cleanupAudioPipeline() {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        recognitionRequest = nil

        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private func resumeStopIfNeeded(with text: String) {
        guard let continuation = stopContinuation else { return }
        stopContinuation = nil
        continuation.resume(returning: text)
    }

    private static func requestMicrophonePermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    private static func requestSpeechPermission() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    private nonisolated static func normalizedLevel(from buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else {
            return 0
        }
        let frameCount = Int(buffer.frameLength)
        let stride = buffer.stride
        var sum: Float = 0

        for index in 0..<frameCount {
            let sample = channels[0][index * stride]
            sum += sample * sample
        }

        let rms = sqrt(sum / Float(frameCount))
        let db = 20 * log10(max(rms, 1e-7))
        // Map -60 dBFS...0 dBFS into 0...1 for waveform rendering.
        return CGFloat(min(1, max(0, (db + 60) / 60)))
    }
}
#endif
