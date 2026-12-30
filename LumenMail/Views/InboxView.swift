//
//  InboxView.swift
//  LumenMail
//

import SwiftUI

private enum InboxScope: String {
    case focus
    case all
}

struct InboxView: View {
    @EnvironmentObject private var store: MailStore
    @Binding var selectedTab: AppTab

    @State private var path: [String] = []
    @State private var searchText = ""
    @State private var scope: InboxScope = .focus
    @State private var composeConfig: ComposeConfig?

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Theme.canvas.ignoresSafeArea()
                List {
                    listContent
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Theme.canvas)
                .onChange(of: store.selectedFolder) { _, _ in
                    searchText = ""
                }
            }
            .navigationTitle(store.selectedFolder.title)
            .navigationBarTitleDisplayMode(.large)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search \(store.selectedFolder.title.lowercased())"
            )
            .toolbar { toolbarContent }
            .navigationDestination(for: String.self) { threadID in
                ThreadDetailView(threadID: threadID)
            }
        }
        .sheet(item: $composeConfig) { config in
            ComposeView(config: config)
                .environmentObject(store)
        }
    }

    // MARK: - Navigation bar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                ForEach(MailFolder.allCases) { folder in
                    Button {
                        store.selectedFolder = folder
                    } label: {
                        let unread = store.unreadCount(in: folder)
                        Label(
                            unread > 0 ? "\(folder.title)  ·  \(unread) unread" : folder.title,
                            systemImage: folder.icon
                        )
                    }
                }
            } label: {
                Image(systemName: store.selectedFolder.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .accessibilityLabel("Choose mailbox")
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                composeConfig = .new
            } label: {
                Label("New message", systemImage: "square.and.pencil")
            }
            .accessibilityLabel("New message")
        }
    }

    // MARK: - List content

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private var listContent: some View {
        if isSearching {
            let results = store.searchThreads(in: store.selectedFolder, query: searchText)
            if results.isEmpty {
                Section {
                    EmptyFolderView(
                        icon: "magnifyingglass",
                        title: "No matches",
                        message: "Try a sender, a subject, or a word from the message."
                    )
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(results) { threadRow($0) }
                } header: {
                    sectionHeader("\(results.count) result\(results.count == 1 ? "" : "s")")
                }
            }
        } else if store.selectedFolder == .inbox {
            inboxContent
        } else {
            folderContent
        }
    }

    @ViewBuilder
    private var inboxContent: some View {
        let split = store.inboxSplit()

        Section {
            BriefingCard(
                needs: split.needsYou,
                waitingCount: split.canWait.count,
                onOpen: { id in path.append(id) },
                onBriefing: { selectedTab = .assistant }
            )
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            ScopeToggle(scope: $scope, needsCount: split.needsYou.count)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }

        if scope == .focus {
            if split.needsYou.isEmpty && split.canWait.isEmpty {
                inboxEmptyRow
            } else {
                if !split.needsYou.isEmpty {
                    Section {
                        ForEach(split.needsYou) { threadRow($0) }
                    } header: {
                        sectionHeader("Needs you", count: split.needsYou.count)
                    }
                }
                if !split.canWait.isEmpty {
                    Section {
                        ForEach(split.canWait) { threadRow($0) }
                    } header: {
                        sectionHeader("Can wait", count: split.canWait.count)
                    } footer: {
                        Text("Lumen moves updates and newsletters here so they stay out of your way.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, 2)
                            .padding(.bottom, 12)
                    }
                }
            }
        } else {
            let all = store.threads(in: .inbox)
            if all.isEmpty {
                inboxEmptyRow
            } else {
                Section {
                    ForEach(all) { threadRow($0) }
                } header: {
                    sectionHeader("All mail", count: all.count)
                }
            }
        }
    }

    @ViewBuilder
    private var folderContent: some View {
        let list = store.threads(in: store.selectedFolder)
        if list.isEmpty {
            Section {
                EmptyFolderView(
                    icon: store.selectedFolder.emptyIcon,
                    title: store.selectedFolder.emptyTitle,
                    message: store.selectedFolder.emptyMessage
                )
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        } else {
            Section {
                ForEach(list) { threadRow($0) }
            } header: {
                sectionHeader(store.selectedFolder.title, count: list.count)
            }
        }
    }

    private func sectionHeader(_ text: String, count: Int? = nil) -> some View {
        SectionLabel(text: text, count: count)
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.canvas)
    }

    private var inboxEmptyRow: some View {
        EmptyFolderView(
            icon: MailFolder.inbox.emptyIcon,
            title: MailFolder.inbox.emptyTitle,
            message: MailFolder.inbox.emptyMessage
        )
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func threadRow(_ thread: EmailThread) -> some View {
        Button {
            path.append(thread.id)
        } label: {
            ThreadRow(thread: thread, analysis: store.analysis(for: thread), me: store.me)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .swipeActions(edge: .trailing, allowsFullSwipe: thread.folder != .trash) {
            trailingActions(thread)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            leadingActions(thread)
        }
    }

    @ViewBuilder
    private func trailingActions(_ thread: EmailThread) -> some View {
        if thread.folder == .trash {
            Button(role: .destructive) {
                withAnimation(.snappy) { store.deleteForever(thread.id) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        } else {
            if thread.folder == .archive {
                Button {
                    withAnimation(.snappy) { store.restoreToInbox(thread.id) }
                } label: {
                    Label("Inbox", systemImage: "tray.and.arrow.down")
                }
                .tint(Theme.accent)
            } else {
                Button {
                    withAnimation(.snappy) { store.archive(thread.id) }
                } label: {
                    Label("Archive", systemImage: "archivebox")
                }
                .tint(Theme.accent)
            }
            Button(role: .destructive) {
                withAnimation(.snappy) { store.moveToTrash(thread.id) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func leadingActions(_ thread: EmailThread) -> some View {
        if thread.folder != .trash && thread.folder != .sent && thread.folder != .drafts {
            Button {
                withAnimation(.snappy) { store.toggleRead(thread.id) }
            } label: {
                Label(thread.unread ? "Read" : "Unread", systemImage: thread.unread ? "envelope.open" : "envelope.badge")
            }
            .tint(Theme.accent)
        }
        Button {
            withAnimation(.snappy) { store.toggleStar(thread.id) }
        } label: {
            Label(thread.starred ? "Unstar" : "Star", systemImage: thread.starred ? "star.slash" : "star")
        }
        .tint(Theme.goldInk)
    }
}

// MARK: - Briefing card

private struct BriefingCard: View {
    @EnvironmentObject private var store: MailStore

    let needs: [EmailThread]
    let waitingCount: Int
    let onOpen: (String) -> Void
    let onBriefing: () -> Void

    private var urgentCount: Int {
        needs.filter { store.analysis(for: $0).priority == .high }.count
    }

    private var headline: String {
        if needs.isEmpty { return "You're all caught up." }
        return needs.count == 1 ? "1 conversation needs a reply." : "\(needs.count) conversations need a reply."
    }

    private var subheadline: String {
        if needs.isEmpty {
            return "Nothing is waiting on a reply. Enjoy the quiet, or ask Lumen what can wait."
        }
        if urgentCount > 0 {
            let phrase = urgentCount == 1 ? "1 is high priority" : "\(urgentCount) are high priority"
            return "\(phrase). Lumen sorted everything by urgency, so you can start at the top."
        }
        return "Lumen sorted everything by urgency, so you can start at the top."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Theme.gold.opacity(0.18))
                        .frame(width: 30, height: 30)
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.gold)
                }
                Text("LUMEN BRIEF")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(Theme.cream.opacity(0.86))
                Spacer(minLength: 4)
                Text(Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Theme.cream.opacity(0.58))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(headline)
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(Theme.cream)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subheadline)
                    .font(.subheadline)
                    .foregroundStyle(Theme.cream.opacity(0.74))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let top = needs.first {
                let person = top.counterpart(me: store.me)
                Button {
                    onOpen(top.id)
                } label: {
                    HStack(spacing: 12) {
                        AvatarView(person: person, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TOP PRIORITY")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.9)
                                .foregroundStyle(Theme.gold)
                            Text(person.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.cream)
                                .lineLimit(1)
                            Text(top.subject)
                                .font(.caption)
                                .foregroundStyle(Theme.cream.opacity(0.68))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.cream.opacity(0.8))
                    }
                    .padding(12)
                    .background(Theme.cream.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Theme.cream.opacity(0.10), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 14) {
                Button(action: onBriefing) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.bold))
                        Text("Open briefing")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(Theme.forestDeep)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Theme.cream, in: Capsule())
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 1) {
                    Text("\(store.inboxUnreadCount) unread")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.cream.opacity(0.86))
                    Text("\(waitingCount) can wait")
                        .font(.caption2)
                        .foregroundStyle(Theme.cream.opacity(0.58))
                }
                Spacer(minLength: 0)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.forest, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Theme.cream.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: Theme.forest.opacity(0.18), radius: 18, x: 0, y: 10)
    }
}

// MARK: - Focus / All toggle

private struct ScopeToggle: View {
    @Binding var scope: InboxScope
    let needsCount: Int

    var body: some View {
        HStack(spacing: 4) {
            button(value: .focus, title: "Focus", icon: "sparkles", badge: needsCount)
            button(value: .all, title: "All mail", icon: "tray", badge: nil)
        }
        .padding(4)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().stroke(Theme.cardStroke, lineWidth: 1))
    }

    private func button(value: InboxScope, title: String, icon: String, badge: Int?) -> some View {
        let isSelected = scope == value
        return Button {
            withAnimation(.snappy(duration: 0.22)) { scope = value }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                if let badge, badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .foregroundStyle(isSelected ? Theme.cream : Theme.accent)
                        .background(
                            isSelected ? Theme.cream.opacity(0.18) : Theme.accent.opacity(0.12),
                            in: Capsule()
                        )
                }
            }
            .foregroundStyle(isSelected ? Theme.cream : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(isSelected ? Theme.forest : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Thread row

struct ThreadRow: View {
    let thread: EmailThread
    let analysis: ThreadAnalysis
    let me: Person

    var body: some View {
        let latest = thread.latestMessage
        let latestIsMine = latest.from.id == me.id
        let counterpart = thread.counterpart(me: me)
        let avatarPerson: Person = {
            if thread.folder == .drafts || (latestIsMine && !thread.messages.contains { $0.from.id != me.id }) {
                return latest.to.first { $0.id != me.id } ?? latest.to.first ?? counterpart
            }
            return counterpart
        }()

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    AvatarView(person: avatarPerson, size: 42)
                    if thread.unread {
                        Circle()
                            .fill(Theme.accent)
                            .frame(width: 11, height: 11)
                            .overlay(Circle().stroke(Theme.card, lineWidth: 2))
                            .offset(x: 2, y: 2)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(thread.listTitle(me: me))
                            .font(.subheadline.weight(thread.unread ? .bold : .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(thread.lastActivity.mailTimestamp)
                            .font(.caption2.weight(thread.unread ? .semibold : .regular))
                            .foregroundStyle(thread.unread ? Theme.accent : Color.secondary)
                    }
                    Text(thread.subject)
                        .font(.subheadline.weight(thread.unread ? .semibold : .regular))
                        .foregroundStyle(.primary.opacity(thread.unread ? 1 : 0.86))
                        .lineLimit(1)
                    Text(previewText(latestIsMine: latestIsMine))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 6) {
                tags(latestIsMine: latestIsMine)
                Spacer(minLength: 0)
                if thread.starred {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.goldInk)
                        .accessibilityLabel("Starred")
                }
                if !latest.attachments.isEmpty {
                    Image(systemName: "paperclip")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Has attachment")
                }
            }
            .padding(.leading, 54)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(thread.unread ? Theme.accent.opacity(0.24) : Theme.cardStroke, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.035), radius: 10, x: 0, y: 4)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func previewText(latestIsMine: Bool) -> String {
        let latest = thread.latestMessage
        if thread.folder == .drafts {
            let clean = Analyzer.cleanBody(latest.body)
            return clean.isEmpty ? "Empty draft" : MailText.trimTo(clean, max: 180)
        }
        if latestIsMine {
            return "You: " + MailText.trimTo(Analyzer.cleanBody(latest.body), max: 180)
        }
        if thread.folder == .inbox || thread.folder == .archive {
            return MailText.trimTo(analysis.summary, max: 190)
        }
        return MailText.trimTo(Analyzer.cleanBody(latest.body), max: 180)
    }

    @ViewBuilder
    private func tags(latestIsMine: Bool) -> some View {
        if thread.folder == .drafts {
            TagPill(text: "Draft", icon: "pencil", tint: Theme.goldInk)
        } else if thread.folder == .trash {
            TagPill(text: "Trash", icon: "trash", tint: .secondary)
        } else if latestIsMine {
            if thread.starred {
                TagPill(text: "Starred", icon: "star.fill", tint: Theme.goldInk)
            }
        } else if let deadline = analysis.deadline {
            TagPill(text: deadline, icon: "clock", tint: Theme.clay)
        } else if analysis.category == .meeting {
            TagPill(text: "Meeting", icon: "calendar", tint: Theme.goldInk)
        } else if analysis.category == .newsletter {
            TagPill(text: "Newsletter", icon: "newspaper", tint: .secondary)
        } else if analysis.needsYou {
            TagPill(text: "Needs you", icon: "sparkles", tint: Theme.accent)
        } else if analysis.category == .fyi && thread.folder == .inbox {
            TagPill(text: "FYI", icon: "info.circle", tint: .secondary)
        }
    }
}
