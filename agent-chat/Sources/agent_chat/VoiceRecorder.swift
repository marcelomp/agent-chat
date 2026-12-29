#if canImport(AVFAudio) && canImport(Speech)
@preconcurrency import AVFAudio
import CoreGraphics
import Foundation
import os
@preconcurrency import Speech
#if canImport(UIKit)
import UIKit
#endif

public enum VoiceRecorderError: LocalizedError, Sendable {
    case microphonePermissionDenied
    case speechPermissionDenied
    case speechRecognizerUnavailable
    case invalidInputFormat

    public var errorDescription: String? {
        switch self {
        case .microphonePermissionDenied: "Microphone access is turned off in Settings."
        case .speechPermissionDenied: "Speech recognition access is turned off in Settings."
        case .speechRecognizerUnavailable: "Speech recognition isn't available for this language."
        case .invalidInputFormat: "No microphone is available."
        }
    }

    /// Where the user can fix a permission problem; `nil` for other errors.
    @MainActor
    public var settingsURL: URL? {
        #if os(macOS)
        let privacySettings = "x-apple.systempreferences:com.apple.preference.security"
        return switch self {
        case .microphonePermissionDenied: URL(string: "\(privacySettings)?Privacy_Microphone")
        case .speechPermissionDenied: URL(string: "\(privacySettings)?Privacy_SpeechRecognition")
        case .speechRecognizerUnavailable, .invalidInputFormat: nil
        }
        #elseif canImport(UIKit)
        return switch self {
        case .microphonePermissionDenied, .speechPermissionDenied: URL(string: UIApplication.openSettingsURLString)
        case .speechRecognizerUnavailable, .invalidInputFormat: nil
        }
        #else
        return nil
        #endif
    }
}

@MainActor
public final class VoiceRecorder {
    public let levels: AsyncStream<CGFloat>
    public let transcriptions: AsyncStream<String>

    public private(set) var isRecording = false
    /// True while permissions and the speech model are being prepared.
    public private(set) var isStarting = false
    public var lastErrorMessage: String? { lastError?.localizedDescription }
    private(set) var lastError: (any Error)?

    private static let logger = Logger(subsystem: "agent-chat", category: "VoiceRecorder")

    private let levelsContinuation: AsyncStream<CGFloat>.Continuation
    private let transcriptionsContinuation: AsyncStream<String>.Continuation
    private let locale: Locale

    private var audioEngine: AVAudioEngine?
    private var session: (any TranscriptionSession)?
    // Changes whenever a start is superseded or cancelled.
    private var startID = 0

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
        guard !isRecording, !isStarting else { return }
        startID += 1
        let id = startID
        isStarting = true
        lastError = nil
        defer {
            if id == startID { isStarting = false }
        }

        do {
            try await prepareAndStart(id: id)
        } catch {
            if id == startID {
                Self.logger.error("Failed to start: \(String(describing: error), privacy: .public)")
                tearDown()
                session?.cancel()
                session = nil
                lastError = error
            } else if !isStarting, !isRecording {
                // Cancelled mid-start: the audio session may have activated since.
                tearDown()
            }
            throw error
        }
    }

    private func prepareAndStart(id: Int) async throws {
        guard await Self.requestMicrophonePermission() else {
            throw VoiceRecorderError.microphonePermissionDenied
        }
        guard await Self.requestSpeechPermission() == .authorized else {
            throw VoiceRecorderError.speechPermissionDenied
        }
        try checkCurrent(id)

        #if os(iOS)
        try await Self.activateAudioSession()
        try checkCurrent(id)
        #endif

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw VoiceRecorderError.invalidInputFormat
        }

        let session = try await makeSession(inputFormat: format)
        guard id == startID else {
            session.cancel()
            throw CancellationError()
        }
        self.session = session
        audioEngine = engine

        Self.installAudioTap(
            on: inputNode,
            format: format,
            appendBuffer: session.appendBuffer,
            levelsContinuation: levelsContinuation
        )
        engine.prepare()
        try engine.start()

        isRecording = true
        Self.logger.info("Recording started (\(String(describing: type(of: session)), privacy: .public), locale: \(self.locale.identifier, privacy: .public), sampleRate: \(format.sampleRate))")
    }

    private func checkCurrent(_ id: Int) throws {
        guard id == startID else { throw CancellationError() }
    }

    private func makeSession(inputFormat: AVAudioFormat) async throws -> any TranscriptionSession {
        let onTranscript: @MainActor (String) -> Void = { [transcriptionsContinuation] text in
            transcriptionsContinuation.yield(text)
        }
        if #available(iOS 26, macOS 26, visionOS 26, *),
           let session = try await AnalyzerTranscriptionSession.make(
               locale: locale,
               inputFormat: inputFormat,
               onTranscript: onTranscript
           ) {
            return session
        }
        guard let session = RecognizerTranscriptionSession(locale: locale, onTranscript: onTranscript) else {
            throw VoiceRecorderError.speechRecognizerUnavailable
        }
        return session
    }

    /// Stops recording and returns everything that was said.
    @discardableResult
    public func stop() async -> String {
        guard isRecording, let session else {
            if isStarting { cancel() }
            return ""
        }
        isRecording = false
        self.session = nil
        // Stop capturing first so no buffer arrives after the audio is ended.
        tearDown()

        do {
            let text = try await session.finish()
            Self.logger.info("Recording stopped (\(text.count) characters)")
            transcriptionsContinuation.yield(text)
            return text
        } catch {
            Self.logger.error("Transcription failed: \(String(describing: error), privacy: .public)")
            lastError = error
            return ""
        }
    }

    public func cancel() {
        startID += 1
        isStarting = false
        isRecording = false
        tearDown()
        session?.cancel()
        session = nil
    }

    private func tearDown() {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        levelsContinuation.yield(0)

        #if os(iOS)
        Self.deactivateAudioSession()
        #endif
    }

    private static func requestMicrophonePermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    private nonisolated static func requestSpeechPermission() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    #if os(iOS)
    private nonisolated static func activateAudioSession() async throws {
        try await Task.detached(priority: .userInitiated) {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        }.value
    }

    private nonisolated static func deactivateAudioSession() {
        Task.detached(priority: .utility) {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
    #endif

    private nonisolated static func installAudioTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        appendBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void,
        levelsContinuation: AsyncStream<CGFloat>.Continuation
    ) {
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            appendBuffer(buffer)
            let normalized = normalizedLevel(from: buffer)
            levelsContinuation.yield(normalized)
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
