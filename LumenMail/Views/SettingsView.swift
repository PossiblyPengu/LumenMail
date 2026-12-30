//
//  SettingsView.swift
//  LumenMail
//

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: MailStore
    @AppStorage("ai.useCloud") private var useCloud: Bool = true

    @State private var cloudURL = ""
    @State private var model = ""
    @State private var showResetConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        heroCard
                        accountCard
                        cloudCard
                        privacyCard
                        dataCard
                        footer
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .onAppear(perform: reload)
            .onChange(of: cloudURL) { _, newValue in
                AIEngine.setCloudURL(newValue)
                store.clearRemoteAnalyses()
            }
            .onChange(of: model) { _, newValue in
                AIEngine.setModel(newValue)
                store.clearRemoteAnalyses()
            }
            .onChange(of: useCloud) { _, newValue in
                if !newValue {
                    store.clearRemoteAnalyses()
                }
            }
            .confirmationDialog(
                "Reset the demo mailbox?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Reset mailbox", role: .destructive) {
                    store.resetDemoMailbox()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This replaces your current conversations, sent items, drafts, and folders with the original sample mailbox.")
            }
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Theme.forest)
                        .frame(width: 56, height: 56)
                    Image(systemName: "envelope.open.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.gold)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Lumen Mail")
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Calm, AI-powered email.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                TagPill(text: "On-device", icon: "iphone", tint: Theme.accent)
                TagPill(
                    text: AIEngine.hasCloudAccess ? "Lumen Cloud ready" : "Lumen Cloud optional",
                    icon: "cloud",
                    tint: AIEngine.hasCloudAccess ? Theme.accent : .secondary
                )
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.aiSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Theme.aiStroke, lineWidth: 1)
        )
    }

    // MARK: - Account

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                cardIcon("person.crop.circle", tint: Theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Account")
                        .font(.headline)
                    Text("Sample mailbox on this device")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
            }

            HStack(spacing: 12) {
                AvatarView(person: store.me, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.me.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(store.me.email)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                TagPill(text: "Demo", icon: "shippingbox", tint: Theme.goldInk)
            }

            Text("Lumen Mail starts with a local sample mailbox so you can try AI triage, replies, and the assistant right away. Connecting a real inbox is the next milestone.")
                .font(.footnote)
                .lineSpacing(2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .settingsCard()
    }

    // MARK: - Lumen Cloud

    private var cloudCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                cardIcon("cloud", tint: Theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lumen Cloud")
                        .font(.headline)
                    Text("Your own Cloudflare Worker · free Workers AI")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                TagPill(text: cloudStatusLabel, icon: cloudStatusIcon, tint: cloudStatusTint)
            }

            Text("No API keys live in the app. Deploy the Worker in backend/cloudflare (its README has the steps), then paste its URL here. Lumen sends only the thread or question you act on, and falls back on-device whenever the backend is unavailable.")
                .font(.footnote)
                .lineSpacing(2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(isOn: $useCloud) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Use Lumen Cloud")
                        .font(.subheadline.weight(.semibold))
                    Text("Cloud enrichment, drafting, and assistant answers")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("BACKEND URL")
                    .font(.caption2.weight(.bold))
                    .tracking(0.7)
                    .foregroundStyle(.secondary)
                TextField("https://lumen-mail-ai.you.workers.dev/v1", text: $cloudURL)
                    .font(.footnote.monospaced())
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(Theme.canvas.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(urlFieldHasIssue ? Theme.clay.opacity(0.6) : Theme.cardStroke, lineWidth: 1)
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("WORKERS AI MODEL")
                        .font(.caption2.weight(.bold))
                        .tracking(0.7)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Use default") {
                        model = AIEngine.defaultModel
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                }
                TextField(AIEngine.defaultModel, text: $model)
                    .font(.footnote.monospaced())
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(Theme.canvas.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Theme.cardStroke, lineWidth: 1)
                    )
            }

            cloudStatusMessage
        }
        .settingsCard()
    }

    private var normalizedURL: String {
        cloudURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isURLValid: Bool {
        guard let url = URL(string: normalizedURL),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    private var urlFieldHasIssue: Bool {
        !normalizedURL.isEmpty && !isURLValid
    }

    private var cloudStatusLabel: String {
        if !useCloud { return "Off" }
        if normalizedURL.isEmpty { return "On-device only" }
        return isURLValid ? "Connected" : "Check URL"
    }

    private var cloudStatusIcon: String {
        if !useCloud { return "pause.circle" }
        if normalizedURL.isEmpty { return "iphone" }
        return isURLValid ? "checkmark.circle.fill" : "exclamationmark.triangle"
    }

    private var cloudStatusTint: Color {
        if !useCloud || normalizedURL.isEmpty { return .secondary }
        return isURLValid ? Theme.accent : Theme.clay
    }

    @ViewBuilder
    private var cloudStatusMessage: some View {
        if notUsingCloud {
            statusLine(icon: "pause.circle", tint: .secondary, text: "Cloud AI is off. Summaries, drafts, and the assistant use the on-device engine.")
        } else if normalizedURL.isEmpty {
            statusLine(icon: "iphone", tint: Theme.accent, text: "Running on-device. Add your Worker URL to unlock cloud AI.")
        } else if !isURLValid {
            statusLine(icon: "exclamationmark.triangle.fill", tint: Theme.clay, text: "Enter a full URL starting with https://, for example https://lumen-mail-ai.you.workers.dev/v1.")
        } else {
            statusLine(icon: "checkmark.circle.fill", tint: Theme.accent, text: "Ready. Lumen will use your Cloudflare backend when online and fall back on-device if a request fails.")
        }
    }

    private var notUsingCloud: Bool {
        !useCloud
    }

    private func statusLine(icon: String, tint: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .padding(.top, 1)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Privacy

    private var privacyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                cardIcon("lock.shield", tint: Theme.accent)
                Text("Private by design")
                    .font(.headline)
                Spacer(minLength: 4)
            }

            privacyRow(icon: "iphone", title: "On-device first", detail: "Triage, summaries, suggested replies, and inbox answers work with no network and no account.")
            privacyRow(icon: "cloud", title: "Your backend, your rules", detail: "Cloud requests go only to the Worker URL you configure, never to a hard-coded AI provider.")
            privacyRow(icon: "arrow.uturn.backward", title: "Always a fallback", detail: "If the backend is slow, offline, or out of free allocation, Lumen answers on-device and tells you.")
        }
        .settingsCard()
    }

    private func privacyRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 20)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Data

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                cardIcon("tray.full", tint: Theme.goldInk)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Mailbox data")
                        .font(.headline)
                    Text("\(store.threads.count) conversations saved locally")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
            }

            Text("Your mailbox is stored as a local file on this device. Resetting restores the original demo conversations and clears drafts and changes you made.")
                .font(.footnote)
                .lineSpacing(2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button(role: .destructive) {
                showResetConfirm = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.footnote.weight(.semibold))
                    Text("Reset demo mailbox")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.clay)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(Theme.clay.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .settingsCard()
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Text("Lumen Mail · iOS basis 1.0")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("On-device intelligence, with an optional free Cloudflare backend.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.horizontal, 16)
    }

    // MARK: - Helpers

    private func cardIcon(_ name: String, tint: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint.opacity(0.12))
                .frame(width: 34, height: 34)
            Image(systemName: name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
        }
    }

    private func reload() {
        cloudURL = AIEngine.cloudURL()
        model = AIEngine.model()
    }
}

private extension View {
    func settingsCard() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: 1)
            )
    }
}
