import SwiftUI

public struct AgentField: View {
    @Binding public var text: String
    public var placeholder: String
    public var audioLevel: CGFloat
    public var onMicrophoneTap: (() -> Void)?
    public var onCancelRecording: (() -> Void)?
    public var onSendRecording: (() -> Void)?
    public var onSubmit: ((String) -> Void)?

    @State private var isRecording = false
    @State private var isExpanded = false

    private let recordingSpring = Animation.spring(duration: 0.5, bounce: 0.55)

    private var showsTopInput: Bool {
        isExpanded || (isRecording && !text.isEmpty)
    }

    public init(
        text: Binding<String>,
        placeholder: String = "Ask anything...",
        audioLevel: CGFloat = 0,
        onMicrophoneTap: (() -> Void)? = nil,
        onCancelRecording: (() -> Void)? = nil,
        onSendRecording: (() -> Void)? = nil,
        onSubmit: ((String) -> Void)? = nil
    ) {
        self._text = text
        self.placeholder = placeholder
        self.audioLevel = audioLevel
        self.onMicrophoneTap = onMicrophoneTap
        self.onCancelRecording = onCancelRecording
        self.onSendRecording = onSendRecording
        self.onSubmit = onSubmit
    }

    public var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if showsTopInput {
                inputField
                    .padding(.leading, isRecording ? 10 : 0)
                    .transition(.opacity)
            }

            // Single persistent HStack preserves microphoneButton identity so it
            // smoothly slides left and morphs into the stop button when pushed by send.
            HStack(alignment: .bottom, spacing: 8) {
                if isRecording {
                    AgentCancelRecordingButton {
                        withAnimation(recordingSpring) {
                            isRecording = false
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
                } else if !showsTopInput {
                    inputField
                        .frame(minHeight: 32)
                        .transition(.opacity)
                } else {
                    Spacer(minLength: 0)
                }

                microphoneButton

                if isRecording {
                    AgentSendRecordingButton {
                        withAnimation(recordingSpring) {
                            isRecording = false
                        }
                        onSendRecording?()
                    }
                    .transition(
                        .move(edge: .trailing)
                        .combined(with: .scale(scale: 0.6))
                        .combined(with: .opacity)
                    )
                }
            }
        }
        .padding(.top, showsTopInput ? 14 : 10)
        .padding(.bottom, 10)
        .padding(.leading, isRecording ? 10 : 20)
        .padding(.trailing, 10)
        .frame(minHeight: 52)
        .clipped()
        .animation(recordingSpring, value: isRecording)
        .animation(.spring(duration: 0.3, bounce: 0.15), value: isExpanded)
        .onChange(of: text) { _, newValue in
            if newValue.isEmpty, isExpanded {
                isExpanded = false
            }
        }
        .modifier(LiquidGlassCapsuleModifier())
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
            // Hysteresis avoids flicker when moving the mic below widens the text field.
            if !isExpanded && newHeight > 54 {
                isExpanded = true
            } else if isExpanded && newHeight < 42 {
                isExpanded = false
            }
        }
    }

    private var microphoneButton: some View {
        AgentMicrophoneButton(isRecording: isRecording) {
            withAnimation(recordingSpring) {
                isRecording.toggle()
            }
            onMicrophoneTap?()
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
    @Binding var text: String
    let placeholder: String
    let onSubmit: () -> Void

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.body)
            .lineLimit(1...4)
            .submitLabel(.send)
            .onSubmit(onSubmit)
    }
}

private struct AgentMicrophoneButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let isRecording: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                .font(isRecording ? .subheadline.weight(.medium) : .body.weight(.medium))
                .foregroundStyle(
                    isRecording
                        ? AnyShapeStyle(colorScheme == .dark ? Color(white: 0.85) : Color(white: 0.25))
                        : AnyShapeStyle(.secondary)
                )
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 32)
                .background(
                    isRecording
                        ? (colorScheme == .dark ? Color.white.opacity(0.18) : Color.gray.opacity(0.28))
                        : .clear,
                    in: .circle
                )
                .contentShape(.circle)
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Color.accentColor, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text(
                "Send recording",
                comment: "Accessibility label for the button that sends the recorded voice message."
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
