#if canImport(AVFAudio) && canImport(Speech)
import Observation
import SwiftUI

@MainActor
@Observable
final class AgentChatFieldModel {
    var text = ""
    var audioLevel: CGFloat = 0
    private(set) var error: (any Error)?
    private(set) var isTranscribing = false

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
        .onChange(of: isRecordingEnabled) { _, isEnabled in
            if !isEnabled { model.cancelRecording() }
        }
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
