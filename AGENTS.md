# AGENTS.md

## Repository Layout
- `agent-chat/` — Local Swift library package (product: `agent-chat`, module: `agent_chat`).
  - `Package.swift` — Swift tools 6.4, `ApproachableConcurrency` enabled; targets `iOS 17+`, `macOS 14+`, `visionOS 1+`.
  - `Sources/agent_chat/AgentField.swift` — Pure SwiftUI chat input capsule with Liquid Glass and simulated voice recording.
  - `Sources/agent_chat/AgentFieldState.swift` — `AgentField`'s internal `@Observable` state and visibility rules; change behavior here and cover it in `AgentFieldStateTests`.
  - `Tests/agent_chatTests/` — Swift Testing suite.
- `Demo/` — Multiplatform SwiftUI app (`Demo.xcodeproj/project.xcproj`, Xcode 27.3 format) linked to `../agent-chat`.
  - Targets: `Demo`, `DemoTests`, `DemoUITests` (Swift Testing).
  - Deployment targets: `iOS 27.3`, `macOS 26.7`, `visionOS 27.3`; `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` on `Demo`.
  - `Demo/ContentView.swift` — Simulated chat bubbles over a gradient with `AgentField` pinned via `.safeAreaInset(edge: .bottom)`.

## Architecture & Conventions
- Keep components pure SwiftUI unless platform-specific UIKit/AppKit APIs are explicitly required.
- Gate Liquid Glass APIs with `#available(iOS 26.0, macOS 26.0, visionOS 26.0, *)` and provide a `.thinMaterial` fallback.
- `AgentField` uses `TimelineView(.animation)` + `Canvas` for the right-to-left recording indicator; see `docs/features.md` for full UI, line-limit, and animation specs.
- Keep changes scoped; preserve Swift 6 concurrency safety (`@MainActor` where UI state is mutated).
- Root `.gitignore` excludes Xcode/SwiftPM artifacts (`DerivedData/`, `.build/`, `xcuserdata/`, `.swiftpm/`).

## Build & Test Commands
Run from the repository root:

```bash
# Swift package tests
swift test --package-path agent-chat

# Demo (macOS)
xcodebuild -project Demo/Demo.xcodeproj -scheme Demo -destination 'platform=macOS' build -quiet

# Demo (iOS Simulator)
xcodebuild -project Demo/Demo.xcodeproj -scheme Demo -destination 'generic/platform=iOS Simulator' build -quiet
```

- Run `xcodebuild` commands sequentially; concurrent invocations lock the shared DerivedData database.
