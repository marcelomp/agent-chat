# `AgentField` Features & Behavior

## Overview
- Pure SwiftUI cross-platform chat input component in `agent-chat/Sources/agent_chat/AgentField.swift` (works on iOS 17+, macOS 14+, visionOS 1+).
- `AgentFieldState.swift`: internal `@Observable` object holding recording and expansion state, plus the rules for which controls show. `AgentField` only renders its `layout(for:)`. All combinations are covered by `AgentFieldStateTests`.
- Modular view structure with separate `View` structs: `AgentTextInput`, `AgentMicrophoneButton`, `AgentCancelRecordingButton`, `AgentSendRecordingButton`, `RecordingLineView`, and `LiquidGlassCapsuleModifier`.

## Container & Glass Surface
- Uses Liquid Glass via `.glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 26, style: .continuous))` on iOS/macOS/visionOS 26+.
- Falls back to `.background(.thinMaterial, in: shape)` with a `0.5pt` white hairline border (`0.25` opacity) on earlier OS versions.
- Minimum height is `52pt`, so single-line/compact mode renders as a capsule (`52 / 2 = 26pt` corner radius) and expanded mode smoothly becomes a continuous rounded rectangle.
- Padding: `10pt` trailing, `10pt` leading while recording (`20pt` when idle), `10pt` bottom, `14pt` top when stacked (`10pt` when compact). Stacked text is inset `20pt` on both sides, with the scroll bar in the trailing gap.
- Content is clipped inside the container during transitions.

## Multiline Text Input
- Vertical `TextField` (`axis: .vertical`) supporting **1 to 5 lines** (`.lineLimit(1...5)`), growing upward as the user types. Beyond 5 lines it scrolls inside a `ScrollView` whose scroll bar flashes while typing; a hidden copy of the field sets the height. Text added at the end scrolls to the end; editing in the middle does not.
- Uses `.body` text style with `.submitLabel(.send)` and `.onSubmit`.
- Tracks rendered height via `.onGeometryChange(for: CGFloat.self)`.
- **Stacked layout above 2 lines**:
  - Expands when measured height exceeds `54pt` (text moves full-width above the microphone button).
  - Collapses back inline below `42pt` or when `text` is cleared (hysteresis prevents layout flicker when moving the microphone widens the field).
- **Text stays visible while recording**: When `isRecording && !text.isEmpty`, the input field remains visible on the top row above the recording controls so future recordings can be inserted at the cursor.

## Recording State & Controls
- **`isRecordingEnabled: Bool = true`**: When `false`, hides the microphone/stop, cancel, and sound wave views and displays only the trailing `↑` send button at all times (disabled and dimmed when trimmed `text` is empty; calls `onSubmit` when tapped with text). Flipping to `false` while recording resets `isRecording` to `false`.
- **Cancel (`X`) button (`AgentCancelRecordingButton`)**: Appears on the leading edge while recording inside a `32×32` circular button. Tapping stops recording (`isRecording = false`) and calls `onCancelRecording`.
- **Microphone / Stop button (`AgentMicrophoneButton`)**:
  - Lives in a single persistent bottom `HStack` so SwiftUI preserves its structural identity across all states (compact, expanded, recording with or without text).
  - Idle: `mic.fill` (`.secondary`, no circle background).
  - Recording: morphs into `stop.fill` inside a `32×32` circular background.
  - Tapping toggles `isRecording` and calls `onMicrophoneTap`.
- **Send (`↑`) button (`AgentSendRecordingButton`)**: `32×32` accent-colored circle with a white `arrow.up` icon on the trailing edge. Visible while recording or whenever there is text; hidden only when voice is enabled, nothing is being recorded, and the text is empty. Calls `onSendRecording` while recording, otherwise `onSubmit`.
- **`isTranscribing: Bool = false`**: Keeps the send button visible but disabled between stopping and the transcript arriving, so it does not flicker.

## Sound Wave Recording Indicator (`RecordingLineView`)
- Driven by `audioLevel: CGFloat` (`0...1`, clamped) and rendered with `TimelineView(.animation)` + `Canvas` at `32pt` height.
- Scrolls continuously from **right to left** at `speed: 27.72 pt/s` with `spacing: 6pt` (`dotDiameter: 3.3pt`).
- Captures the peak `audioLevel` between ticks via `.onChange(of: audioLevel, initial: true)` so transient spikes are not missed.
- Buffers up to `160` recent samples:
  - **Silence (`level <= 0.05`)**: light gray circular dot (`3.3pt`).
  - **Sound (`level > 0.05`)**: vertical rounded capsule (`3.3pt` wide, height proportional to `level` up to `size.height - 2`).

## Animations
- Shared recording spring: `Animation.spring(duration: 0.3, bounce: 0.4)`.
- Applied to all recording button actions and the container `.animation(recordingSpring, value: isRecording)`.
- **Cancel (`X`)**: `.move(edge: .leading).combined(with: .scale(scale: 0.6)).combined(with: .opacity)`.
- **Send (`↑`)**: `.move(edge: .trailing).combined(with: .scale(scale: 0.6)).combined(with: .opacity)`.
- **Microphone → Stop**: slides left together with its circular background as the send button enters (no `.contentTransition(.symbolEffect(.replace))`, keeping icon and circle locked in motion).
- **Input / Recording indicator**: `.transition(.opacity)`.
- **Expanded multiline layout**: `.animation(.spring(duration: 0.3, bounce: 0.15), value: isExpanded)`.

## Appearance (Light & Dark Mode)
- Reads `@Environment(\.colorScheme)` for adaptive contrast:
  - **Sound bars, stop square, and cancel `X` icon**: dark gray `Color(white: 0.25)` in light mode, `Color(white: 0.85)` in dark mode.
  - **Stop & cancel circular backgrounds**: `Color.gray.opacity(0.28)` in light mode, `Color.white.opacity(0.18)` in dark mode.
  - **Idle dots**: `.secondary.opacity(0.35)` in light mode, `.secondary.opacity(0.45)` in dark mode.
- Includes both `#Preview("Light Mode")` and `#Preview("Dark Mode")`.

## Voice Recording (`AgentChatField`)
- `AgentChatField.swift`: `AgentField` connected to a real `VoiceRecorder` through an `@Observable` model. Stop appends the transcript to the text; send appends it and submits. Errors appear in gray above the field, with an Open Settings button when microphone or speech access is off.
- `VoiceRecorder.swift`: Captures the microphone with `AVAudioEngine`. Exposes `levels` and `transcriptions` streams; `stop()` returns the transcript.
- `TranscriptionSession.swift`: Speech-to-text, one session per recording.
  - iOS/macOS/visionOS 26+: `SpeechAnalyzer` + `SpeechTranscriber`, on device. The language model downloads on first use if missing.
  - Earlier OS versions, or when `SpeechTranscriber` doesn't support the device or language: `SFSpeechRecognizer`, which needs an installed dictation language or Apple's servers.

## Demo
- `Demo/Demo/ContentView.swift`: Menu with a layout-only screen (`AudioLevelSimulator`, sample messages) and a voice recording screen (`AgentChatField`, starts empty and shows only sent messages).
- `Demo/Demo/AudioLevelSimulator.swift`: Standalone `@MainActor @Observable` simulator generating a 6-second curve (`low` 0–1.5s, `high` 1.5–4.5s, `low` 4.5–6s, then `0`).
