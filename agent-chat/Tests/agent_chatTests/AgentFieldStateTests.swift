import CoreGraphics
import Testing
@testable import agent_chat

@MainActor
@Suite("AgentField state")
struct AgentFieldStateTests {
    typealias State = AgentFieldState

    struct Scenario: CustomTestStringConvertible, Sendable {
        var voice: Bool
        var recording: Bool
        var transcribing: Bool
        var text: String
        var send: State.SendButton
        var input: State.InputPlacement

        var testDescription: String {
            "voice: \(voice), recording: \(recording), transcribing: \(transcribing), text: \"\(text)\""
        }
    }

    // Every combination of voice, recording, transcribing, and empty/blank/real text.
    nonisolated static let scenarios: [Scenario] = [
        // Voice on, idle
        .init(voice: true, recording: false, transcribing: false, text: "", send: .hidden, input: .inline),
        .init(voice: true, recording: false, transcribing: false, text: " \n", send: .hidden, input: .inline),
        .init(voice: true, recording: false, transcribing: false, text: "Hi", send: .enabled, input: .inline),
        // Voice on, waiting for the transcript
        .init(voice: true, recording: false, transcribing: true, text: "", send: .disabled, input: .inline),
        .init(voice: true, recording: false, transcribing: true, text: " \n", send: .disabled, input: .inline),
        .init(voice: true, recording: false, transcribing: true, text: "Hi", send: .disabled, input: .inline),
        // Voice on, recording
        .init(voice: true, recording: true, transcribing: false, text: "", send: .enabled, input: .hidden),
        .init(voice: true, recording: true, transcribing: false, text: " \n", send: .enabled, input: .stacked),
        .init(voice: true, recording: true, transcribing: false, text: "Hi", send: .enabled, input: .stacked),
        // Voice on, recording again before the last transcript arrived
        .init(voice: true, recording: true, transcribing: true, text: "", send: .enabled, input: .hidden),
        .init(voice: true, recording: true, transcribing: true, text: " \n", send: .enabled, input: .stacked),
        .init(voice: true, recording: true, transcribing: true, text: "Hi", send: .enabled, input: .stacked),
        // Voice off
        .init(voice: false, recording: false, transcribing: false, text: "", send: .disabled, input: .inline),
        .init(voice: false, recording: false, transcribing: false, text: " \n", send: .disabled, input: .inline),
        .init(voice: false, recording: false, transcribing: false, text: "Hi", send: .enabled, input: .inline),
        .init(voice: false, recording: false, transcribing: true, text: "", send: .disabled, input: .inline),
        .init(voice: false, recording: false, transcribing: true, text: " \n", send: .disabled, input: .inline),
        .init(voice: false, recording: false, transcribing: true, text: "Hi", send: .disabled, input: .inline),
        // Voice just turned off mid-recording: behaves as if not recording
        .init(voice: false, recording: true, transcribing: false, text: "", send: .disabled, input: .inline),
        .init(voice: false, recording: true, transcribing: false, text: " \n", send: .disabled, input: .inline),
        .init(voice: false, recording: true, transcribing: false, text: "Hi", send: .enabled, input: .inline),
        .init(voice: false, recording: true, transcribing: true, text: "", send: .disabled, input: .inline),
        .init(voice: false, recording: true, transcribing: true, text: " \n", send: .disabled, input: .inline),
        .init(voice: false, recording: true, transcribing: true, text: "Hi", send: .disabled, input: .inline),
    ]

    @Test("Layout for every combination", arguments: scenarios)
    func layout(_ scenario: Scenario) {
        let state = State()
        if scenario.recording { state.toggleRecording() }
        let input = State.Input(
            text: scenario.text,
            isRecordingEnabled: scenario.voice,
            isTranscribing: scenario.transcribing
        )

        let expected = State.Layout(
            isRecording: scenario.voice && scenario.recording,
            showsMicrophone: scenario.voice,
            sendButton: scenario.send,
            inputPlacement: scenario.input
        )
        #expect(state.layout(for: input) == expected)

        // Tall text always stacks, and changes nothing else.
        state.inputHeightChanged(to: 100)
        var expanded = expected
        expanded.inputPlacement = .stacked
        #expect(state.layout(for: input) == expanded)
    }

    @Test("Send button stays through stop, transcript, and submit")
    func recordingFlow() {
        let state = State()
        var input = State.Input()
        #expect(state.layout(for: input).sendButton == .hidden)

        state.toggleRecording()
        #expect(state.layout(for: input).sendButton == .enabled)

        state.toggleRecording()
        input.isTranscribing = true
        #expect(state.layout(for: input).sendButton == .disabled)

        input.text = "Transcript"
        input.isTranscribing = false
        #expect(state.layout(for: input).sendButton == .enabled)
        #expect(state.send() == .submitText)

        input.text = ""
        #expect(state.layout(for: input).sendButton == .hidden)
    }

    @Test("Send while recording sends the recording once")
    func sendWhileRecording() {
        let state = State()
        state.toggleRecording()
        #expect(state.send() == .sendRecording)
        #expect(!state.isRecording)
        #expect(state.send() == .submitText)
    }

    @Test("Cancel ends recording")
    func cancel() {
        let state = State()
        state.toggleRecording()
        state.cancelRecording()
        #expect(!state.isRecording)
    }

    @Test("Turning voice off ends recording, and turning it on doesn't resume")
    func disableVoice() {
        let state = State()
        state.toggleRecording()
        state.recordingEnabledChanged(to: true)
        #expect(state.isRecording)
        state.recordingEnabledChanged(to: false)
        state.recordingEnabledChanged(to: true)
        #expect(!state.isRecording)
    }

    @Test("Expands above 54pt and collapses below 42pt")
    func expansionThresholds() {
        let state = State()
        let steps: [(height: CGFloat, isExpanded: Bool)] = [
            (54, false), (55, true), (48, true), (42, true), (41, false), (48, false),
        ]
        for step in steps {
            state.inputHeightChanged(to: step.height)
            #expect(state.isExpanded == step.isExpanded, "at \(step.height)pt")
        }
    }

    @Test("Only clearing the text collapses it")
    func clearingText() {
        let state = State()
        state.inputHeightChanged(to: 100)
        state.textChanged(to: " ")
        #expect(state.isExpanded)
        state.textChanged(to: "")
        #expect(!state.isExpanded)
    }

    @Test("Disabled submit keeps send button disabled unless recording")
    func submitDisabled() {
        let state = State()
        let input = State.Input(text: "Hi", isSubmitEnabled: false)
        #expect(state.layout(for: input).sendButton == .disabled)

        state.recordingChanged(to: true)
        #expect(state.layout(for: input).sendButton == .enabled)
    }

    @Test("External recording state updates sync cleanly")
    func externalRecordingSync() {
        let state = State()
        state.recordingChanged(to: true)
        #expect(state.isRecording)
        state.recordingChanged(to: false)
        #expect(!state.isRecording)
    }
}
