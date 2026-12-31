//
//  InboxView.swift
//  LumenMail
//
//  A low-load inbox: one thing to start with, a few short rows, and the rest
//  folded away until it is wanted.
//

import SwiftUI

private struct FocusRequest: Identifiable {
    let id: String
}

struct InboxView: View {
    @EnvironmentObject private var store: MailStore
    @AppStorage(CalmKeys.inboxBatch) private var inboxBatch = 3
    @AppStorage(CalmKeys.showCounts) private var showCounts = true

    @State private var path: [String] = []
    @State private var searchText = ""
    @State private var composeConfig: ComposeConfig?
    @State private var focusRequest: FocusRequest?
    @State private var showMoreReplies = false
    @State private var showCanWait = false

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
                    showMoreReplies = false
                    showCanWait = false
                }
                .onChange(of: store.activeAccountID) { _, _ in
                    path = []
                    searchText = ""
                    showMoreReplies = false
                    showCanWait = false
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
                ThreadDetailView(threadID: threadID, onDoneToInbox: { path = [] })
            }
        }
        .sheet(item: $composeConfig) { config in
            ComposeView(config: config)
                .environmentObject(store)
        }
        .fullScreenCover(item: $focusRequest) { request in
            FocusModeView(threadID: request.id) {
                focusRequest = nil
            }
            .environmentObject(store)
        }
    }

    // MARK: - Navigation bar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Section("Folders") {
                    ForEach(MailFolder.allCases) { folder in
                        Button {
                            store.selectedFolder = folder
                        } label: {
                            Label(folder.title, systemImage: folder.icon)
                        }
                    }
                }
                Section("Accounts") {
                    ForEach(store.allAccounts) { account in
                        Button {
                            store.setActiveAccount(account.id)
                        } label: {
                            Label(
                                account.isDemo ? "Sample mailbox" : "\(account.displayName) · \(account.provider.title)",
                                systemImage: account.id == store.activeAccountID ? "checkmark" : account.provider.icon
                            )
                        }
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
                        message: "Try a name, subject, or word."
                    )
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(results) { threadRow($0) }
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
        let top = split.needsYou.first
        let more = Array(split.needsYou.dropFirst())

        Section {
            StartHereCard(
                thread: top,
                moreReplies: more.count,
                canWait: split.canWait.count,
                onOpen: { id in path.append(id) },
                onFocus: { id in focusRequest = FocusRequest(id: id) }
            )
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 10, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }

        if !more.isEmpty {
            let batch = max(1, inboxBatch)
            let visible = showMoreReplies ? more : Array(more.prefix(batch))
            Section {
                ForEach(visible) { threadRow($0) }
                if more.count > batch {
                    Button {
                        Calm.animate { showMoreReplies.toggle() }
                    } label: {
                        Text(showMoreReplies ? "Show fewer" : "Show more")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 2, leading: 28, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            } header: {
                sectionHeader("Also needs a reply", count: more.count)
            }
        }

        if !split.canWait.isEmpty {
            Section {
                Button {
                    Calm.animate { showCanWait.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text("Can wait")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                        if showCounts {
                            Text("\(split.canWait.count)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Theme.card, in: Capsule())
                                .overlay(Capsule().stroke(Theme.cardStroke, lineWidth: 1))
                        }
                        Spacer()
                        Image(systemName: showCanWait ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 4, leading: 24, bottom: 4, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                if showCanWait {
                    ForEach(split.canWait) { threadRow($0) }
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
            }
        }
    }

    private func sectionHeader(_ text: String, count: Int? = nil) -> some View {
        SectionLabel(text: text, count: count)
            .padding(.horizontal, 4)
            .padding(.top, 8)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.canvas)
    }

    private func threadRow(_ thread: EmailThread) -> some View {
        Button {
            path.append(thread.id)
        } label: {
            ThreadRow(thread: thread, analysis: store.analysis(for: thread), me: store.me)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .swipeActions(edge: .trailing, allowsFullSwipe: thread.folder != .trash) {
            trailingActions(thread)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            leadingActions(thread)
        }
        .contextMenu {
            Button {
                focusRequest = FocusRequest(id: thread.id)
            } label: {
                Label("Focus mode", systemImage: "scope")
            }
        }
    }

    @ViewBuilder
    private func trailingActions(_ thread: EmailThread) -> some View {
        if thread.folder == .trash {
            Button(role: .destructive) {
                Calm.animate { store.deleteForever(thread.id) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        } else if thread.folder == .snoozed {
            Button {
                Calm.animate { store.unsnooze(thread.id) }
            } label: {
                Label("Inbox", systemImage: "tray.and.arrow.down")
            }
            .tint(Theme.accent)
            Button(role: .destructive) {
                Calm.animate { store.moveToTrash(thread.id) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        } else {
            if thread.folder == .archive {
                Button {
                    Calm.animate { store.restoreToInbox(thread.id) }
                } label: {
                    Label("Inbox", systemImage: "tray.and.arrow.down")
                }
                .tint(Theme.accent)
            } else {
                Button {
                    Calm.animate { store.archive(thread.id) }
                } label: {
                    Label("Archive", systemImage: "archivebox")
                }
                .tint(Theme.accent)
            }
            Button(role: .destructive) {
                Calm.animate { store.moveToTrash(thread.id) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func leadingActions(_ thread: EmailThread) -> some View {
        if thread.folder != .trash && thread.folder != .sent && thread.folder != .drafts {
            Button {
                Calm.animate { store.toggleRead(thread.id) }
            } label: {
                Label(thread.unread ? "Read" : "Unread", systemImage: thread.unread ? "envelope.open" : "envelope.badge")
            }
            .tint(Theme.accent)
        }
        Button {
            Calm.animate { store.toggleStar(thread.id) }
        } label: {
            Label(thread.starred ? "Unstar" : "Star", systemImage: thread.starred ? "star.slash" : "star")
        }
        .tint(Theme.goldInk)
    }
}

// MARK: - Start here card

private struct StartHereCard: View {
    @EnvironmentObject private var store: MailStore
    @AppStorage(CalmKeys.showCounts) private var showCounts = true

    let thread: EmailThread?
    let moreReplies: Int
    let canWait: Int
    let onOpen: (String) -> Void
    let onFocus: (String) -> Void

    var body: some View {
        if let thread {
            let analysis = store.analysis(for: thread)
            let person = thread.counterpart(me: store.me)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.accent)
                    Text("Start here")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }

                HStack(alignment: .center, spacing: 10) {
                    AvatarView(person: person, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(thread.subject)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }

                Text(analysis.summary)
                    .font(.subheadline)
                    .lineSpacing(3)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                if let deadline = analysis.deadline {
                    Label(deadlineLabel(deadline), systemImage: "clock")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.goldInk)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        openEmailButton(thread, fullWidth: true)
                        focusButton(thread, fullWidth: false)
                    }
                    VStack(spacing: 8) {
                        openEmailButton(thread, fullWidth: true)
                        focusButton(thread, fullWidth: true)
                    }
                }

                if moreReplies > 0 || canWait > 0 {
                    Text(footnote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.aiSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Theme.aiStroke, lineWidth: 1)
            )
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.accent)
                    Text("All clear")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                Text("Nothing needs a reply right now.")
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if canWait > 0 {
                    Text(
                        showCounts
                            ? "\(canWait) \(canWait == 1 ? "message" : "messages") can wait below."
                            : "Messages can wait below when you're ready."
                    )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.aiSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Theme.aiStroke, lineWidth: 1)
            )
        }
    }

    private var footnote: String {
        if !showCounts {
            if moreReplies > 0 && canWait > 0 { return "More need a reply, and some can wait." }
            if moreReplies > 0 { return "More need a reply below." }
            return "Some can wait below."
        }
        var parts: [String] = []
        if moreReplies > 0 {
            parts.append("\(moreReplies) more \(moreReplies == 1 ? "needs" : "need") a reply")
        }
        if canWait > 0 {
            parts.append("\(canWait) can wait")
        }
        return parts.joined(separator: " · ") + "."
    }

    private func openEmailButton(_ thread: EmailThread, fullWidth: Bool) -> some View {
        Button {
            onOpen(thread.id)
        } label: {
            HStack {
                Text("Open email")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Image(systemName: "arrow.right")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(Theme.cream)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(Theme.forest, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func focusButton(_ thread: EmailThread, fullWidth: Bool) -> some View {
        Button {
            onFocus(thread.id)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "scope")
                    .font(.caption.weight(.semibold))
                Text("Focus")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(Theme.card, in: Capsule())
            .overlay(Capsule().stroke(Theme.aiStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Focus mode")
    }

    private func deadlineLabel(_ deadline: String) -> String {
        guard let first = deadline.first else { return deadline }
        return first.uppercased() + deadline.dropFirst()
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

        HStack(alignment: .top, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                AvatarView(person: avatarPerson, size: 34)
                if thread.unread {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Theme.card, lineWidth: 1.5))
                        .offset(x: 1, y: -1)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(thread.listTitle(me: me))
                        .font(.subheadline.weight(thread.unread ? .bold : .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(thread.lastActivity.mailTimestamp)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(thread.subject)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(previewText(latestIsMine: latestIsMine))
                    .font(.footnote)
                    .foregroundStyle(.primary.opacity(0.82))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(thread.unread ? Theme.accent.opacity(0.24) : Theme.cardStroke, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func previewText(latestIsMine: Bool) -> String {
        let latest = thread.latestMessage
        if thread.folder == .drafts {
            let clean = Analyzer.cleanBody(latest.body)
            return clean.isEmpty ? "Empty draft" : MailText.trimTo(clean, max: 120)
        }
        if latestIsMine {
            return "You: " + MailText.trimTo(Analyzer.cleanBody(latest.body), max: 115)
        }
        if thread.folder == .inbox || thread.folder == .archive {
            return MailText.trimTo(analysis.summary, max: 120)
        }
        return MailText.trimTo(Analyzer.cleanBody(latest.body), max: 120)
    }
}
