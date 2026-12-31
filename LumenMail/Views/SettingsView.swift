//
//  SettingsView.swift
//  LumenMail
//
//  Few choices, short sentences, and connection details kept out of the way
//  until they are needed.
//

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: MailStore
    @AppStorage("ai.useCloud") private var useCloud: Bool = true
    @AppStorage(ReminderKeys.notificationsEnabled) private var remindersEnabled: Bool = true

    @State private var cloudURL = ""
    @State private var model = ""
    @State private var showDetails = false
    @State private var showResetConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        ScreenHeader(title: "Settings")
                        hero
                        accountCard
                        displayCard
                        remindersCard
                        cleanupCard
                        cloudCard
                        mailboxCard
                        footer
                    }
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.top, 10)
                    .padding(.bottom, 36)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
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
            .onChange(of: remindersEnabled) { _, newValue in
                store.updateNotificationSetting(enabled: newValue)
            }
            .confirmationDialog("Reset the sample mailbox?", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("Reset", role: .destructive) {
                    store.resetDemoMailbox()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This restores the original sample mail.")
            }
        }
    }

    // MARK: - Cards

    private var hero: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.forest)
                    .frame(width: 46, height: 46)
                Image(systemName: "envelope.open.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.gold)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Lumen Mail")
                    .font(Theme.serif(.title3, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(Theme.ink)
                Text("A calmer inbox.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSoft)
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.aiSurface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .stroke(Theme.aiStroke, lineWidth: Theme.hairline)
        )
        .shadow(color: Theme.cardShadow, radius: 12, x: 0, y: 2)
    }

    private var accountCard: some View {
        NavigationLink {
            AccountsView()
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "person.2")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    Text("Accounts")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.inkSoft)
                }

                HStack(spacing: 12) {
                    AvatarView(person: store.me, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.me.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text(store.me.email)
                            .font(.footnote)
                            .foregroundStyle(Theme.inkSoft)
                    }
                    Spacer(minLength: 4)
                }

                Text(accountSummary)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .settingsCard()
    }

    private var accountSummary: String {
        if let account = store.activeAccount {
            let status = store.syncStatus(for: account.id)
            if status.isSyncing {
                return "\(account.provider.title) · Syncing quietly…"
            }
            if let note = status.note, !note.isEmpty {
                return "\(account.provider.title) · \(note)"
            }
            return "\(account.provider.title) · Quiet sync on this iPhone."
        }
        return "Sample mailbox on this iPhone."
    }

    private var displayCard: some View {
        NavigationLink {
            CalmDisplayView()
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.accent.opacity(0.12))
                        .frame(width: 38, height: 38)
                    Image(systemName: "textformat.size")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Calm display")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Text("Text size, colors, motion, and Show more.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .settingsCard()
    }

    private var remindersCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "bell")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text("Gentle reminders")
                    .font(.headline)
                Spacer()
            }

            Toggle(isOn: $remindersEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Local notifications")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Text("Quiet notices when snoozed mail returns or a follow-up is due. No badges.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.accent)

            Text("Set a follow-up from a sent email's menu.")
                .font(.caption)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .settingsCard()
    }

    private var cleanupCard: some View {
        let senders = store.senderCleanupItems
        let unsubscribed = store.unsubscribedCleanupItems

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "tray.2")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text("Sender cleanup")
                    .font(.headline)
                Spacer()
            }

            if senders.isEmpty && unsubscribed.isEmpty {
                Text("Nothing to clean up right now.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            } else if senders.isEmpty {
                Text("Unsubscribed senders stay hidden from your inbox.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Senders with unread or skipped mail.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 10) {
                    ForEach(senders) { sender in
                        HStack(spacing: 10) {
                            AvatarView(person: Person(name: sender.name, email: sender.email), size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(sender.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                Text(sender.detail)
                                    .font(.caption)
                                    .foregroundStyle(Theme.inkSoft)
                            }
                            Spacer(minLength: 4)
                            Button("Unsubscribe") {
                                store.unsubscribeSender(sender.email)
                            }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Theme.accent.opacity(0.10), in: Capsule())
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if !unsubscribed.isEmpty {
                Divider()
                Text("Unsubscribed")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
                VStack(spacing: 10) {
                    ForEach(unsubscribed) { sender in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(sender.name)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                Text("Hidden from Inbox")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.inkSoft)
                            }
                            Spacer(minLength: 4)
                            Button("Show again") {
                                store.resubscribeSender(sender.email)
                            }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .buttonStyle(.plain)
                            .padding(.vertical, 6)
                        }
                    }
                }
            }
        }
        .settingsCard()
    }

    private var cloudCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "cloud")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text("Lumen Cloud")
                    .font(.headline)
                Spacer()
                Text(cloudStatusLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(cloudStatusTint)
            }

            Toggle("Use Lumen Cloud", isOn: $useCloud)
                .font(.subheadline.weight(.semibold))
                .tint(Theme.accent)

            Text(cloudNote)
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Button {
                Calm.animate { showDetails.toggle() }
            } label: {
                HStack {
                    Text("Connection details")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    Spacer()
                    Image(systemName: showDetails ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showDetails {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        fieldLabel("BACKEND URL")
                        TextField("https://lumen-mail-ai.you.workers.dev/v1", text: $cloudURL)
                            .font(.footnote.monospaced())
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(urlHasIssue ? Theme.clay.opacity(0.55) : Theme.cardStroke, lineWidth: Theme.hairline)
                            )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            fieldLabel("MODEL")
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
                            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
                            )
                    }

                    Text("Deploy the Worker in backend/cloudflare, then paste its URL here.")
                        .font(.caption)
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .settingsCard()
    }

    private var mailboxCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "tray.full")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text("Mailbox")
                    .font(.headline)
                Spacer()
            }

            Text("Sample mail is saved on this iPhone.")
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)

            Button(role: .destructive) {
                showResetConfirm = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.footnote.weight(.semibold))
                    Text("Reset sample mailbox")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.clay)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(Theme.clay.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.clay.opacity(0.22), lineWidth: Theme.hairline)
                )
            }
            .buttonStyle(.plain)
        }
        .settingsCard()
    }

    private var footer: some View {
        Text("Lumen Mail · Works offline")
            .font(.caption2)
            .foregroundStyle(Theme.inkSoft)
            .padding(.top, 6)
    }

    // MARK: - Helpers

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(0.6)
            .foregroundStyle(Theme.inkSoft)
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

    private var urlHasIssue: Bool {
        !normalizedURL.isEmpty && !isURLValid
    }

    private var cloudIsActive: Bool {
        useCloud && !normalizedURL.isEmpty && isURLValid
    }

    private var cloudStatusLabel: String {
        if useCloud && !normalizedURL.isEmpty {
            return isURLValid ? "Connected" : "Check URL"
        }
        return AIEngine.isOnDeviceModelAvailable ? "Apple Intelligence" : "Basic"
    }

    private var cloudStatusTint: Color {
        if useCloud && !normalizedURL.isEmpty && !isURLValid { return Theme.clay }
        return cloudIsActive ? Theme.accent : .secondary
    }

    private var cloudNote: String {
        if !useCloud {
            return AIEngine.isOnDeviceModelAvailable
                ? "Cloud is off. Using Apple Intelligence on this iPhone."
                : "Cloud is off. Using the built-in on-device tools."
        }
        if normalizedURL.isEmpty {
            return AIEngine.isOnDeviceModelAvailable
                ? "Using Apple Intelligence on this iPhone. Add a Cloudflare URL for cloud answers."
                : "Using the built-in on-device tools. Add a Cloudflare URL for cloud answers."
        }
        if !isURLValid {
            return "Check the backend URL. It should start with https://."
        }
        return "Connected. Falls back on-device if the backend is unavailable."
    }

    private func reload() {
        cloudURL = AIEngine.cloudURL()
        model = AIEngine.model()
    }
}
