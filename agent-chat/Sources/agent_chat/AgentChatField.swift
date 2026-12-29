#if canImport(AVFAudio) && canImport(Speech)
import Observation
import SwiftUI

/// Download progress of the active locale's speech model, for UI display.
struct InstallProgress: Equatable {
    let locale: Locale
    let fractionCompleted: Double?
}

@MainActor
@Observable
final class AgentChatFieldModel {
    var text = ""
    var audioLevel: CGFloat = 0
    private(set) var error: (any Error)?
    private(set) var isTranscribing = false
    /// Non-`nil` while speech model assets are downloading for the locale.
    private(set) var modelInstallation: InstallProgress?

    private let recorder: VoiceRecorder
    // Mirrors AgentField's recording state, which stays on if starting fails.
    private var isRecordingShown = false

    init(locale: Locale = .current) {
        self.recorder = VoiceRecorder(locale: locale)
    }

    func observeLevels() async {
        for await level in recorder.levels {
            audioLevel = level
        }
    }

    func observeInstallations() async {
        for await event in recorder.installations {
            switch event {
            case .installing(let locale, let fraction) where locale == recorder.locale:
                modelInstallation = InstallProgress(locale: locale, fractionCompleted: fraction)
            case .installed(let locale) where locale == recorder.locale:
                modelInstallation = nil
            case .failed(let locale) where locale == recorder.locale:
                modelInstallation = nil
            case .installing, .installed, .failed, .released:
                break  // Event for a superseded locale, or a transparent release.
            }
        }
    }

    func toggleRecording() {
        isRecordingShown.toggle()
        let shouldStart = isRecordingShown
        // Set before the Task so the send button never disappears in between.
        isTranscribing = !shouldStart
        Task {
            if shouldStart {
                await startRecording()
            } else {
                await finishRecording()
            }
        }
    }

    func cancelRecording() {
        isRecordingShown = false
        recorder.cancel()
        error = nil
    }

    /// Applies a new transcription locale immediately: stops any recording in
    /// flight and pre-downloads the language's speech assets in the background.
    func changeLocale(_ newLocale: Locale) {
        guard newLocale != recorder.locale else { return }
        cancelRecording()
        modelInstallation = nil
        recorder.setLocale(newLocale)
    }

    func sendRecording(onSend: @escaping (String) -> Void) {
        isRecordingShown = false
        isTranscribing = true
        Task {
            await finishRecording()
            submit(onSend: onSend)
        }
    }

    private func startRecording() async {
        error = nil
        do {
            try await recorder.start()
        } catch is CancellationError {
            // Stopped or cancelled before recording began.
        } catch {
            self.error = error
        }
    }

    private func finishRecording() async {
        let transcript = await recorder.stop()
        if transcript.isEmpty, let lastError = recorder.lastError {
            error = lastError
        }
        appendTranscript(transcript)
        isTranscribing = false
    }

    func submit(onSend: (String) -> Void) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        text = ""
        onSend(trimmed)
    }

    private func appendTranscript(_ transcript: String) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = trimmed
        } else {
            text += " " + trimmed
        }
    }
}

public struct AgentChatField: View {
    public var placeholder: String
    public var isRecordingEnabled: Bool
    /// Transcription language; changing it after install applies immediately.
    public var locale: Locale
    public var onSend: (String) -> Void

    @State private var model: AgentChatFieldModel

    public init(
        placeholder: String = "Ask anything...",
        isRecordingEnabled: Bool = true,
        locale: Locale = .current,
        onSend: @escaping (String) -> Void
    ) {
        self.placeholder = placeholder
        self.isRecordingEnabled = isRecordingEnabled
        self.locale = locale
        self.onSend = onSend
        self._model = State(initialValue: AgentChatFieldModel(locale: locale))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let error = model.error {
                RecordingErrorView(
                    message: error.localizedDescription,
                    settingsURL: (error as? VoiceRecorderError)?.settingsURL
                )
                .padding(.horizontal, 16)
            }

            if let installation = model.modelInstallation {
                SpeechModelInstallView(installation: installation)
                    .padding(.horizontal, 16)
            }

            AgentField(
                text: $model.text,
                placeholder: placeholder,
                audioLevel: model.audioLevel,
                isRecordingEnabled: isRecordingEnabled,
                isTranscribing: model.isTranscribing,
                onMicrophoneTap: {
                    model.toggleRecording()
                },
                onCancelRecording: {
                    model.cancelRecording()
                },
                onSendRecording: {
                    model.sendRecording(onSend: onSend)
                },
                onSubmit: { _ in
                    model.submit(onSend: onSend)
                }
            )
        }
        .task {
            await model.observeLevels()
        }
        .task {
            await model.observeInstallations()
        }
        .onChange(of: isRecordingEnabled) { _, isEnabled in
            if !isEnabled { model.cancelRecording() }
        }
        .onChange(of: locale) { _, newLocale in
            model.changeLocale(newLocale)
        }
    }
}

private struct SpeechModelInstallView: View {
    let installation: InstallProgress

    var body: some View {
        let name = Locale.current.localizedString(forIdentifier: installation.locale.identifier)
            ?? installation.locale.identifier
        HStack(spacing: 6) {
            ProgressView()
            if let fraction = installation.fractionCompleted {
                Text("Downloading \(name) speech model… \(Int((min(1, max(0, fraction)) * 100).rounded()))%")
            } else {
                Text("Downloading \(name) speech model…")
            }
        }
        .font(.caption)
        .foregroundStyle(.gray)
    }
}

private struct RecordingErrorView: View {
    @Environment(\.openURL) private var openURL
    let message: String
    let settingsURL: URL?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(message)
                .foregroundStyle(.gray)

            if let settingsURL {
                Button("Open Settings") {
                    openURL(settingsURL)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
        }
        .font(.caption)
    }
}
#endif
