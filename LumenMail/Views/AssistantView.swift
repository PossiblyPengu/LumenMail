//
//  AssistantView.swift
//  LumenMail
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
    var model: String? = nil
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
        QuickPrompt(title: "Any deadlines?", icon: "clock", prompt: "Any deadlines?"),
        QuickPrompt(title: "What can wait?", icon: "pause.circle", prompt: "What can wait?")
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.canvas.ignoresSafeArea()

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if messages.isEmpty {
                                welcomeView
                            } else {
                                conversationView
                            }
                            Color.clear
                                .frame(height: 1)
                                .id("assistant-bottom")
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 18)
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
            .navigationTitle("Lumen")
            .navigationBarTitleDisplayMode(.large)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                composer
            }
        }
    }

    // MARK: - Welcome

    private var welcomeView: some View {
        let split = store.inboxSplit()

        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Theme.forest)
                        .frame(width: 56, height: 56)
                    Image(systemName: "sparkles")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Theme.gold)
                }

                Text("Your inbox, distilled.")
                    .font(.system(.title, design: .serif).weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("I'm Lumen, your mail assistant. I can catch you up, flag what needs a reply, surface deadlines, or find a message. On-device by default, with your Cloudflare backend when it's connected.")
                    .font(.subheadline)
                    .lineSpacing(3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                TagPill(text: "On-device", icon: "iphone", tint: Theme.accent)
                TagPill(
                    text: AIEngine.hasCloudAccess ? "Lumen Cloud connected" : "Lumen Cloud optional",
                    icon: "cloud",
                    tint: AIEngine.hasCloudAccess ? Theme.accent : .secondary
                )
            }

            HStack(spacing: 10) {
                statTile(value: "\(split.needsYou.count)", label: "need you", icon: "sparkles", tint: Theme.clay)
                statTile(value: "\(store.inboxUnreadCount)", label: "unread", icon: "envelope.badge", tint: Theme.accent)
                statTile(value: "\(split.canWait.count)", label: "can wait", icon: "pause.circle", tint: .secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("TRY ASKING")
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10)
                    ],
                    spacing: 10
                ) {
                    ForEach(prompts) { prompt in
                        Button {
                            send(prompt.prompt)
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: prompt.icon)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 18)
                                    .padding(.top, 1)
                                Text(prompt.title)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                            .padding(12)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(Theme.cardStroke, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statTile(value: String, label: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(.primary)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.cardStroke, lineWidth: 1)
        )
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
                .foregroundStyle(Theme.cream)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.forest, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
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
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                if let warning = message.warning {
                    WarningBanner(text: warning)
                }

                if let model = message.model {
                    TagPill(text: "Cloud AI · \(shortModel(model))", icon: "cloud", tint: Theme.accent)
                } else {
                    TagPill(text: "On-device", icon: "iphone", tint: .secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: 1)
            )
        }
    }

    private var thinkingBubble: some View {
        HStack(alignment: .top, spacing: 10) {
            sparkleBadge

            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Reading your inbox…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: 1)
            )
        }
    }

    private var sparkleBadge: some View {
        ZStack {
            Circle()
                .fill(Theme.forest)
                .frame(width: 28, height: 28)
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
            TextField("Ask about your inbox", text: $input, axis: .vertical)
                .font(.subheadline)
                .lineLimit(1...4)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit { send() }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Theme.cardStroke, lineWidth: 1)
                )

            Button {
                send()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.cream)
                    .frame(width: 40, height: 40)
                    .background(canSend ? Theme.forest : Theme.forest.opacity(0.35), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel("Send message")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.bar)
    }

    // MARK: - Actions

    private func send(_ preset: String? = nil) {
        let text = (preset ?? input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        if preset == nil { input = "" }
        inputFocused = false

        messages.append(AssistantMessage(role: .user, text: text))
        isThinking = true

        Task { @MainActor in
            let reply = await self.store.askAssistant(text)
            self.messages.append(
                AssistantMessage(
                    role: .assistant,
                    text: reply.text,
                    warning: reply.warning,
                    model: reply.model
                )
            )
            self.isThinking = false
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.25)) {
            proxy.scrollTo("assistant-bottom", anchor: .bottom)
        }
    }

    private func shortModel(_ model: String) -> String {
        let last = model.split(separator: "/").last.map(String.init) ?? model
        return MailText.trimTo(last, max: 30)
    }
}
