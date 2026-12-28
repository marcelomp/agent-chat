# `AgentField` Features & Behavior

## Overview
- Pure SwiftUI cross-platform chat input component in `agent-chat/Sources/agent_chat/AgentField.swift` (works on iOS 17+, macOS 14+, visionOS 1+).
- Modular view structure with separate `View` structs: `AgentTextInput`, `AgentMicrophoneButton`, `AgentCancelRecordingButton`, `AgentSendRecordingButton`, `RecordingLineView`, and `LiquidGlassCapsuleModifier`.

## Container & Glass Surface
- Uses Liquid Glass via `.glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 26, style: .continuous))` on iOS/macOS/visionOS 26+.
- Falls back to `.background(.thinMaterial, in: shape)` with a `0.5pt` white hairline border (`0.25` opacity) on earlier OS versions.
- Minimum height is `52pt`, so single-line/compact mode renders as a capsule (`52 / 2 = 26pt` corner radius) and expanded mode smoothly becomes a continuous rounded rectangle.
- Padding: `10pt` trailing, `10pt` leading while recording (`20pt` when idle), `10pt` bottom, `14pt` top when stacked (`10pt` when compact).
- Content is clipped inside the container during transitions.

## Multiline Text Input
- Vertical `TextField` (`axis: .vertical`) supporting **1 to 4 lines** (`.lineLimit(1...4)`), growing upward as the user types and scrolling internally beyond 4 lines.
- Uses `.body` text style with `.submitLabel(.send)` and `.onSubmit`.
- Tracks rendered height via `.onGeometryChange(for: CGFloat.self)`.
- **Stacked layout above 2 lines**:
  - Expands when measured height exceeds `54pt` (text moves full-width above the microphone button).
  - Collapses back inline below `42pt` or when `text` is cleared (hysteresis prevents layout flicker when moving the microphone widens the field).
- **Text stays visible while recording**: When `isRecording && !text.isEmpty`, the input field remains visible on the top row above the recording controls so future recordings can be inserted at the cursor.

## Recording State & Controls
- **Cancel (`X`) button (`AgentCancelRecordingButton`)**: Appears on the leading edge while recording inside a `32×32` circular button. Tapping stops recording (`isRecording = false`) and calls `onCancelRecording`.
- **Microphone / Stop button (`AgentMicrophoneButton`)**:
  - Lives in a single persistent bottom `HStack` so SwiftUI preserves its structural identity across all states (compact, expanded, recording with or without text).
  - Idle: `mic.fill` (`.secondary`, no circle background).
  - Recording: morphs into `stop.fill` inside a `32×32` circular background.
  - Tapping toggles `isRecording` and calls `onMicrophoneTap`.
- **Send Recording (`↑`) button (`AgentSendRecordingButton`)**: Appears on the trailing edge while recording inside a `32×32` accent-colored circle with a white `arrow.up` icon. Tapping ends recording and calls `onSendRecording`.

## Sound Wave Recording Indicator (`RecordingLineView`)
- Driven by `audioLevel: CGFloat` (`0...1`, clamped) and rendered with `TimelineView(.animation)` + `Canvas` at `32pt` height.
- Scrolls continuously from **right to left** at `speed: 27.72 pt/s` with `spacing: 6pt` (`dotDiameter: 3.3pt`).
- Captures the peak `audioLevel` between ticks via `.onChange(of: audioLevel, initial: true)` so transient spikes are not missed.
- Buffers up to `160` recent samples:
  - **Silence (`level <= 0.05`)**: light gray circular dot (`3.3pt`).
  - **Sound (`level > 0.05`)**: vertical rounded capsule (`3.3pt` wide, height proportional to `level` up to `size.height - 2`).

## Animations
- Shared recording spring: `Animation.spring(duration: 0.5, bounce: 0.55)`.
- Applied to all recording button actions and the container `.animation(recordingSpring, value: isRecording)`.
- **Cancel (`X`)**: `.move(edge: .leading).combined(with: .scale(scale: 0.6)).combined(with: .opacity)`.
- **Send (`↑`)**: `.move(edge: .trailing).combined(with: .scale(scale: 0.6)).combined(with: .opacity)`.
- **Microphone → Stop**: slides left smoothly as the send button enters, morphing the icon via `.contentTransition(.symbolEffect(.replace))`.
- **Input / Recording indicator**: `.transition(.opacity)`.
- **Expanded multiline layout**: `.animation(.spring(duration: 0.3, bounce: 0.15), value: isExpanded)`.

## Appearance (Light & Dark Mode)
- Reads `@Environment(\.colorScheme)` for adaptive contrast:
  - **Sound bars, stop square, and cancel `X` icon**: dark gray `Color(white: 0.25)` in light mode, `Color(white: 0.85)` in dark mode.
  - **Stop & cancel circular backgrounds**: `Color.gray.opacity(0.28)` in light mode, `Color.white.opacity(0.18)` in dark mode.
  - **Idle dots**: `.secondary.opacity(0.35)` in light mode, `.secondary.opacity(0.45)` in dark mode.
- Includes both `#Preview("Light Mode")` and `#Preview("Dark Mode")`.

## Companion Files (Not Yet Wired / Demo)
- `agent-chat/Sources/agent_chat/VoiceRecorder.swift`: Standalone `AVAudioEngine` + `SFSpeechRecognizer` recorder exposing `levels` and `transcriptions` `AsyncStream`s (kept ready for future integration).
- `Demo/Demo/AudioLevelSimulator.swift`: Standalone `@MainActor @Observable` simulator generating a 6-second curve (`low` 0–1.5s, `high` 1.5–4.5s, `low` 4.5–6s, then `0`).
- `Demo/Demo/ContentView.swift`: Scrollable chat bubbles over a gradient with `AgentField` pinned via `.safeAreaInset(edge: .bottom)`, tap-to-dismiss keyboard (`@FocusState`), and `AudioLevelSimulator` triggered on mic tap.
