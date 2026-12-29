import CoreGraphics
import Foundation
import Observation

/// The state `AgentField` owns itself, and the rules for what it shows.
@MainActor
@Observable
final class AgentFieldState {
    /// Values owned by the parent view.
    struct Input {
        var text = ""
        var isRecordingEnabled = true
        var isTranscribing = false
        var isSubmitEnabled = true
    }

    enum SendButton {
        case hidden, disabled, enabled
    }

    enum InputPlacement {
        /// On the same row as the buttons.
        case inline
        /// On its own row above the buttons.
        case stacked
        case hidden
    }

    struct Layout: Equatable {
        var isRecording: Bool
        var showsMicrophone: Bool
        var sendButton: SendButton
        var inputPlacement: InputPlacement
    }

    enum SendAction {
        case submitText, sendRecording
    }

    private(set) var isRecording = false
    private(set) var isExpanded = false

    func layout(for input: Input) -> Layout {
        let isRecording = isRecording && input.isRecordingEnabled
        let hasText = !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let sendButton: SendButton = if isRecording || (hasText && !input.isTranscribing && input.isSubmitEnabled) {
            .enabled
        } else if !input.isRecordingEnabled || input.isTranscribing || (hasText && !input.isSubmitEnabled) {
            .disabled
        } else {
            .hidden
        }

        let inputPlacement: InputPlacement = if isExpanded || (isRecording && !input.text.isEmpty) {
            .stacked
        } else if isRecording {
            .hidden
        } else {
            .inline
        }

        return Layout(
            isRecording: isRecording,
            showsMicrophone: input.isRecordingEnabled,
            sendButton: sendButton,
            inputPlacement: inputPlacement
        )
    }

    func toggleRecording() {
        isRecording.toggle()
    }

    func cancelRecording() {
        isRecording = false
    }

    /// Ends any recording and returns what the send button should do.
    func send() -> SendAction {
        guard isRecording else { return .submitText }
        isRecording = false
        return .sendRecording
    }

    func inputHeightChanged(to height: CGFloat) {
        // Hysteresis avoids flicker when moving the mic below widens the text field.
        if !isExpanded && height > 54 {
            isExpanded = true
        } else if isExpanded && height < 42 {
            isExpanded = false
        }
    }

    func textChanged(to text: String) {
        if text.isEmpty, isExpanded { isExpanded = false }
    }

    func recordingEnabledChanged(to isEnabled: Bool) {
        if !isEnabled, isRecording { isRecording = false }
    }

    func recordingChanged(to isRecording: Bool) {
        if self.isRecording != isRecording {
            self.isRecording = isRecording
        }
    }
}
