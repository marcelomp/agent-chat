import SwiftUI

public struct AgentField: View {
    @Binding public var text: String
    public var placeholder: String
    public var audioLevel: CGFloat
    public var isRecordingEnabled: Bool
    /// External recording state for parents that own audio lifecycle (e.g. async permissions or silence timers).
    public var isRecording: Bool?
    /// Keeps the send button in place, disabled, until the transcript arrives.
    public var isTranscribing: Bool
    /// Controls whether non-recording text submission is enabled.
    public var isSubmitEnabled: Bool
    public var onMicrophoneTap: (() -> Void)?
    public var onCancelRecording: (() -> Void)?
    public var onSendRecording: (() -> Void)?
    public var onSubmit: ((String) -> Void)?

    @State private var state = AgentFieldState()

    private let recordingSpring = Animation.spring(duration: 0.3, bounce: 0.4)

    private var layout: AgentFieldState.Layout {
        state.layout(
            for: .init(
                text: text,
                isRecordingEnabled: isRecordingEnabled,
                isTranscribing: isTranscribing,
                isSubmitEnabled: isSubmitEnabled
            )
        )
    }

    public init(
        text: Binding<String>,
        placeholder: String = "Ask anything...",
        audioLevel: CGFloat = 0,
        isRecordingEnabled: Bool = true,
        isRecording: Bool? = nil,
        isTranscribing: Bool = false,
        isSubmitEnabled: Bool = true,
        onMicrophoneTap: (() -> Void)? = nil,
        onCancelRecording: (() -> Void)? = nil,
        onSendRecording: (() -> Void)? = nil,
        onSubmit: ((String) -> Void)? = nil
    ) {
        self._text = text
        self.placeholder = placeholder
        self.audioLevel = audioLevel
        self.isRecordingEnabled = isRecordingEnabled
        self.isRecording = isRecording
        self.isTranscribing = isTranscribing
        self.isSubmitEnabled = isSubmitEnabled
        self.onMicrophoneTap = onMicrophoneTap
        self.onCancelRecording = onCancelRecording
        self.onSendRecording = onSendRecording
        self.onSubmit = onSubmit
    }

    public var body: some View {
        let layout = layout

        VStack(alignment: .trailing, spacing: 8) {
            if layout.inputPlacement == .stacked {
                inputField
                    .padding(.leading, layout.isRecording ? 10 : 0)
                    // With the scroll bar gutter and container padding, matches the 20pt leading inset.
                    .padding(.trailing, 10 - AgentTextInput.scrollBarGutter)
                    .transition(.opacity)
            }

            // Single persistent HStack preserves microphoneButton identity so it
            // smoothly slides left and morphs into the stop button when pushed by send.
            HStack(alignment: .bottom, spacing: 8) {
                if layout.isRecording {
                    AgentCancelRecordingButton {
                        if isRecording == nil {
                            withAnimation(recordingSpring) {
                                state.cancelRecording()
                            }
                        }
                        onCancelRecording?()
                    }
                    .transition(
                        .move(edge: .leading)
                        .combined(with: .scale(scale: 0.6))
                        .combined(with: .opacity)
                    )

                    RecordingLineView(audioLevel: audioLevel)
                        .frame(height: 32)
                        .transition(.opacity)
                } else if layout.inputPlacement == .inline {
                    inputField
                        .frame(minHeight: 32)
                        .transition(.opacity)
                } else {
                    Spacer(minLength: 0)
                }

                if layout.showsMicrophone {
                    AgentMicrophoneButton(isRecording: layout.isRecording) {
                        if isRecording == nil {
                            withAnimation(recordingSpring) {
                                state.toggleRecording()
                            }
                        }
                        onMicrophoneTap?()
                    }
                }

                if layout.sendButton != .hidden {
                    AgentSendRecordingButton(
                        isEnabled: layout.sendButton == .enabled,
                        action: send
                    )
                    .transition(
                        .move(edge: .trailing)
                        .combined(with: .scale(scale: 0.6))
                        .combined(with: .opacity)
                    )
                }
            }
        }
        .padding(.top, layout.inputPlacement == .stacked ? 14 : 10)
        .padding(.bottom, 10)
        .padding(.leading, layout.isRecording ? 10 : 20)
        .padding(.trailing, 10)
        .frame(minHeight: 52)
        .clipped()
        .animation(recordingSpring, value: layout.isRecording)
        .animation(recordingSpring, value: layout.sendButton)
        .animation(.spring(duration: 0.3, bounce: 0.15), value: state.isExpanded)
        .onChange(of: text) { _, newValue in
            state.textChanged(to: newValue)
        }
        .onChange(of: isRecordingEnabled) { _, enabled in
            state.recordingEnabledChanged(to: enabled)
        }
        .onChange(of: isRecording, initial: true) { _, newValue in
            guard let newValue else { return }
            withAnimation(recordingSpring) {
                state.recordingChanged(to: newValue)
            }
        }
        .modifier(LiquidGlassCapsuleModifier())
    }

    private func send() {
        if let isRecording {
            if isRecording {
                onSendRecording?()
            } else {
                onSubmit?(text)
            }
            return
        }
        let action = withAnimation(recordingSpring) { state.send() }
        switch action {
        case .submitText: onSubmit?(text)
        case .sendRecording: onSendRecording?()
        }
    }

    private var inputField: some View {
        AgentTextInput(
            text: $text,
            placeholder: placeholder,
            onSubmit: { onSubmit?(text) }
        )
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            state.inputHeightChanged(to: newHeight)
        }
    }
}

private struct AgentCancelRecordingButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(colorScheme == .dark ? Color(white: 0.85) : Color(white: 0.25))
                .frame(width: 32, height: 32)
                .background(
                    colorScheme == .dark ? Color.white.opacity(0.18) : Color.gray.opacity(0.28),
                    in: .circle
                )
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text(
                "Cancel recording",
                comment: "Accessibility label for the button that cancels and closes the voice recording."
            )
        )
    }
}

private struct AgentTextInput: View {
    static let scrollBarGutter: CGFloat = 8
    private static let fieldID = "field"

    @Binding var text: String
    let placeholder: String
    let onSubmit: () -> Void

    var body: some View {
        // TextField can't show a scroll bar for its own scrolling, so a hidden copy
        // sets the 1-5 line height and the real field scrolls inside a ScrollView.
        field($text)
            .lineLimit(1...5)
            .disabled(true)
            .hidden()
            .accessibilityHidden(true)
            .overlay {
                ScrollViewReader { proxy in
                    ScrollView {
                        field($text)
                            .submitLabel(.send)
                            .onSubmit(onSubmit)
                            .id(Self.fieldID)
                    }
                    .defaultScrollAnchor(.bottom)
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicatorsFlash(trigger: text)
                    .onChange(of: text) { oldText, newText in
                        // Only for text added at the end, so editing in the middle doesn't jump.
                        guard newText.count > oldText.count, newText.hasPrefix(oldText) else { return }
                        proxy.scrollTo(Self.fieldID, anchor: .bottom)
                    }
                }
            }
    }

    private func field(_ text: Binding<String>) -> some View {
        TextField(placeholder, text: text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.body)
            .padding(.trailing, Self.scrollBarGutter)
    }
}

private struct AgentMicrophoneButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let isRecording: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Image(systemName: "mic.fill")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .opacity(isRecording ? 0 : 1)
                    .scaleEffect(isRecording ? 0.5 : 1)

                Image(systemName: "stop.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(colorScheme == .dark ? Color(white: 0.85) : Color(white: 0.25))
                    .opacity(isRecording ? 1 : 0)
                    .scaleEffect(isRecording ? 1 : 0.5)
            }
            .frame(width: 32, height: 32)
            .background(
                isRecording
                    ? (colorScheme == .dark ? Color.white.opacity(0.18) : Color.gray.opacity(0.28))
                    : .clear,
                in: .circle
            )
            .contentShape(.circle)
            .geometryGroup()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text(
                isRecording ? "Stop recording" : "Microphone",
                comment: "Accessibility label for the agent input microphone or stop recording button."
            )
        )
    }
}

private struct AgentSendRecordingButton: View {
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(
                    isEnabled
                        ? AnyShapeStyle(.white)
                        : AnyShapeStyle(.secondary)
                )
                .frame(width: 32, height: 32)
                .background(
                    isEnabled
                        ? AnyShapeStyle(Color.accentColor)
                        : AnyShapeStyle(Color.gray.opacity(0.28)),
                    in: .circle
                )
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(
            Text(
                "Send",
                comment: "Accessibility label for the button that sends the message or recorded voice message."
            )
        )
    }
}

private struct RecordingLineView: View {
    @Environment(\.colorScheme) private var colorScheme
    let audioLevel: CGFloat

    @State private var samples: [CGFloat] = []
    @State private var pendingPeak: CGFloat = 0
    @State private var lastTick = Date()

    private let spacing: CGFloat = 6
    private let dotDiameter: CGFloat = 4
    private let speed: CGFloat = 40
    private let maxSamples = 160

    private var stepInterval: TimeInterval {
        TimeInterval(spacing / speed)
    }

    var body: some View {
        TimelineView(.animation) { context in
            let elapsedSinceTick = context.date.timeIntervalSince(lastTick)
            let progress = min(1, max(0, CGFloat(elapsedSinceTick / stepInterval)))

            Canvas { graphicsContext, size in
                let midY = size.height / 2
                let radius = dotDiameter / 2
                let count = Int(size.width / spacing) + 3

                var dots = Path()
                var bars = Path()

                for index in 0..<count {
                    let x = size.width + spacing - (CGFloat(index) + progress) * spacing

                    let sampleIndex = samples.count - 1 - index
                    let level = sampleIndex >= 0 ? samples[sampleIndex] : 0

                    if level > 0.05 {
                        let barHeight = max(dotDiameter, min(1, level) * (size.height - 2))
                        let rect = CGRect(
                            x: x - radius,
                            y: midY - barHeight / 2,
                            width: dotDiameter,
                            height: barHeight
                        )
                        bars.addRoundedRect(
                            in: rect,
                            cornerSize: CGSize(width: radius, height: radius)
                        )
                    } else {
                        let rect = CGRect(
                            x: x - radius,
                            y: midY - radius,
                            width: dotDiameter,
                            height: dotDiameter
                        )
                        dots.addEllipse(in: rect)
                    }
                }

                graphicsContext.fill(
                    dots,
                    with: .color(.secondary.opacity(colorScheme == .dark ? 0.45 : 0.35))
                )
                graphicsContext.fill(
                    bars,
                    with: .color(colorScheme == .dark ? Color(white: 0.85) : Color(white: 0.25))
                )
            }
        }
        .clipped()
        .onChange(of: audioLevel, initial: true) { _, newValue in
            let clamped = min(1, max(0, newValue))
            if clamped > pendingPeak {
                pendingPeak = clamped
            }
        }
        .task {
            lastTick = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(stepInterval))
                guard !Task.isCancelled else { break }
                let captured = max(pendingPeak, min(1, max(0, audioLevel)))
                pendingPeak = 0
                samples.append(captured)
                if samples.count > maxSamples {
                    samples.removeFirst(samples.count - maxSamples)
                }
                lastTick = Date()
            }
        }
        .accessibilityLabel(
            Text(
                "Recording",
                comment: "Accessibility label for the animated voice recording indicator."
            )
        )
    }
}

private struct LiquidGlassCapsuleModifier: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)

    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(.thinMaterial, in: shape)
                .overlay {
                    shape
                        .strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
                }
        }
    }
}

#Preview("Light Mode") {
    @Previewable @State var text = ""
    ZStack {
        LinearGradient(
            colors: [.blue.opacity(0.25), .purple.opacity(0.2)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()

        AgentField(text: $text)
            .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Dark Mode") {
    @Previewable @State var text = ""
    ZStack {
        LinearGradient(
            colors: [.blue.opacity(0.35), .purple.opacity(0.3), .black],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()

        AgentField(text: $text)
            .padding()
    }
    .preferredColorScheme(.dark)
}
