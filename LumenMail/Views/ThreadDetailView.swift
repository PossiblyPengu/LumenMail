//
//  ThreadDetailView.swift
//  LumenMail
//

import SwiftUI

struct ThreadDetailView: View {
    @EnvironmentObject private var store: MailStore
    @Environment(\.dismiss) private var dismiss

    let threadID: String

    @State private var composeConfig: ComposeConfig?
    @State private var showDeleteConfirm = false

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
            AIEngine.hasCloudAccess ? "cloud" : "local"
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
                        title: "Conversation gone",
                        message: "This conversation is no longer in your mailbox."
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
        .task(id: enrichmentKey) {
            await MainActor.run {
                store.markRead(threadID)
            }
            await store.enrichThreadIfNeeded(threadID)
        }
        .confirmationDialog("Delete this conversation forever?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete forever", role: .destructive) {
                store.deleteForever(threadID)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Content

    private func detailContent(_ thread: EmailThread) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(thread)

                if showsInsight(thread) {
                    insightCard(thread)
                }

                VStack(spacing: 12) {
                    ForEach(thread.messages) { message in
                        messageCard(message)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar(thread)
        }
    }

    private func header(_ thread: EmailThread) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if hasHeaderTags(thread) {
                HStack(spacing: 6) {
                    headerTags(thread)
                }
            }
            Text(thread.subject)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    private func hasHeaderTags(_ thread: EmailThread) -> Bool {
        thread.starred || thread.unread || thread.folder != .inbox
    }

    @ViewBuilder
    private func headerTags(_ thread: EmailThread) -> some View {
        switch thread.folder {
        case .archive:
            TagPill(text: "Archived", icon: "archivebox", tint: .secondary)
        case .trash:
            TagPill(text: "Trash", icon: "trash", tint: .secondary)
        case .drafts:
            TagPill(text: "Draft", icon: "pencil", tint: Theme.goldInk)
        case .sent:
            TagPill(text: "Sent", icon: "paperplane", tint: Theme.accent)
        case .inbox, .starred:
            EmptyView()
        }
        if thread.starred {
            TagPill(text: "Starred", icon: "star.fill", tint: Theme.goldInk)
        }
        if thread.unread {
            TagPill(text: "Unread", icon: "circle.fill", tint: Theme.accent)
        }
    }

    private func showsInsight(_ thread: EmailThread) -> Bool {
        let isInboxOrArchive = thread.folder == .inbox || thread.folder == .archive
        return isInboxOrArchive && thread.latestMessage.from.id != store.me.id
    }

    // MARK: - AI insight

    private func insightCard(_ thread: EmailThread) -> some View {
        let analysis = store.analysis(for: thread)
        let isEnriching = store.isEnriching(thread.id)
        let status = analysisStatus(analysis, isEnriching: isEnriching)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 9) {
                ZStack {
                    Circle()
                        .fill(Theme.forest)
                        .frame(width: 30, height: 30)
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.gold)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lumen Insight")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                    Text(status)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if isEnriching {
                    ProgressView()
                        .controlSize(.small)
                }
                priorityPill(analysis)
            }

            Text(analysis.summary)
                .font(.subheadline)
                .lineSpacing(3)
                .foregroundStyle(.primary.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if !analysis.actionItems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("WHAT TO DO")
                        .font(.caption.weight(.bold))
                        .tracking(0.7)
                        .foregroundStyle(.secondary)
                    ForEach(Array(analysis.actionItems.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "circle")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.accent)
                                .padding(.top, 3)
                            Text(item)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                if let deadline = analysis.deadline {
                    TagPill(text: deadline, icon: "clock", tint: Theme.clay)
                }
                TagPill(
                    text: analysis.category.label,
                    icon: categoryIcon(analysis.category),
                    tint: categoryTint(analysis.category)
                )
            }

            if let warning = analysis.warning {
                WarningBanner(text: warning)
            }

            if !analysis.smartReplies.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("SUGGESTED REPLIES")
                        .font(.caption.weight(.bold))
                        .tracking(0.7)
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(analysis.smartReplies) { reply in
                                Button {
                                    composeConfig = ComposeConfig.reply(thread: thread, me: store.me, body: reply.text)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrowshape.turn.up.left")
                                            .font(.caption2.weight(.bold))
                                        Text(reply.label)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                    }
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
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.aiSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Theme.aiStroke, lineWidth: 1)
        )
    }

    private func analysisStatus(_ analysis: ThreadAnalysis, isEnriching: Bool) -> String {
        if isEnriching { return "Reading this thread with cloud AI…" }
        if analysis.source == .model, let model = analysis.model, !model.isEmpty {
            let shortName = model.split(separator: "/").last.map(String.init) ?? model
            return "Cloud AI · \(MailText.trimTo(shortName, max: 30))"
        }
        if analysis.warning != nil { return "On-device fallback" }
        return "On-device analysis"
    }

    private func priorityPill(_ analysis: ThreadAnalysis) -> TagPill {
        switch analysis.priority {
        case .high:
            return TagPill(text: "High priority", icon: "flame.fill", tint: Theme.clay)
        case .medium:
            return TagPill(text: "Medium priority", icon: "circle.lefthalf.filled", tint: Theme.goldInk)
        case .low:
            return TagPill(text: analysis.needsYou ? "Low priority" : "Can wait", icon: "clock", tint: .secondary)
        }
    }

    private func categoryIcon(_ category: MailCategory) -> String {
        switch category {
        case .action: return "bolt.fill"
        case .meeting: return "calendar"
        case .fyi: return "info.circle"
        case .newsletter: return "newspaper"
        }
    }

    private func categoryTint(_ category: MailCategory) -> Color {
        switch category {
        case .action: return Theme.accent
        case .meeting: return Theme.goldInk
        case .fyi, .newsletter: return .secondary
        }
    }

    // MARK: - Messages

    private func messageCard(_ message: MailMessage) -> some View {
        let fromMe = message.from.id == store.me.id

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                AvatarView(person: message.from, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fromMe ? "You" : message.from.name)
                        .font(.subheadline.weight(.semibold))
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
        .background(fromMe ? Theme.aiSurface : Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(fromMe ? Theme.aiStroke : Theme.cardStroke, lineWidth: 1)
        )
    }

    private func recipientLine(_ message: MailMessage) -> String {
        if message.from.id == store.me.id {
            let names = message.to.map(\.name).filter { !$0.isEmpty }
            return names.isEmpty ? "No recipients" : "to " + names.joined(separator: ", ")
        }
        let others = message.to.filter { $0.id != store.me.id }.map(\.name).filter { !$0.isEmpty }
        if others.isEmpty { return "to \(store.me.name)" }
        return "to \(store.me.name), " + others.joined(separator: ", ")
    }

    private func attachmentRow(_ attachment: MailAttachment) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.clay.opacity(0.12))
                    .frame(width: 34, height: 34)
                Image(systemName: "doc.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.clay)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(attachment.size)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Image(systemName: "paperclip")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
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
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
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
