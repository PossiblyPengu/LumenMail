//
//  ComposeView.swift
//  LumenMail
//

import SwiftUI

struct ComposeConfig: Identifiable {
    enum Kind {
        case new
        case reply(threadID: String)
        case draft(threadID: String)
    }

    let id = UUID()
    let kind: Kind
    let recipients: [Person]
    let subject: String
    let body: String

    static var new: ComposeConfig {
        ComposeConfig(kind: .new, recipients: [], subject: "", body: "")
    }

    static func reply(thread: EmailThread, me: Person, body: String = "") -> ComposeConfig {
        ComposeConfig(
            kind: .reply(threadID: thread.id),
            recipients: [thread.replyRecipient(me: me)],
            subject: replySubject(thread.subject),
            body: body
        )
    }

    static func draft(thread: EmailThread) -> ComposeConfig {
        let latest = thread.latestMessage
        return ComposeConfig(
            kind: .draft(threadID: thread.id),
            recipients: latest.to.filter { $0.id != latest.from.id },
            subject: thread.subject,
            body: latest.body
        )
    }

    private static func replySubject(_ subject: String) -> String {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("re:") { return trimmed }
        return "Re: \(trimmed)"
    }
}

struct ComposeView: View {
    @EnvironmentObject private var store: MailStore
    @Environment(\.dismiss) private var dismiss

    let config: ComposeConfig

    @State private var toText: String
    @State private var subjectText: String
    @State private var bodyText: String
    @State private var isWorking = false
    @State private var isSending = false
    @State private var workingAction: WorkingAction?
    @State private var warning: String?
    @State private var validationMessage: String?
    @FocusState private var focusedField: Field?
    @StateObject private var dictation = SpeechDictationController()
    @State private var dictationBaseBody = ""
    @State private var micWasActiveOnPress = false

    private enum Field: Hashable {
        case to
        case subject
        case body
    }

    private enum WorkingAction: Equatable {
        case draft
        case rewrite(RewriteTone)
    }

    init(config: ComposeConfig) {
        self.config = config
        _toText = State(initialValue: config.recipients.map(\.email).joined(separator: ", "))
        _subjectText = State(initialValue: config.subject)
        _bodyText = State(initialValue: config.body)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let validationMessage {
                            WarningBanner(text: validationMessage)
                        }
                        if let warning {
                            WarningBanner(text: warning)
                        }

                        fieldsCard
                        draftFooter
                        aiCard
                    }
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.top, 10)
                    .padding(.bottom, 32)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .interactiveDismissDisabled(isWorking || isSending)
            .onChange(of: dictation.transcript) { _, transcript in
                guard !transcript.isEmpty else { return }
                bodyText = Self.joinDictation(base: dictationBaseBody, transcript: transcript)
            }
            .onDisappear {
                dictation.stop()
            }
        }
        .calmDisplay()
    }

    // MARK: - Navigation bar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { dismiss() }
                .disabled(isWorking || isSending)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button {
                send()
            } label: {
                if isSending || isWorking {
                    ProgressView()
                } else {
                    Text("Send").fontWeight(.semibold)
                }
            }
            .disabled(!canSend)
        }
    }

    // MARK: - Fields

    private var fieldsCard: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("TO")
                    .font(.system(.caption2, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(Theme.inkSoft)
                    .frame(minWidth: 58, alignment: .leading)
                TextField("name@example.com", text: $toText)
                    .font(.subheadline)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .to)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .subject }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().padding(.leading, 16)

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("SUBJECT")
                    .font(.system(.caption2, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(Theme.inkSoft)
                    .frame(minWidth: 58, alignment: .leading)
                TextField("Subject", text: $subjectText)
                    .font(.subheadline.weight(.medium))
                    .focused($focusedField, equals: .subject)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .body }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            ZStack(alignment: .topLeading) {
                if bodyText.isEmpty {
                    Text("Write your message…")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $bodyText)
                    .font(.body)
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .focused($focusedField, equals: .body)
                    .frame(height: 230)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)

            HStack(alignment: .center, spacing: 8) {
                if dictation.isActive {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 7, height: 7)
                    Text("Listening…")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                } else if let message = dictation.message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Tap or hold to speak.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 8)
                DictationMicButton(
                    isListening: dictation.isActive,
                    isDisabled: isWorking || isSending,
                    onPressDown: micPressDown,
                    onPressUp: micPressUp,
                    onAccessibilityTap: toggleDictation
                )
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
        )
        .shadow(color: Theme.cardShadow, radius: 12, x: 0, y: 2)
    }

    private var draftFooter: some View {
        HStack {
            Button {
                saveDraft()
            } label: {
                Label("Save draft", systemImage: "doc.badge.plus")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
            .disabled(isWorking || isSending)
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    // MARK: - AI dock

    private var aiCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.accent)
                Text("Need a hand?")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if isWorking && workingAction == .draft {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Text(aiDraftSubtitle)
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                runAIDraft()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.caption.weight(.bold))
                    Text(aiDraftTitle)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.aiStroke, lineWidth: Theme.hairline)
                )
            }
            .buttonStyle(.plain)
            .disabled(isWorking || isSending)

            if !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 8) {
                    ForEach(RewriteTone.allCases) { tone in
                        rewriteButton(tone)
                    }
                }
            }
        }
        .padding(Theme.cardPadding)
        .background(Theme.aiSurface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .stroke(Theme.aiStroke, lineWidth: Theme.hairline)
        )
        .shadow(color: Theme.cardShadow, radius: 12, x: 0, y: 2)
    }

    private func rewriteButton(_ tone: RewriteTone) -> some View {
        Button {
            runRewrite(tone)
        } label: {
            HStack(spacing: 6) {
                if isWorking && workingAction == .rewrite(tone) {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: tone.icon)
                        .font(.caption2.weight(.semibold))
                }
                Text(tone.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Theme.card, in: Capsule())
            .overlay(Capsule().stroke(Theme.aiStroke, lineWidth: Theme.hairline))
        }
        .buttonStyle(.plain)
        .disabled(isWorking || isSending)
    }

    // MARK: - Derived values

    private var title: String {
        switch config.kind {
        case .new: return "New message"
        case .reply: return "Reply"
        case .draft: return "Edit draft"
        }
    }

    private var recipients: [Person] {
        var known: [String: Person] = [:]
        for person in config.recipients {
            known[person.email.lowercased()] = person
        }

        let rawParts = toText
            .components(separatedBy: CharacterSet(charactersIn: ",;"))
            .flatMap { $0.split(whereSeparator: { $0.isWhitespace }) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        var seen = Set<String>()
        var result: [Person] = []
        for part in rawParts {
            let email = part.trimmingCharacters(in: CharacterSet(charactersIn: "<>")).lowercased()
            let pieces = email.split(separator: "@", omittingEmptySubsequences: false)
            guard pieces.count == 2, !pieces[0].isEmpty, !pieces[1].isEmpty, pieces[1].contains(".") else { continue }
            if seen.contains(email) { continue }
            seen.insert(email)
            if let existing = known[email] {
                result.append(existing)
            } else {
                result.append(Person.from(email: email))
            }
        }
        return result
    }

    private var canSend: Bool {
        !recipients.isEmpty
            && !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isWorking
            && !isSending
    }

    private var aiDraftTitle: String {
        let hasDraft = !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if case .reply = config.kind {
            return hasDraft ? "Redraft reply" : "Draft a reply"
        }
        return hasDraft ? "Redraft" : "Draft for me"
    }

    private var aiDraftSubtitle: String {
        let hasDraft = !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch config.kind {
        case .reply:
            return hasDraft ? "A fresh, short reply based on this email." : "A short reply you can edit before sending."
        case .new, .draft:
            return hasDraft ? "Make your draft shorter, friendlier, or more formal." : "A short first draft you can edit."
        }
    }

    // MARK: - Actions

    private func micPressDown() {
        micWasActiveOnPress = dictation.isActive
        if !micWasActiveOnPress {
            beginDictation()
        }
    }

    private func micPressUp(_ duration: TimeInterval) {
        if micWasActiveOnPress {
            dictation.stop()
        } else if duration >= 0.4 {
            dictation.stop()
        }
    }

    private func toggleDictation() {
        if dictation.isActive {
            dictation.stop()
        } else {
            beginDictation()
        }
    }

    private func beginDictation() {
        guard !isWorking, !isSending else { return }
        focusedField = nil
        dictationBaseBody = bodyText
        dictation.start()
    }

    private static func joinDictation(base: String, transcript: String) -> String {
        let spoken = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.isEmpty else { return base }
        if base.isEmpty { return spoken }
        if base.hasSuffix("\n") || base.hasSuffix(" ") { return base + spoken }
        return base + " " + spoken
    }

    private func runAIDraft() {
        guard !isWorking else { return }
        dictation.stop()
        warning = nil
        validationMessage = nil
        isWorking = true
        workingAction = .draft

        let notes = bodyText
        let currentRecipients = recipients
        let currentSubject = subjectText
        let currentKind = config.kind
        let settings = AIEngine.currentSettings()
        let me = store.me

        Task { @MainActor in
            let result: DraftResult
            switch currentKind {
            case .reply(let threadID):
                if let thread = self.store.thread(by: threadID) {
                    result = await AIEngine.generateReply(
                        thread: thread,
                        me: me,
                        settings: settings,
                        notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes
                    )
                } else {
                    result = await AIEngine.draftNewMessage(
                        recipients: currentRecipients,
                        subject: currentSubject,
                        notes: notes.isEmpty ? nil : notes,
                        me: me,
                        settings: settings
                    )
                }
            case .new, .draft:
                result = await AIEngine.draftNewMessage(
                    recipients: currentRecipients,
                    subject: currentSubject,
                    notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes,
                    me: me,
                    settings: settings
                )
            }

            let cleaned = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                self.bodyText = result.text
            }
            self.warning = result.warning
            self.isWorking = false
            self.workingAction = nil
        }
    }

    private func runRewrite(_ tone: RewriteTone) {
        guard !isWorking else { return }
        let original = bodyText
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        dictation.stop()
        warning = nil
        validationMessage = nil
        isWorking = true
        workingAction = .rewrite(tone)

        let settings = AIEngine.currentSettings()
        let me = store.me

        Task { @MainActor in
            let result = await AIEngine.rewriteText(text: original, tone: tone, me: me, settings: settings)
            let cleaned = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                self.bodyText = result.text
            }
            self.warning = result.warning
            self.isWorking = false
            self.workingAction = nil
        }
    }

    private func saveDraft() {
        dictation.stop()
        let cleanBody = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSubject = subjectText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch config.kind {
        case .draft(let threadID):
            store.saveDraft(threadID: threadID, to: recipients, subject: subjectText, body: cleanBody)
        case .new, .reply:
            if recipients.isEmpty && cleanSubject.isEmpty && cleanBody.isEmpty {
                dismiss()
                return
            }
            let fallbackSubject = cleanSubject.isEmpty ? "Untitled draft" : cleanSubject
            store.saveDraft(threadID: nil, to: recipients, subject: fallbackSubject, body: cleanBody)
        }
        dismiss()
    }

    private func send() {
        validationMessage = nil
        let cleanBody = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !recipients.isEmpty else {
            validationMessage = "Add at least one valid recipient before sending."
            return
        }
        guard !cleanBody.isEmpty else {
            validationMessage = "Write a message before sending."
            return
        }
        guard !isSending else { return }

        dictation.stop()
        let recipientList = recipients
        let cleanSubject = subjectText.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = config.kind
        isSending = true

        Task { @MainActor in
            let error: String?
            switch kind {
            case .new:
                error = await store.deliverNew(to: recipientList, subject: cleanSubject, body: cleanBody)
            case .reply(let threadID):
                error = await store.deliverReply(threadID: threadID, to: recipientList, body: cleanBody)
            case .draft(let threadID):
                error = await store.deliverDraft(threadID: threadID, to: recipientList, subject: cleanSubject, body: cleanBody)
            }
            isSending = false
            if let error {
                validationMessage = error
            } else {
                dismiss()
            }
        }
    }
}
