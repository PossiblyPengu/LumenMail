//
//  AssistantView.swift
//  LumenMail
//
//  Ask about the inbox in plain words. Answers stay short and start with what
//  matters.
//

import SwiftUI

private struct AssistantMessage: Identifiable {
    enum Role {
        case user
        case assistant
    }

    let id = UUID()
    let role: Role
    let text: String
    var warning: String? = nil
}

private struct QuickPrompt: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let prompt: String
}

struct AssistantView: View {
    @EnvironmentObject private var store: MailStore

    @State private var messages: [AssistantMessage] = []
    @State private var input = ""
    @State private var isThinking = false
    @FocusState private var inputFocused: Bool

    private let prompts: [QuickPrompt] = [
        QuickPrompt(title: "Catch me up", icon: "sparkles", prompt: "Catch me up"),
        QuickPrompt(title: "What needs a reply?", icon: "arrowshape.turn.up.left", prompt: "What needs a reply?"),
        QuickPrompt(title: "What can wait?", icon: "pause.circle", prompt: "What can wait?")
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.canvas.ignoresSafeArea()

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            ScreenHeader(
                                eyebrow: "Lumen assistant",
                                title: "Ask Lumen",
                                subtitle: messages.isEmpty
                                    ? "Ask about your inbox in plain words. I'll keep it short and tell you what to do next."
                                    : nil
                            )

                            if messages.isEmpty {
                                welcomeView
                            } else {
                                conversationView
                            }
                            Color.clear
                                .frame(height: 1)
                                .id("assistant-bottom")
                        }
                        .padding(.horizontal, Theme.screenPadding)
                        .padding(.top, 10)
                        .padding(.bottom, 22)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: messages.count) { _, _ in
                        scrollToBottom(proxy)
                    }
                    .onChange(of: isThinking) { _, _ in
                        scrollToBottom(proxy)
                    }
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                composer
            }
        }
    }

    // MARK: - Welcome

    private var welcomeView: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 10) {
                ForEach(prompts) { prompt in
                    Button {
                        send(prompt.prompt)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: prompt.icon)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 22)
                            Text(prompt.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.inkSoft)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 15)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
                        )
                        .shadow(color: Theme.cardShadow, radius: 10, x: 0, y: 2)
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(AIEngine.engineNote)
                .font(.caption)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Conversation

    @ViewBuilder
    private var conversationView: some View {
        ForEach(messages) { message in
            switch message.role {
            case .user:
                userBubble(message)
            case .assistant:
                assistantBubble(message)
            }
        }
        if isThinking {
            thinkingBubble
        }
    }

    private func userBubble(_ message: AssistantMessage) -> some View {
        HStack {
            Spacer(minLength: 52)
            Text(message.text)
                .font(.subheadline)
                .lineSpacing(2)
                .foregroundStyle(Theme.cream)
                .padding(.horizontal, 15)
                .padding(.vertical, 11)
                .background(Theme.forest, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func assistantBubble(_ message: AssistantMessage) -> some View {
        HStack(alignment: .top, spacing: 10) {
            sparkleBadge

            VStack(alignment: .leading, spacing: 10) {
                MarkdownText(text: message.text)
                    .font(.subheadline)
                    .lineSpacing(4)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                if let warning = message.warning {
                    WarningBanner(text: warning)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
            )
            .shadow(color: Theme.cardShadow, radius: 10, x: 0, y: 2)
        }
    }

    private var thinkingBubble: some View {
        HStack(alignment: .top, spacing: 10) {
            sparkleBadge

            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Thinking…")
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkSoft)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
            )
        }
    }

    private var sparkleBadge: some View {
        ZStack {
            Circle()
                .fill(Theme.forest)
                .frame(width: 26, height: 26)
            Image(systemName: "sparkles")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.gold)
        }
    }

    // MARK: - Composer

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isThinking
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Ask about your email", text: $input, axis: .vertical)
                .font(.subheadline)
                .lineLimit(1...4)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit { send() }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
                )

            Button {
                send()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.cream)
                    .frame(width: 42, height: 42)
                    .background(canSend ? Theme.forest : Theme.forest.opacity(0.30), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel("Send message")
        }
        .padding(.horizontal, Theme.screenPadding)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(Theme.canvas)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.divider)
                .frame(height: Theme.hairline)
        }
    }

    // MARK: - Actions

    private func send(_ preset: String? = nil) {
        let text = (preset ?? input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        if preset == nil { input = "" }
        inputFocused = false

        let history: [ConversationTurn] = messages.suffix(12).map { message in
            let role: String
            switch message.role {
            case .user: role = "user"
            case .assistant: role = "assistant"
            }
            return ConversationTurn(role: role, content: message.text)
        }

        messages.append(AssistantMessage(role: .user, text: text))
        isThinking = true

        Task { @MainActor in
            let reply = await self.store.askAssistant(text, history: history)
            self.messages.append(
                AssistantMessage(
                    role: .assistant,
                    text: reply.text,
                    warning: reply.warning
                )
            )
            self.isThinking = false
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        Calm.animateScroll {
            proxy.scrollTo("assistant-bottom", anchor: .bottom)
        }
    }
}
