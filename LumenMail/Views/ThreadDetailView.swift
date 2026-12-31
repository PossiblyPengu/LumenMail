//
//  ThreadDetailView.swift
//  LumenMail
//
//  One email at a time: the full message is shown, with a calm summary
//  pop-up at the bottom and one clear action.
//

import SwiftUI

struct ThreadDetailView: View {
    @EnvironmentObject private var store: MailStore
    @Environment(\.dismiss) private var dismiss

    let threadID: String
    var onDoneToInbox: (() -> Void)? = nil

    @State private var composeConfig: ComposeConfig?
    @State private var showDeleteConfirm = false
    @State private var showFocusMode = false
    @State private var showSnoozePicker = false
    @State private var snoozeDate = Date().addingTimeInterval(3600)
    @State private var meaning: MeaningResult?
    @State private var showMeaning = false
    @State private var isLoadingMeaning = false

    private var thread: EmailThread? {
        store.thread(by: threadID)
    }

    private var enrichmentKey: String {
        guard let thread else { return "missing" }
        return [
            thread.id,
            String(thread.messages.count),
            thread.latestMessage.id,
            thread.folder.rawValue,
            AIEngine.engineKey
        ].joined(separator: "|")
    }

    var body: some View {
        Group {
            if let thread {
                detailContent(thread)
            } else {
                ScrollView {
                    EmptyFolderView(
                        icon: "envelope.open",
                        title: "Email not found",
                        message: "It may have been deleted."
                    )
                    .padding(.top, 40)
                }
                .background(Theme.canvas.ignoresSafeArea())
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { toolbarContent }
        .sheet(item: $composeConfig) { config in
            ComposeView(config: config)
                .environmentObject(store)
        }
        .fullScreenCover(isPresented: $showFocusMode) {
            FocusModeView(threadID: threadID) {
                showFocusMode = false
                DispatchQueue.main.async {
                    if let onDoneToInbox {
                        onDoneToInbox()
                    } else {
                        dismiss()
                    }
                }
            }
            .environmentObject(store)
        }
        .task(id: enrichmentKey) {
            await MainActor.run {
                store.markRead(threadID)
            }
            await store.enrichThreadIfNeeded(threadID)
        }
        .confirmationDialog("Delete this email forever?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete forever", role: .destructive) {
                store.deleteForever(threadID)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showSnoozePicker) {
            snoozePickerSheet
                .presentationDetents([.height(340)])
                .presentationDragIndicator(.visible)
        }
    }

    private var snoozePickerSheet: some View {
        NavigationStack {
            ZStack {
                Theme.canvas.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Snooze until")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("It will wait in Snoozed and come back then.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    DatePicker(
                        "Return time",
                        selection: $snoozeDate,
                        in: Date().addingTimeInterval(300)...,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .datePickerStyle(.compact)
                    .font(.subheadline)
                    .padding(16)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Theme.cardStroke, lineWidth: 1)
                    )

                    Button {
                        let chosen = max(snoozeDate, Date().addingTimeInterval(60))
                        store.snooze(threadID, until: chosen)
                        showSnoozePicker = false
                        DispatchQueue.main.async { dismiss() }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "clock")
                                .font(.subheadline.weight(.semibold))
                            Text("Snooze")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(Theme.cream)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Theme.forest, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)
                }
                .padding(20)
            }
            .navigationTitle("Choose a time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showSnoozePicker = false }
                }
            }
        }
    }

    private func snooze(_ thread: EmailThread, until date: Date) {
        store.snooze(thread.id, until: date)
        dismiss()
    }

    // MARK: - Content

    private func detailContent(_ thread: EmailThread) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(thread)
                messageSection(thread)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if showsInsight(thread) {
                bottomSummaryPanel(thread)
            } else {
                bottomBar(thread)
            }
        }
    }

    private func header(_ thread: EmailThread) -> some View {
        let person = headerPerson(thread)
        let latest = thread.latestMessage

        return VStack(alignment: .leading, spacing: 10) {
            if thread.folder != .inbox {
                Text(thread.folder.title.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
            }

            Text(thread.subject)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            HStack(spacing: 10) {
                AvatarView(person: person, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(person.id == store.me.id ? "You" : person.name)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(headerDetail(thread))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(latest.date.fullMailTimestamp)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if thread.starred {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.goldInk)
                        .accessibilityLabel("Starred")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    private func headerPerson(_ thread: EmailThread) -> Person {
        let latest = thread.latestMessage
        if thread.folder == .drafts || thread.folder == .sent || latest.from.id == store.me.id {
            return store.me
        }
        return latest.from
    }

    private func headerDetail(_ thread: EmailThread) -> String {
        let latest = thread.latestMessage
        let mine = headerPerson(thread).id == store.me.id
        if mine {
            let names = latest.to.map(\.name).filter { !$0.isEmpty }
            return names.isEmpty ? "No recipients" : "to " + names.joined(separator: ", ")
        }
        let others = latest.to.filter { $0.id != store.me.id }.map(\.name).filter { !$0.isEmpty }
        return others.isEmpty ? "to you" : "to you, " + others.joined(separator: ", ")
    }

    private func showsInsight(_ thread: EmailThread) -> Bool {
        let isInboxOrArchive = thread.folder == .inbox || thread.folder == .archive
        return isInboxOrArchive && thread.latestMessage.from.id != store.me.id
    }

    // MARK: - Bottom summary pop-up

    private func bottomSummaryPanel(_ thread: EmailThread) -> some View {
        let analysis = store.analysis(for: thread)
        let isEnriching = store.isEnriching(thread.id)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.accent)
                Text("In short")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Spacer()
                if isEnriching {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text(analysisStatus(analysis))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Text(analysis.summary)
                .font(.subheadline)
                .lineSpacing(3)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if analysis.needsYou {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Next step")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(analysis.actionItems.first ?? "Reply when you're ready.")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(analysis.category == .newsletter ? "Just reading. No reply needed." : "No reply needed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let deadline = analysis.deadline {
                Label(deadlineHeadline(deadline), systemImage: "clock")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.goldInk)
            }

            if let warning = analysis.warning {
                WarningBanner(text: warning)
            }

            if !analysis.smartReplies.isEmpty {
                quickReplies(thread: thread, replies: analysis.smartReplies)
            }

            if showMeaning {
                meaningResult
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    meaningButton(thread, fullWidth: false)
                    replyButton(thread, fullWidth: false)
                }
                VStack(spacing: 8) {
                    meaningButton(thread, fullWidth: true)
                    replyButton(thread, fullWidth: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.aiSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Theme.aiStroke, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 14, x: 0, y: 4)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func quickReplies(thread: EmailThread, replies: [SmartReply]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Quick replies")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(replies) { reply in
                        Button {
                            composeConfig = ComposeConfig.reply(thread: thread, me: store.me, body: reply.text)
                        } label: {
                            Text(reply.label)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(Theme.card, in: Capsule())
                                .overlay(Capsule().stroke(Theme.aiStroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Reply: \(reply.label)")
                    }
                }
                .padding(.vertical, 1)
            }
        }
    }

    private func meaningButton(_ thread: EmailThread, fullWidth: Bool) -> some View {
        Button {
            toggleMeaning(thread)
        } label: {
            HStack(spacing: 6) {
                if isLoadingMeaning {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: "questionmark.bubble")
                        .font(.footnote.weight(.semibold))
                }
                Text("What does this mean?")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Theme.aiStroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("What does this mean?")
    }

    private func replyButton(_ thread: EmailThread, fullWidth: Bool) -> some View {
        Button {
            composeConfig = ComposeConfig.reply(thread: thread, me: store.me)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrowshape.turn.up.left.fill")
                    .font(.footnote.weight(.semibold))
                Text("Reply")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(Theme.cream)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(Theme.forest, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func deadlineHeadline(_ deadline: String) -> String {
        guard let first = deadline.first else { return deadline }
        return first.uppercased() + deadline.dropFirst()
    }

    private func analysisStatus(_ analysis: ThreadAnalysis) -> String {
        switch analysis.source {
        case .local: return "Simple on-device"
        case .deviceModel: return "Apple Intelligence"
        case .model: return "Lumen Cloud"
        }
    }

    // MARK: - What does this mean?

    @ViewBuilder
    private var meaningResult: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let meaning {
                Text(meaning.text)
                    .font(.footnote)
                    .lineSpacing(3)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if let warning = meaning.warning {
                    WarningBanner(text: warning)
                }
                Text(meaning.source.label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Reading the tone…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.aiStroke, lineWidth: 1)
        )
    }

    private func toggleMeaning(_ thread: EmailThread) {
        if showMeaning {
            showMeaning = false
            return
        }
        showMeaning = true
        let targetID = thread.id
        guard meaning == nil, !isLoadingMeaning else { return }
        isLoadingMeaning = true
        let settings = AIEngine.currentSettings()
        let me = store.me
        Task { @MainActor in
            let result = await AIEngine.explainEmail(thread: thread, me: me, settings: settings)
            guard self.threadID == targetID else { return }
            self.meaning = result
            self.isLoadingMeaning = false
        }
    }

    // MARK: - Messages

    @ViewBuilder
    private func messageSection(_ thread: EmailThread) -> some View {
        VStack(spacing: 12) {
            ForEach(thread.messages) { message in
                messageCard(message)
            }
        }
    }

    private func messageCard(_ message: MailMessage) -> some View {
        let fromMe = message.from.id == store.me.id

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                AvatarView(person: message.from, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(fromMe ? "You" : message.from.name)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(recipientLine(message))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(message.date.fullMailTimestamp)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text(message.body)
                .font(.body)
                .lineSpacing(5)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if !message.attachments.isEmpty {
                VStack(spacing: 8) {
                    ForEach(message.attachments) { attachment in
                        attachmentRow(attachment)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fromMe ? Theme.aiSurface : Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(fromMe ? Theme.aiStroke : Theme.cardStroke, lineWidth: 1)
        )
    }

    private func recipientLine(_ message: MailMessage) -> String {
        if message.from.id == store.me.id {
            let names = message.to.map(\.name).filter { !$0.isEmpty }
            return names.isEmpty ? "No recipients" : "to " + names.joined(separator: ", ")
        }
        let others = message.to.filter { $0.id != store.me.id }.map(\.name).filter { !$0.isEmpty }
        if others.isEmpty { return "to you" }
        return "to you, " + others.joined(separator: ", ")
    }

    private func attachmentRow(_ attachment: MailAttachment) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "doc")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 26, height: 26)
                .background(Theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.name)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(attachment.size)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
        }
        .padding(10)
        .background(Theme.canvas.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Attachment \(attachment.name), \(attachment.size)")
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private func bottomBar(_ thread: EmailThread) -> some View {
        if thread.folder == .drafts {
            bottomActionButton(title: "Edit draft", icon: "square.and.pencil") {
                composeConfig = .draft(thread: thread)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
        } else if thread.folder == .inbox || thread.folder == .archive {
            bottomActionButton(title: "Reply", icon: "arrowshape.turn.up.left.fill") {
                composeConfig = ComposeConfig.reply(thread: thread, me: store.me)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
        } else if thread.folder == .trash {
            bottomActionButton(title: "Move to Inbox", icon: "tray.and.arrow.down") {
                store.restoreToInbox(thread.id)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
        } else if thread.folder == .snoozed {
            bottomActionButton(title: "Move to Inbox", icon: "tray.and.arrow.down") {
                store.unsnooze(thread.id)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }

    private func bottomActionButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Theme.cream)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(Theme.forest, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if let thread {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showFocusMode = true
                } label: {
                    Image(systemName: "scope")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .accessibilityLabel("Focus mode")

                Menu {
                    Button {
                        showFocusMode = true
                    } label: {
                        Label("Focus mode", systemImage: "scope")
                    }

                    Divider()

                    Button {
                        store.toggleStar(thread.id)
                    } label: {
                        Label(thread.starred ? "Unstar" : "Star", systemImage: thread.starred ? "star.slash" : "star")
                    }

                    if thread.folder != .sent && thread.folder != .drafts {
                        Button {
                            store.toggleRead(thread.id)
                        } label: {
                            Label(
                                thread.unread ? "Mark as read" : "Mark as unread",
                                systemImage: thread.unread ? "envelope.open" : "envelope.badge"
                            )
                        }
                    }

                    if thread.folder == .snoozed {
                        Button {
                            store.unsnooze(thread.id)
                            dismiss()
                        } label: {
                            Label("Move to Inbox", systemImage: "tray.and.arrow.down")
                        }
                    } else {
                        Menu {
                            Button("Later today") {
                                snooze(thread, until: SnoozeSchedule.laterToday())
                            }
                            Button("Tomorrow") {
                                snooze(thread, until: SnoozeSchedule.tomorrow())
                            }
                            Button("Next week") {
                                snooze(thread, until: SnoozeSchedule.nextWeek())
                            }
                            Button("Choose a time…") {
                                snoozeDate = Date().addingTimeInterval(3600)
                                showSnoozePicker = true
                            }
                        } label: {
                            Label("Snooze", systemImage: "clock")
                        }
                    }

                    if thread.folder == .sent || (thread.folder != .drafts && thread.latestMessage.from.id == store.me.id) {
                        Button {
                            store.setFollowUpReminder(thread.id, enabled: !store.followUpReminderIsSet(thread.id))
                        } label: {
                            Label(
                                store.followUpReminderIsSet(thread.id) ? "Turn off follow-up reminder" : "Remind me if no reply",
                                systemImage: store.followUpReminderIsSet(thread.id) ? "bell.slash" : "bell"
                            )
                        }
                    }

                    Divider()

                    if thread.folder == .trash {
                        Button {
                            store.restoreToInbox(thread.id)
                            dismiss()
                        } label: {
                            Label("Move to Inbox", systemImage: "tray.and.arrow.down")
                        }
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("Delete forever", systemImage: "trash")
                        }
                    } else {
                        if thread.folder == .archive {
                            Button {
                                store.restoreToInbox(thread.id)
                                dismiss()
                            } label: {
                                Label("Move to Inbox", systemImage: "tray.and.arrow.down")
                            }
                        } else {
                            Button {
                                store.archive(thread.id)
                                dismiss()
                            } label: {
                                Label("Archive", systemImage: "archivebox")
                            }
                        }
                        Button(role: .destructive) {
                            store.moveToTrash(thread.id)
                            dismiss()
                        } label: {
                            Label("Move to Trash", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .accessibilityLabel("More actions")
            }
        }
    }
}
