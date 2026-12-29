#if canImport(AVFAudio) && canImport(Speech)
@preconcurrency import AVFAudio
import Foundation
import os
@preconcurrency import Speech
import Synchronization

/// One recording's worth of speech-to-text.
@MainActor
protocol TranscriptionSession: AnyObject {
    /// Called from the audio thread for every microphone buffer.
    var appendBuffer: @Sendable (AVAudioPCMBuffer) -> Void { get }
    /// Ends the audio and returns the full transcript.
    func finish() async throws -> String
    func cancel()
}

// MARK: - SpeechAnalyzer (OS 26+)

@available(iOS 26, macOS 26, visionOS 26, *)
@MainActor
final class AnalyzerTranscriptionSession: TranscriptionSession {
    private static let finishTimeout: Duration = .seconds(10)

    let appendBuffer: @Sendable (AVAudioPCMBuffer) -> Void

    private let input: AnalyzerInputFeed
    private let analyzer: SpeechAnalyzer
    private let transcriber: SpeechTranscriber
    private let onTranscript: @MainActor (String) -> Void
    private var resultsTask: Task<Void, any Error>?
    private var transcript = ""

    /// Returns `nil` when this device or locale isn't supported.
    /// Downloads the language model first if it isn't installed.
    static func make(
        locale: Locale,
        inputFormat: AVAudioFormat,
        onTranscript: @escaping @MainActor (String) -> Void = { _ in }
    ) async throws -> AnalyzerTranscriptionSession? {
        guard SpeechTranscriber.isAvailable,
              let supportedLocale = await SpeechTranscriber.supportedLocale(equivalentTo: locale)
        else { return nil }

        let transcriber = SpeechTranscriber(locale: supportedLocale, preset: .progressiveTranscription)
        if let installation = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await installation.downloadAndInstall()
        }

        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: [transcriber],
            considering: inputFormat
        ), let converter = AVAudioConverter(from: inputFormat, to: analyzerFormat) else { return nil }
        converter.primeMethod = .none

        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let session = AnalyzerTranscriptionSession(
            input: AnalyzerInputFeed(converter: converter, format: analyzerFormat, continuation: continuation),
            transcriber: transcriber,
            onTranscript: onTranscript
        )
        try await session.start(stream)
        return session
    }

    private init(
        input: AnalyzerInputFeed,
        transcriber: SpeechTranscriber,
        onTranscript: @escaping @MainActor (String) -> Void
    ) {
        self.input = input
        self.transcriber = transcriber
        self.onTranscript = onTranscript
        self.analyzer = SpeechAnalyzer(modules: [transcriber])
        self.appendBuffer = { input.append($0) }
    }

    private func start(_ stream: AsyncStream<AnalyzerInput>) async throws {
        resultsTask = Task { [weak self, transcriber] in
            var finalized = ""
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                let current: String
                if result.isFinal {
                    finalized += text
                    current = finalized
                } else {
                    current = finalized + text
                }
                self?.transcript = current
                if !current.isEmpty {
                    self?.onTranscript(current)
                }
            }
        }
        do {
            try await analyzer.start(inputSequence: stream)
        } catch {
            cancel()
            throw error
        }
    }

    func finish() async throws -> String {
        // Finalizing never returns if the analyzer received no audio.
        guard input.hasReceivedAudio else {
            cancel()
            return ""
        }
        input.finish()

        let timeout = Task { [analyzer] in
            try await Task.sleep(for: Self.finishTimeout)
            await analyzer.cancelAndFinishNow()
        }
        defer { timeout.cancel() }

        do {
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            try await resultsTask?.value
        } catch where !transcript.isEmpty {
            return transcript
        }
        return transcript
    }

    func cancel() {
        input.finish()
        resultsTask?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}

/// Converts microphone buffers to the analyzer's format.
/// Unchecked because `append` is only called serially, from the audio tap.
@available(iOS 26, macOS 26, visionOS 26, *)
private final class AnalyzerInputFeed: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let format: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let receivedAudio = Mutex(false)

    var hasReceivedAudio: Bool { receivedAudio.withLock { $0 } }

    init(converter: AVAudioConverter, format: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation) {
        self.converter = converter
        self.format = format
        self.continuation = continuation
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }

        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            guard let next = pending else {
                inputStatus.pointee = .noDataNow
                return nil
            }
            pending = nil
            inputStatus.pointee = .haveData
            return next
        }
        guard status != .error, output.frameLength > 0 else { return }
        continuation.yield(AnalyzerInput(buffer: output))
        receivedAudio.withLock { $0 = true }
    }

    func finish() {
        continuation.finish()
    }
}

// MARK: - SFSpeechRecognizer (fallback)

@MainActor
final class RecognizerTranscriptionSession: TranscriptionSession {
    private static let finishTimeout: Duration = .seconds(3)
    private static let logger = Logger(subsystem: "agent-chat", category: "VoiceRecorder")

    let appendBuffer: @Sendable (AVAudioPCMBuffer) -> Void

    private let recognizer: SFSpeechRecognizer
    private let request: SFSpeechAudioBufferRecognitionRequest
    private let onTranscript: @MainActor (String) -> Void
    private var task: SFSpeechRecognitionTask?
    private var transcript = ""
    private var failure: (any Error)?
    private var isComplete = false
    private var completion: CheckedContinuation<Void, Never>?

    init?(locale: Locale, onTranscript: @escaping @MainActor (String) -> Void = { _ in }) {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else { return nil }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.recognizer = recognizer
        self.request = request
        self.onTranscript = onTranscript
        self.appendBuffer = { request.append($0) }

        task = Self.makeTask(recognizer: recognizer, request: request) { [weak self] text, isFinal, error in
            Task { @MainActor in self?.handle(text: text, isFinal: isFinal, error: error) }
        }
    }

    func finish() async throws -> String {
        request.endAudio()
        if !isComplete {
            let timeout = Task { [weak self] in
                try await Task.sleep(for: Self.finishTimeout)
                self?.complete()
            }
            await withCheckedContinuation { completion = $0 }
            timeout.cancel()
        }
        // A request left pending makes the next one fail with error 209.
        task?.cancel()
        if transcript.isEmpty, let failure { throw failure }
        return transcript
    }

    func cancel() {
        request.endAudio()
        task?.cancel()
        complete()
    }

    private func handle(text: String?, isFinal: Bool, error: (any Error)?) {
        guard !isComplete else { return }
        if let text, !text.isEmpty {
            transcript = text
            onTranscript(text)
        }
        if let error {
            let nsError = error as NSError
            Self.logger.error("Recognition error: \(nsError.domain, privacy: .public) \(nsError.code)")
            failure = error
        }
        if isFinal || error != nil { complete() }
    }

    private func complete() {
        isComplete = true
        completion?.resume()
        completion = nil
    }

    // Nonisolated so the callback isn't assumed to run on the main actor.
    private nonisolated static func makeTask(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        onUpdate: @escaping @Sendable (_ text: String?, _ isFinal: Bool, _ error: (any Error)?) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            onUpdate(result?.bestTranscription.formattedString, result?.isFinal ?? false, error)
        }
    }
}
#endif
