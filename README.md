# AgentChat

[![Package](https://img.shields.io/badge/Package-AgentChat-blue)](agent-chat/Package.swift)
[![Swift Tools](https://img.shields.io/badge/Swift%20Tools-6.4-F05138)](https://www.swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%2017%20%7C%20macOS%2014%20%7C%20visionOS%201%2B-0A84FF)](agent-chat/Package.swift)
[![UI](https://img.shields.io/badge/UI-SwiftUI-0696D7)](#features)
[![Tests](https://img.shields.io/badge/Tests-Swift%20Testing-CC2936)](#testing)

**AgentChat** is a local Swift library package that ships `AgentField`, a pure SwiftUI chat input capsule for iOS, macOS, and visionOS. It renders behind a Liquid Glass surface on OS 26+ (with a `.thinMaterial` fallback on earlier versions), grows from a single line to a stacked multiline layout, and animates into a recording state with a right-to-left waveform indicator. It also ships `AgentChatField`, a higher-level variant wired to a real microphone and on-device voice transcription, plus `VoiceRecorder` if you want to drive the audio pipeline yourself. A multiplatform demo app in `Demo/` shows both modes.

## Features

### `AgentField` (component)
- Liquid Glass capsule via `.glassEffect` on iOS/macOS/visionOS 26+, with a `.thinMaterial` background and hairline border fallback on earlier OS versions.
- Multiline input supporting **1–5 lines** (`lineLimit(1...5)`); beyond two lines the text stacks on its own row above the buttons, with hysteresis so the layout doesn't flicker.
- Recording UI: the microphone morphs into a stop button, a cancel (`X`) button slides in from the leading edge, and a `TimelineView(.animation)` + `Canvas` waveform driven by `audioLevel` (0...1) scrolls continuously right-to-left, buffering up to 160 peak samples.
- `isRecordingEnabled: false` hides the microphone and waveform entirely and shows a send-only input; flipping it while recording stops the recording.
- `isRecording` can be owned by the parent (for async permission prompts or silence timers) or left `nil` so the field manages it internally.
- `isTranscribing` keeps the send button visible but disabled between stopping the recording and the transcript arriving, so the UI never flickers.
- Light/dark mode adaptive colors, accessibility labels on all controls, and Swift 6 concurrency-safe implementation (`@MainActor` UI state).

### Voice transcription (`AgentChatField`, `VoiceRecorder`)
- `VoiceRecorder` captures the microphone with `AVAudioEngine` and exposes live `levels: AsyncStream<CGFloat>` and `transcriptions: AsyncStream<String>`, plus `start() async throws`, `stop() async -> String`, and `cancel()`.
- `AgentChatField` connects the recorder to `AgentField` through an `@MainActor @Observable` model: stop appends the transcript to the text, send appends and submits it, audio levels drive the waveform, and permission/speech errors appear above the field with an Open Settings button where applicable.
- Transcription pipeline, one session per recording (`TranscriptionSession.swift`):
  - **iOS/macOS/visionOS 26+**: `SpeechAnalyzer` + `SpeechTranscriber`, fully on device. The language model is downloaded and installed on first use if it is missing.
  - **Earlier OS versions**, or when `SpeechTranscriber` doesn't support the device or language: `SFSpeechRecognizer` fallback (with partial results), which requires an installed dictation language or Apple's servers.

## Requirements

- **Package**: iOS 17+, macOS 14+, or visionOS 1+; Swift tools version 6.4 (the package enables the `ApproachableConcurrency` upcoming feature).
- **Demo app**: iOS 27.3, macOS 26.7, or visionOS 27.3; built with Xcode 27.3 (`Demo.xcodeproj`).
- Liquid Glass styling requires iOS/macOS/visionOS 26+; earlier versions get the material fallback.
- Voice transcription requires a platform that can import `AVFAudio` and `Speech` (the voice sources are compiled out elsewhere), plus microphone and speech-recognition permissions. The `SpeechTranscriber` path requires OS 26+.

## Installation

### Swift Package Manager (local package)

Add the package to your `Package.swift` dependencies while you're working against this repo checkout:

```swift
dependencies: [
    .package(path: "agent-chat"),
]
```

Or, once the package is published to a remote:

```swift
dependencies: [
    .package(url: "https://github.com/marcelomp/agent-chat.git", from: "1.0.0"),
]
```

(The GitHub repository is currently private, so fetching it requires GitHub authentication.)

Then import the module — the product and the module are both `AgentChat`:

```swift
import AgentChat
```

## Usage

### `AgentField` — layout and interaction only

You own the recording lifecycle and feed the audio level (real or simulated); the field renders the rest. Every parameter below is verified against [`AgentField.init`](agent-chat/Sources/agent_chat/AgentField.swift):

```swift
import SwiftUI
import AgentChat

struct ChatInput: View {
    @State private var text = ""
    @State private var audioLevel: CGFloat = 0

    var body: some View {
        AgentField(
            text: $text,
            placeholder: "Ask anything...",     // default
            audioLevel: audioLevel,             // 0...1, drives the waveform (clamped)
            isRecordingEnabled: true,           // false = send-only, no mic/waveform
            isRecording: nil,                   // nil (default) = field owns recording state
            isTranscribing: false,              // true = send button stays, disabled
            isSubmitEnabled: true,              // gates plain-text submission
            onMicrophoneTap: { startAudio() },
            onCancelRecording: { stopAudio() },
            onSendRecording: { sendVoiceMessage() },
            onSubmit: { message in send(message) }
        )
    }
}
```

### `AgentChatField` — real voice recording

`AgentChatField` owns permissions, the audio engine, and transcription. Send fires with the transcript-appended text, and errors (with an Open Settings shortcut for denied permissions) render above the field:

```swift
import SwiftUI
import AgentChat

struct VoiceInput: View {
    var body: some View {
        AgentChatField(
            placeholder: "Ask anything...",
            isRecordingEnabled: true,
            locale: Locale(identifier: "en-US") // transcription locale, defaults to .current
        ) { message in                          // onSend
            messages.append(message)
        }
    }
}
```

For finer control, use `VoiceRecorder` directly: observe `recorder.levels` and `recorder.transcriptions` streams, then `try await recorder.start()` and `let transcript = await recorder.stop()`.

## Demo app

<table>
  <tr>
    <td align="center"><img src="docs/media/demo-recording-ios.gif" width="280" alt="Recording animation on iOS"/><br/><sub>iOS — recording animation</sub></td>
    <td align="center"><img src="docs/media/demo-recording-macos.gif" width="280" alt="Recording animation on macOS"/><br/><sub>macOS — recording animation</sub></td>
  </tr>
</table>

<p>
  <img src="docs/media/demo-layout-idle-ios.jpg" width="200" alt="iOS layout idle"/>
  <img src="docs/media/demo-layout-recording-ios.jpg" width="200" alt="iOS layout recording"/>
  <img src="docs/media/demo-layout-idle-macos.jpg" width="200" alt="macOS layout idle"/>
  <img src="docs/media/demo-layout-recording-macos.jpg" width="200" alt="macOS layout recording"/>
</p>

`Demo/` is a multiplatform SwiftUI app with a menu and two screens:

- **Layout Only (Simulator)** — sample chat bubbles scrolling behind the glass input bar, with `AgentField` pinned via `.safeAreaInset(edge: .bottom)` and the waveform driven by `AudioLevelSimulator`, a simulated 6-second audio-level curve. No microphone access needed.
- **Full Voice Recording** — a real `AgentChatField` that starts empty and shows only messages you send, plus a transcription-language picker (system locale, pt-BR, en-US, es-ES, fr-FR, de-DE, it-IT, ja-JP) and a Recording toggle to try send-only mode.

Build it from the repository root (run `xcodebuild` commands sequentially — concurrent invocations lock the shared DerivedData database):

```bash
# Demo (macOS)
xcodebuild -project Demo/Demo.xcodeproj -scheme Demo -destination 'platform=macOS' build -quiet

# Demo (iOS Simulator)
xcodebuild -project Demo/Demo.xcodeproj -scheme Demo -destination 'generic/platform=iOS Simulator' build -quiet
```

Or open `Demo/Demo.xcodeproj` in Xcode and run the `Demo` scheme.

## Testing

The package ships a [Swift Testing](https://developer.apple.com/xcode/swift-testing/) suite (`Tests/agent_chatTests`, including `AgentFieldStateTests` covering the visibility/layout rules):

```bash
swift test --package-path agent-chat
```

The Demo app's `DemoTests` and `DemoUITests` targets also use Swift Testing.

## Transcription language support

- The transcription locale comes from the `locale` parameter on `AgentChatField` (and `VoiceRecorder`); it defaults to `Locale.current`.
- On OS 26+, the on-device `SpeechTranscriber` path downloads the matching language model the first time it is used if it isn't installed, so the first recording in a new language may pause while it installs.
- On the `SFSpeechRecognizer` fallback path, recognition quality depends on dictation languages installed on the device (its on-device keyboards/dictation languages); without one, recognition may rely on Apple's servers.
- The iOS Simulator is unreliable for microphone capture and speech recognition — test voice features on a real device.
- The demo's language picker applies the new locale immediately (and cancels any recording in flight) — no restart needed — and shows per-language speech model state (installed, downloading, installable, unsupported). `AgentChatField` pre-downloads the language's speech model in the background when the locale changes, showing a progress line above the field, so the first recording in that language starts without a stall. `VoiceRecorder` manages the OS's reserved-locale cap (`AssetInventory.maximumReservedLocales`) transparently, releasing the least recently used locale when the pool fills up and reporting releases (alongside install progress, completion, and failure) on its `installations` stream; picking a language the device doesn't support surfaces `VoiceRecorderError.speechRecognizerUnavailable`.

## Documentation

- [`docs/features.md`](docs/features.md) — full `AgentField` spec: container geometry, line limits and stacked-layout thresholds, recording state rules, waveform parameters, animations, and light/dark appearance.
- [`AGENTS.md`](AGENTS.md) — repository layout, conventions, and build/test commands.
