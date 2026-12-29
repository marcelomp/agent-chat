//
//  ContentView.swift
//  Demo
//
//  Created by Marcelo Mendes Pereira on 12/28/26.
//

import Speech
import SwiftUI
import AgentChat

private struct ChatMessage: Identifiable {
    let id = UUID()
    let text: String
    let isUser: Bool

    static let samples: [ChatMessage] = [
        ChatMessage(text: "Hey! How can I help you today?", isUser: false),
        ChatMessage(text: "Can you show me how Liquid Glass looks behind a chat?", isUser: true),
        ChatMessage(text: "Sure — scroll this conversation to see the glass field refract the bubbles and gradient underneath.", isUser: false),
        ChatMessage(text: "Looks super clean! What happens when I tap the mic?", isUser: true),
        ChatMessage(text: "It switches to a stop button, animates a recording line sliding right-to-left, and reveals a send button.", isUser: false),
        ChatMessage(text: "Can I type messages too?", isUser: true),
        ChatMessage(text: "Yes, press return to send a message right into this list.", isUser: false),
        ChatMessage(text: "Adding a few more messages so the list scrolls nicely behind the input bar.", isUser: true),
        ChatMessage(text: "Notice how the gradient blends softly through the translucent bubbles and capsule.", isUser: false),
        ChatMessage(text: "How does it behave on macOS?", isUser: true),
        ChatMessage(text: "It uses the exact same pure SwiftUI view on iOS, macOS, and visionOS.", isUser: false),
        ChatMessage(text: "What about older OS versions without Liquid Glass?", isUser: true),
        ChatMessage(text: "It gracefully falls back to a thinMaterial capsule with a subtle hairline border.", isUser: false),
        ChatMessage(text: "Are the layout pieces separated for performance?", isUser: true),
        ChatMessage(text: "Yes — each region is its own View struct with narrow inputs so SwiftUI skips unchanged subviews.", isUser: false),
        ChatMessage(text: "Does the waveform respect RTL?", isUser: true),
        ChatMessage(text: "It animates continuously right-to-left inside a clipped Canvas using TimelineView.", isUser: false),
        ChatMessage(text: "Great! What happens when I tap send while recording?", isUser: true),
        ChatMessage(text: "It stops recording, restores the text field, and appends a voice message bubble.", isUser: false),
        ChatMessage(text: "Nice! Is the Demo app using Swift Testing?", isUser: true),
        ChatMessage(text: "Yes, both the Demo app targets and the AgentChat Swift package use Swift Testing.", isUser: false),
        ChatMessage(text: "Can I keep scrolling further down?", isUser: true),
        ChatMessage(text: "Almost at the bottom now — keep scrolling to watch the bubbles pass behind the glass bar.", isUser: false),
        ChatMessage(text: "This makes testing the scroll refraction really easy!", isUser: true),
        ChatMessage(text: "Glad to help. Try sending a message or recording one next!", isUser: false),
    ]
}

struct ContentView: View {
    var body: some View {
        NavigationStack {
            ZStack {
                ChatBackgroundView()

                VStack(spacing: 16) {
                    NavigationLink {
                        LayoutDemoView()
                    } label: {
                        Label("Layout Only (Simulator)", systemImage: "waveform")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)

                    NavigationLink {
                        VoiceDemoView()
                    } label: {
                        Label("Full Voice Recording", systemImage: "mic.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 32)
            }
            .navigationTitle("Agent Chat Demo")
        }
    }
}

private struct LayoutDemoView: View {
    @State private var text = ""
    @State private var isRecordingEnabled = true
    @FocusState private var isInputFocused: Bool
    @State private var messages = ChatMessage.samples

    var body: some View {
        ZStack {
            ChatBackgroundView()

            ChatMessageList(messages: messages)
                .onTapGesture {
                    isInputFocused = false
                }
                .safeAreaInset(edge: .top) {
                    RecordingModeToggle(isRecordingEnabled: $isRecordingEnabled)
                }
                .safeAreaInset(edge: .bottom) {
                    ChatInputBar(
                        text: $text,
                        isRecordingEnabled: isRecordingEnabled,
                        isInputFocused: $isInputFocused,
                        onSendRecording: {
                            messages.append(ChatMessage(text: "Voice message sent", isUser: true))
                        },
                        onSubmit: submitMessage
                    )
                }
        }
        .navigationTitle("Layout Only")
    }

    private func submitMessage(_ submitted: String) {
        let trimmed = submitted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        messages.append(ChatMessage(text: trimmed, isUser: true))
        text = ""
    }
}

private struct VoiceDemoView: View {
    @State private var isRecordingEnabled = true
    @State private var localeID = Locale.current.identifier
    @FocusState private var isInputFocused: Bool
    @State private var messages: [ChatMessage] = []

    var body: some View {
        ZStack {
            ChatBackgroundView()

            ChatMessageList(messages: messages)
                .onTapGesture {
                    isInputFocused = false
                }
                .safeAreaInset(edge: .top) {
                    VStack(spacing: 8) {
                        LanguagePicker(localeID: $localeID)
                        RecordingModeToggle(isRecordingEnabled: $isRecordingEnabled)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    AgentChatField(
                        isRecordingEnabled: isRecordingEnabled,
                        locale: Locale(identifier: localeID)
                    ) { message in
                        messages.append(ChatMessage(text: message, isUser: true))
                    }
                    .focused($isInputFocused)
                    .padding(.horizontal)
                    .padding(.bottom, 12)
                }
        }
        .navigationTitle("Voice Recording")
    }
}

private struct LanguagePicker: View {
    @Binding var localeID: String
    /// Per-locale speech model state, refreshed whenever the locale changes.
    @State private var statuses: [String: AssetInventory.Status] = [:]

    /// Extra locales to exercise on a real device; the system locale always
    /// stays selectable and its language is filtered out of this list so it
    /// never shows twice. Going past the OS's reserved-locale cap
    /// (`AssetInventory.maximumReservedLocales`) is fine — `VoiceRecorder`
    /// releases the least recently used locale to make room.
    private static let testLocaleIDs = ["pt-BR", "en-US", "es-ES", "fr-FR", "de-DE", "it-IT", "ja-JP"]

    private var systemLocaleID: String { Locale.current.identifier }

    var body: some View {
        Picker(selection: $localeID) {
            Label(systemLabel, systemImage: iconName(for: systemLocaleID))
                .tag(systemLocaleID)
            ForEach(Self.testLocaleIDs.filter { Locale(identifier: $0) != Locale.current }, id: \.self) { id in
                Label(
                    Locale(identifier: id).localizedString(forIdentifier: id) ?? id,
                    systemImage: iconName(for: id)
                )
                .tag(id)
            }
        } label: {
            Label(headerTitle, systemImage: "globe")
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: .capsule)
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal)
        .padding(.top, 8)
        .task(id: localeID) {
            await loadStatuses()
        }
    }

    private func loadStatuses() async {
        var loaded: [String: AssetInventory.Status] = [:]
        for id in [systemLocaleID] + Self.testLocaleIDs where loaded[id] == nil {
            loaded[id] = await Self.status(for: id)
        }
        statuses = loaded
    }

    /// Speech model state for a locale: installed, downloading, installable,
    /// or unsupported on this device.
    private static func status(for id: String) async -> AssetInventory.Status {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)) else {
            return .unsupported
        }
        let transcriber = SpeechTranscriber(locale: supported, preset: .progressiveTranscription)
        return await AssetInventory.status(forModules: [transcriber])
    }

    private func iconName(for id: String) -> String {
        switch statuses[id] {
        case .installed: "checkmark.circle"
        case .downloading: "arrow.down.circle"
        case .supported: "arrow.down.circle.dotted"
        case .unsupported: "slash.circle"
        case nil, .some: "circle.dashed"
        }
    }

    private var systemLabel: String {
        let name = Locale.current.localizedString(forIdentifier: systemLocaleID) ?? systemLocaleID
        return "System (\(name))"
    }

    private var headerTitle: String {
        if localeID == systemLocaleID { return systemLabel }
        return Locale(identifier: localeID).localizedString(forIdentifier: localeID) ?? localeID
    }
}

private struct ChatBackgroundView: View {
    var body: some View {
        LinearGradient(
            colors: [.blue.opacity(0.25), .purple.opacity(0.2), .cyan.opacity(0.2)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

private struct ChatMessageList: View {
    let messages: [ChatMessage]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(messages) { message in
                    ChatBubbleRow(text: message.text, isUser: message.isUser)
                }
            }
            .padding(.horizontal)
            .padding(.top, 16)
            .padding(.bottom, 12)
        }
        // Keeps the whole area tappable when there are few or no messages.
        .contentShape(.rect)
    }
}

private struct ChatBubbleRow: View {
    let text: String
    let isUser: Bool

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 48) }

            Text(text)
                .font(.body)
                .foregroundStyle(isUser ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    isUser
                        ? AnyShapeStyle(Color.accentColor)
                        : AnyShapeStyle(.regularMaterial),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )

            if !isUser { Spacer(minLength: 48) }
        }
    }
}

private struct RecordingModeToggle: View {
    @Binding var isRecordingEnabled: Bool

    var body: some View {
        Toggle("Recording", isOn: $isRecordingEnabled)
            .font(.subheadline.weight(.medium))
            .toggleStyle(.switch)
            .fixedSize()
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: .capsule)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal)
            .padding(.top, 8)
    }
}

private struct ChatInputBar: View {
    @Binding var text: String
    let isRecordingEnabled: Bool
    var isInputFocused: FocusState<Bool>.Binding
    let onSendRecording: () -> Void
    let onSubmit: (String) -> Void

    @State private var audioSimulator = AudioLevelSimulator()
    @State private var isSimulating = false

    var body: some View {
        AgentField(
            text: $text,
            placeholder: "Ask anything...",
            audioLevel: audioSimulator.level,
            isRecordingEnabled: isRecordingEnabled,
            onMicrophoneTap: {
                isSimulating.toggle()
            },
            onCancelRecording: {
                isSimulating = false
            },
            onSendRecording: {
                isSimulating = false
                onSendRecording()
            },
            onSubmit: onSubmit
        )
        .focused(isInputFocused)
        .padding(.horizontal)
        .padding(.bottom, 12)
        .task(id: isSimulating) {
            guard isSimulating else { return }
            await audioSimulator.run()
        }
    }
}

#Preview {
    ContentView()
}
