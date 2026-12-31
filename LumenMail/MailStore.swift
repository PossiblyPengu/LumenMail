//
//  MailStore.swift
//  LumenMail
//
//  The single source of truth for the mailbox: local persistence, folder
//  queries, mail actions, account sync, and AI enrichment state.
//

import Foundation
import SwiftUI

final class MailStore: ObservableObject {
    @Published private(set) var threads: [EmailThread] = []
    @Published var selectedFolder: MailFolder = .inbox
    @Published private(set) var remoteAnalyses: [String: ThreadAnalysis] = [:]
    @Published private(set) var enrichingThreadIDs: Set<String> = []
    @Published private(set) var accounts: [MailAccount] = []
    @Published private(set) var activeAccountID: String = MailAccount.demoID
    @Published private(set) var syncStatuses: [String: AccountSyncStatus] = [:]
    @Published private(set) var unsubscribedSenderEmails: [String] = []

    static let unsubscribedSendersKey = "mail.unsubscribedSenders"

    var me: Person {
        if let account = activeAccount {
            return Person(name: account.displayName, email: account.email)
        }
        return SeedData.me
    }

    private var analysisCache: [String: ThreadAnalysis] = [:]
    private let fileURL: URL
    private let accountsFileURL: URL
    private var pendingOpsByAccount: [String: [PendingRemoteOp]] = [:]
    private var isPushingPending = false
    private var isSyncing = false

    private struct AccountsStateFile: Codable {
        var accounts: [MailAccount]
        var activeAccountID: String
    }

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? MailStore.defaultFileURL()
        self.accountsFileURL = self.fileURL.deletingLastPathComponent().appendingPathComponent("accounts.json")
        unsubscribedSenderEmails = UserDefaults.standard.stringArray(forKey: Self.unsubscribedSendersKey) ?? []
        loadAccountsState()
        loadThreads(for: activeAccountID)
        processDueReminders()
    }

    // MARK: - Accounts

    var allAccounts: [MailAccount] {
        [.demo] + accounts
    }

    var activeAccount: MailAccount? {
        accounts.first { $0.id == activeAccountID }
    }

    var isDemoAccount: Bool {
        activeAccountID == MailAccount.demoID
    }

    func syncStatus(for accountID: String) -> AccountSyncStatus {
        if let status = syncStatuses[accountID] {
            return status
        }
        let saved = accounts.first { $0.id == accountID }?.lastSyncedAt
        return AccountSyncStatus(isSyncing: false, lastSyncedAt: saved, note: nil)
    }

    private func loadAccountsState() {
        guard let data = try? Data(contentsOf: accountsFileURL),
              let decoded = try? Self.decoder.decode(AccountsStateFile.self, from: data) else {
            accounts = []
            activeAccountID = MailAccount.demoID
            return
        }
        accounts = decoded.accounts
        if decoded.activeAccountID == MailAccount.demoID || decoded.accounts.contains(where: { $0.id == decoded.activeAccountID }) {
            activeAccountID = decoded.activeAccountID
        } else {
            activeAccountID = MailAccount.demoID
        }
        var statuses: [String: AccountSyncStatus] = [:]
        for account in accounts {
            statuses[account.id] = AccountSyncStatus(isSyncing: false, lastSyncedAt: account.lastSyncedAt, note: nil)
        }
        syncStatuses = statuses
    }

    private func saveAccountState() {
        do {
            try FileManager.default.createDirectory(
                at: accountsFileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let state = AccountsStateFile(accounts: accounts, activeAccountID: activeAccountID)
            let data = try Self.encoder.encode(state)
            try data.write(to: accountsFileURL, options: .atomic)
        } catch {
            print("LumenMail: could not save accounts — \(error.localizedDescription)")
        }
    }

    func setActiveAccount(_ id: String) {
        guard id == MailAccount.demoID || accounts.contains(where: { $0.id == id }) else { return }
        guard id != activeAccountID else { return }
        activeAccountID = id
        selectedFolder = .inbox
        remoteAnalyses = [:]
        enrichingThreadIDs = []
        loadThreads(for: id)
        processDueReminders()
        saveAccountState()
        if id != MailAccount.demoID {
            Task { @MainActor [weak self] in
                await self?.syncActiveAccount()
            }
        }
    }

    @MainActor
    func connectAccount(
        provider: MailProvider,
        name: String,
        email: String,
        username: String,
        password: String,
        incoming: MailServerSettings,
        outgoing: MailServerSettings,
        oauthTokens: OAuthTokenSet? = nil
    ) async throws -> MailAccount {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = MailAccount(
            id: UUID().uuidString,
            provider: provider,
            name: cleanName.isEmpty ? Person.from(email: cleanEmail).name : cleanName,
            email: cleanEmail,
            username: cleanUsername.isEmpty ? cleanEmail : cleanUsername,
            incoming: incoming,
            outgoing: outgoing,
            createdAt: Date(),
            lastSyncedAt: nil,
            folderMailboxes: nil,
            authMethod: oauthTokens == nil ? .password : .oauth
        )

        let verifyPassword = oauthTokens == nil ? password : ""
        let verifyToken = oauthTokens?.accessToken
        try await Task.detached(priority: .userInitiated) {
            try MailSyncService.verify(account: account, password: verifyPassword, accessToken: verifyToken)
        }.value

        if let oauthTokens {
            try AccountCredentials.saveOAuthTokens(oauthTokens, for: account.id)
        } else {
            try AccountCredentials.save(password, for: account.id)
        }

        accounts.append(account)
        activeAccountID = account.id
        selectedFolder = .inbox
        remoteAnalyses = [:]
        enrichingThreadIDs = []
        threads = []
        rebuildCache()
        save()
        saveAccountState()
        syncStatuses[account.id] = AccountSyncStatus(isSyncing: false, lastSyncedAt: nil, note: nil)

        await syncActiveAccount()
        return account
    }

    @MainActor
    private func mailCredentials(for account: MailAccount) async throws -> (password: String, accessToken: String?) {
        if account.usesOAuth {
            let accessToken = try await OAuthSignInService.validAccessToken(for: account)
            return ("", accessToken)
        }
        guard let password = AccountCredentials.password(for: account.id) else {
            throw MailServiceError.message("The password for this account is missing. Add the account again.")
        }
        return (password, nil)
    }

    func removeAccount(_ id: String) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        let wasActive = activeAccountID == id
        if wasActive {
            for thread in threads { ReminderCenter.cancelAll(for: thread.id) }
        }
        accounts.remove(at: index)
        AccountCredentials.delete(for: id)
        pendingOpsByAccount[id] = nil
        try? FileManager.default.removeItem(at: threadsURL(for: id))
        try? FileManager.default.removeItem(at: pendingOpsURL(for: id))
        syncStatuses[id] = nil
        if wasActive {
            activeAccountID = MailAccount.demoID
            selectedFolder = .inbox
            remoteAnalyses = [:]
            enrichingThreadIDs = []
            loadThreads(for: MailAccount.demoID)
        }
        saveAccountState()
    }

    // MARK: - Sync

    @MainActor
    func quietSyncLoop() async {
        processDueReminders()
        let hasRealMail = activeAccount != nil || !accounts.isEmpty
        if hasRealMail {
            await syncActiveAccount()
        }
        var lastSync = Date()
        while !Task.isCancelled {
            do {
                try await Task.sleep(nanoseconds: 30_000_000_000)
            } catch {
                break
            }
            guard !Task.isCancelled else { break }
            processDueReminders()
            if hasRealMail, activeAccount != nil, Date().timeIntervalSince(lastSync) >= 300 {
                await syncActiveAccount()
                lastSync = Date()
            }
        }
    }

    @MainActor
    func syncActiveAccount() async {
        guard let account = activeAccount else { return }
        guard !isSyncing else { return }
        let credentials: (password: String, accessToken: String?)
        do {
            credentials = try await mailCredentials(for: account)
        } catch {
            updateStatus(account.id) { status in
                status.isSyncing = false
                status.note = error.localizedDescription
            }
            return
        }

        isSyncing = true
        updateStatus(account.id) { $0.isSyncing = true }
        let ops = pendingOps(for: account.id)

        let result: Result<SyncOutcome, Error> = await Task.detached(priority: .utility) {
            Result {
                try MailSyncService.sync(
                    account: account,
                    password: credentials.password,
                    pendingOps: ops,
                    accessToken: credentials.accessToken
                )
            }
        }.value

        isSyncing = false

        switch result {
        case .success(let outcome):
            guard accounts.contains(where: { $0.id == account.id }) else { return }
            let processed = Set(ops.map(\.id))
            let remaining = pendingOps(for: account.id).filter { !processed.contains($0.id) }
            setPendingOps(remaining, for: account.id)

            if let index = accounts.firstIndex(where: { $0.id == account.id }) {
                accounts[index].lastSyncedAt = outcome.syncedAt
                accounts[index].folderMailboxes = outcome.folderMailboxes
                saveAccountState()
            }
            updateStatus(account.id) { status in
                status.isSyncing = false
                status.lastSyncedAt = outcome.syncedAt
                status.note = nil
            }
            if activeAccountID == account.id {
                let merged = mergeSyncedThreads(server: outcome.threads, existing: threads)
                threads = merged
                rebuildCache()
                save()
                processDueReminders()
            }
        case .failure(let error):
            let message: String
            if let mailError = error as? MailServiceError, mailError.isOffline {
                message = "Offline. Showing saved mail."
            } else {
                message = error.localizedDescription
            }
            updateStatus(account.id) { status in
                status.isSyncing = false
                status.note = message
            }
        }

        if !pendingOps(for: account.id).isEmpty, activeAccountID == account.id {
            schedulePendingFlush()
        }
        if activeAccountID != account.id, activeAccount != nil {
            Task { @MainActor [weak self] in
                await self?.syncActiveAccount()
            }
        }
    }

    private func mergeSyncedThreads(server: [EmailThread], existing: [EmailThread]) -> [EmailThread] {
        let now = Date()
        let snoozedThreads = existing.filter { thread in
            thread.folder == .snoozed && (thread.snoozedUntil ?? .distantFuture) > now
        }
        let snoozedIDs = Set(snoozedThreads.map(\.id))
        let followUps = existing.filter { $0.folder == .sent && $0.followUpReminderAt != nil }

        let serverMessageIDsByFolder: [MailFolder: Set<String>] = Dictionary(grouping: server, by: \.folder).mapValues { threads in
            Set(threads.flatMap { $0.messages.compactMap(\.rfcMessageID) }.map { $0.lowercased() })
        }
        let serverThreadIDs = Set(server.map(\.id)).subtracting(snoozedIDs)
        var localOnlyByThread: [String: [MailMessage]] = [:]
        var keptLocalThreads: [EmailThread] = []

        for thread in existing {
            if thread.folder == .snoozed { continue }
            let serverMessageIDs = serverMessageIDsByFolder[thread.folder] ?? []
            let locals = thread.messages.filter { message in
                guard !message.id.hasPrefix("imap-") else { return false }
                if let rfc = message.rfcMessageID?.lowercased(), serverMessageIDs.contains(rfc) {
                    return false
                }
                return true
            }
            guard !locals.isEmpty else { continue }
            if serverThreadIDs.contains(thread.id) {
                localOnlyByThread[thread.id, default: []].append(contentsOf: locals)
            } else if thread.folder == .drafts || thread.folder == .sent {
                var copy = thread
                copy.messages = locals
                keptLocalThreads.append(copy)
            }
        }

        var merged = server.filter { !snoozedIDs.contains($0.id) }.map { thread -> EmailThread in
            var copy = thread
            if let locals = localOnlyByThread[thread.id], !locals.isEmpty {
                var existingIDs = Set(copy.messages.compactMap(\.rfcMessageID))
                for message in locals where message.rfcMessageID == nil || !existingIDs.contains(message.rfcMessageID!) {
                    if let rfc = message.rfcMessageID { existingIDs.insert(rfc) }
                    copy.messages.append(message)
                }
                copy.messages.sort { $0.date < $1.date }
            }
            if copy.folder == .sent, copy.followUpReminderAt == nil {
                let key = MailSyncService.normalizedSubject(copy.subject)
                if let match = followUps.first(where: { MailSyncService.normalizedSubject($0.subject) == key }) {
                    copy.followUpReminderAt = match.followUpReminderAt
                    copy.followUpSentAt = match.followUpSentAt
                    if match.id != copy.id {
                        ReminderCenter.cancelFollowUp(threadID: match.id)
                        if let follow = copy.followUpReminderAt, follow > now {
                            let recipient = copy.messages.last?.to.first?.name ?? copy.counterpart(me: me).name
                            ReminderCenter.scheduleFollowUp(threadID: copy.id, at: follow, recipient: recipient, subject: copy.subject)
                        }
                    }
                }
            }
            return copy
        }
        merged.append(contentsOf: keptLocalThreads)
        merged.append(contentsOf: snoozedThreads)
        return merged
    }

    private func updateStatus(_ accountID: String, _ change: (inout AccountSyncStatus) -> Void) {
        var status = syncStatus(for: accountID)
        change(&status)
        syncStatuses[accountID] = status
    }

    private func schedulePendingFlush() {
        guard let account = activeAccount else { return }
        guard !isSyncing, !isPushingPending else { return }
        let ops = pendingOps(for: account.id)
        guard !ops.isEmpty else { return }

        isPushingPending = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            let credentials: (password: String, accessToken: String?)
            do {
                credentials = try await self.mailCredentials(for: account)
            } catch {
                self.isPushingPending = false
                self.updateStatus(account.id) { status in
                    status.note = error.localizedDescription
                }
                return
            }
            let result: Result<Void, Error> = await Task.detached(priority: .utility) {
                Result {
                    try MailSyncService.pushPendingOps(
                        account: account,
                        password: credentials.password,
                        ops: ops,
                        accessToken: credentials.accessToken
                    )
                }
            }.value
            self.isPushingPending = false
            switch result {
            case .success:
                let processed = Set(ops.map(\.id))
                let remaining = self.pendingOps(for: account.id).filter { !processed.contains($0.id) }
                self.setPendingOps(remaining, for: account.id)
                self.updateStatus(account.id) { status in
                    status.note = nil
                }
                if !remaining.isEmpty {
                    self.schedulePendingFlush()
                }
            case .failure(let error):
                if let mailError = error as? MailServiceError, mailError.isOffline {
                    self.updateStatus(account.id) { status in
                        status.note = "Offline. Changes will sync later."
                    }
                } else {
                    self.updateStatus(account.id) { status in
                        status.note = error.localizedDescription
                    }
                }
            }
        }
    }

    // MARK: - Pending operations

    private func pendingOps(for accountID: String) -> [PendingRemoteOp] {
        if let cached = pendingOpsByAccount[accountID] { return cached }
        guard let data = try? Data(contentsOf: pendingOpsURL(for: accountID)),
              let decoded = try? Self.decoder.decode([PendingRemoteOp].self, from: data) else {
            pendingOpsByAccount[accountID] = []
            return []
        }
        pendingOpsByAccount[accountID] = decoded
        return decoded
    }

    private func setPendingOps(_ ops: [PendingRemoteOp], for accountID: String) {
        pendingOpsByAccount[accountID] = ops
        let url = pendingOpsURL(for: accountID)
        if ops.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try Self.encoder.encode(ops)
            try data.write(to: url, options: .atomic)
        } catch {
            print("LumenMail: could not save pending changes — \(error.localizedDescription)")
        }
    }

    private func enqueueOp(_ op: PendingRemoteOp) {
        guard let account = activeAccount else { return }
        var ops = pendingOps(for: account.id)
        ops.append(op)
        setPendingOps(ops, for: account.id)
        schedulePendingFlush()
    }

    // MARK: - Persistence

    private static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("LumenMail", isDirectory: true)
            .appendingPathComponent("mailbox.json")
    }

    private func mailboxesDirectory() -> URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("mailboxes", isDirectory: true)
    }

    private func threadsURL(for accountID: String) -> URL {
        if accountID == MailAccount.demoID { return fileURL }
        return mailboxesDirectory().appendingPathComponent("\(accountID).json")
    }

    private func pendingOpsURL(for accountID: String) -> URL {
        mailboxesDirectory().appendingPathComponent("pending-\(accountID).json")
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func loadThreads(for accountID: String) {
        let url = threadsURL(for: accountID)
        if let data = try? Data(contentsOf: url),
           let decoded = try? Self.decoder.decode([EmailThread].self, from: data) {
            threads = decoded
            rebuildCache()
            return
        }
        if accountID == MailAccount.demoID {
            threads = SeedData.threads()
            rebuildCache()
            save()
        } else {
            threads = []
            rebuildCache()
        }
    }

    private func save() {
        writeThreads(threads, to: threadsURL(for: activeAccountID))
    }

    private func writeThreads(_ list: [EmailThread], to url: URL) {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try Self.encoder.encode(list)
            try data.write(to: url, options: .atomic)
        } catch {
            print("LumenMail: could not save mailbox — \(error.localizedDescription)")
        }
    }

    private func rebuildCache() {
        var next: [String: ThreadAnalysis] = [:]
        for thread in threads {
            next[thread.id] = Analyzer.analyzeThread(thread, me: me)
        }
        analysisCache = next
    }

    // MARK: - Queries

    var inboxUnreadCount: Int {
        threads.filter { $0.folder == .inbox && $0.unread && !isUnsubscribed($0) }.count
    }

    func unreadCount(in folder: MailFolder) -> Int {
        switch folder {
        case .inbox:
            return inboxUnreadCount
        case .starred:
            return threads.filter { $0.starred && $0.unread && $0.folder != .trash }.count
        default:
            return 0
        }
    }

    func thread(by id: String) -> EmailThread? {
        threads.first { $0.id == id }
    }

    func threads(in folder: MailFolder) -> [EmailThread] {
        switch folder {
        case .inbox:
            return threads
                .filter { $0.folder == .inbox && !isUnsubscribed($0) }
                .sorted { $0.lastActivity > $1.lastActivity }
        case .starred:
            return threads
                .filter { $0.starred && $0.folder != .trash }
                .sorted { $0.lastActivity > $1.lastActivity }
        default:
            return threads
                .filter { $0.folder == folder }
                .sorted { $0.lastActivity > $1.lastActivity }
        }
    }

    // MARK: - Sender cleanup

    private func isUnsubscribed(_ thread: EmailThread) -> Bool {
        let email = thread.counterpart(me: me).email.lowercased()
        return unsubscribedSenderEmails.contains(email)
    }

    private var inboxThreadsBySender: [String: [EmailThread]] {
        var groups: [String: [EmailThread]] = [:]
        for thread in threads where thread.folder == .inbox {
            let person = thread.counterpart(me: me)
            let key = person.email.lowercased()
            guard !key.isEmpty, key != me.email.lowercased() else { continue }
            groups[key, default: []].append(thread)
        }
        return groups
    }

    var senderCleanupItems: [SenderCleanupItem] {
        let groups = inboxThreadsBySender
        var items: [SenderCleanupItem] = []
        for (email, list) in groups where !unsubscribedSenderEmails.contains(email) {
            let name = list.compactMap { thread -> String? in
                let person = thread.counterpart(me: me)
                return person.name.isEmpty ? nil : person.name
            }.first ?? Person.from(email: email).name
            let unread = list.filter { $0.unread }.count
            let canWait = list.filter { thread in
                !thread.unread && !(analysis(for: thread).needsYou)
            }.count
            guard unread > 0 || canWait > 0 else { continue }
            items.append(SenderCleanupItem(name: name, email: email, unreadCount: unread, canWaitCount: canWait))
        }
        return Array(items.sorted { first, second in
            let left = first.unreadCount + first.canWaitCount
            let right = second.unreadCount + second.canWaitCount
            if left != right { return left > right }
            if first.unreadCount != second.unreadCount { return first.unreadCount > second.unreadCount }
            return first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
        }.prefix(5))
    }

    var unsubscribedCleanupItems: [SenderCleanupItem] {
        let groups = inboxThreadsBySender
        return unsubscribedSenderEmails.map { email in
            let list = groups[email] ?? []
            let name = list.compactMap { thread -> String? in
                let person = thread.counterpart(me: me)
                return person.name.isEmpty ? nil : person.name
            }.first ?? Person.from(email: email).name
            return SenderCleanupItem(name: name, email: email, unreadCount: 0, canWaitCount: 0)
        }
    }

    func unsubscribeSender(_ email: String) {
        let key = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty, !unsubscribedSenderEmails.contains(key) else { return }
        unsubscribedSenderEmails.append(key)
        saveUnsubscribedSenders()
    }

    func resubscribeSender(_ email: String) {
        let key = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard unsubscribedSenderEmails.contains(key) else { return }
        unsubscribedSenderEmails.removeAll { $0 == key }
        saveUnsubscribedSenders()
    }

    private func saveUnsubscribedSenders() {
        UserDefaults.standard.set(unsubscribedSenderEmails, forKey: Self.unsubscribedSendersKey)
    }

    func analysis(for thread: EmailThread) -> ThreadAnalysis {
        if let remote = remoteAnalyses[thread.id] { return remote }
        if let cached = analysisCache[thread.id] { return cached }
        return Analyzer.analyzeThread(thread, me: me)
    }

    func analysis(forID id: String) -> ThreadAnalysis? {
        guard let thread = thread(by: id) else { return nil }
        return analysis(for: thread)
    }

    func isEnriching(_ id: String) -> Bool {
        enrichingThreadIDs.contains(id)
    }

    func inboxSplit() -> (needsYou: [EmailThread], canWait: [EmailThread]) {
        let inbox = threads(in: .inbox)
        let needs = inbox
            .filter { analysis(forID: $0.id)?.needsYou == true }
            .sorted { first, second in
                let left = analysis(forID: first.id) ?? Analyzer.analyzeThread(first, me: me)
                let right = analysis(forID: second.id) ?? Analyzer.analyzeThread(second, me: me)
                if left.score != right.score { return left.score > right.score }
                return first.lastActivity > second.lastActivity
            }
        let waiting = inbox
            .filter { analysis(forID: $0.id)?.needsYou != true }
            .sorted { $0.lastActivity > $1.lastActivity }
        return (needs, waiting)
    }

    func searchThreads(in folder: MailFolder, query: String) -> [EmailThread] {
        let base = threads(in: folder)
        let lowerQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowerQuery.isEmpty else { return base }

        let tokens = lowerQuery
            .rxReplace(#"[^a-z0-9@._\s-]"#, with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)

        return base.filter { thread in
            var fields: [String] = [thread.subject]
            let counterpart = thread.counterpart(me: me)
            fields.append(counterpart.name)
            fields.append(counterpart.email)
            for message in thread.messages {
                fields.append(message.body)
                fields.append(message.from.name)
                fields.append(message.from.email)
                fields.append(contentsOf: message.to.map(\.name))
                fields.append(contentsOf: message.to.map(\.email))
                fields.append(contentsOf: message.attachments.map(\.name))
                fields.append(contentsOf: message.attachments.map(\.size))
            }
            let haystack = fields.joined(separator: "\n").lowercased()
            if haystack.contains(lowerQuery) { return true }
            guard !tokens.isEmpty else { return false }
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    // MARK: - Mail actions

    private func updateThread(_ id: String, invalidateRemote: Bool = true, _ change: (inout EmailThread) -> Void) {
        guard let index = threads.firstIndex(where: { $0.id == id }) else { return }
        var copy = threads
        change(&copy[index])
        let updated = copy[index]
        threads = copy
        analysisCache[id] = Analyzer.analyzeThread(updated, me: me)
        if invalidateRemote, remoteAnalyses[id] != nil {
            var next = remoteAnalyses
            next[id] = nil
            remoteAnalyses = next
        }
        save()
    }

    private func remoteUIDs(for thread: EmailThread) -> [UInt32] {
        thread.messages.compactMap { message in
            guard message.id.hasPrefix("imap-") else { return nil }
            return UInt32(message.id.dropFirst(5))
        }
    }

    func toggleStar(_ id: String) {
        updateThread(id, invalidateRemote: false) { $0.starred.toggle() }
        if let thread = thread(by: id) {
            let uids = remoteUIDs(for: thread)
            if let mailbox = thread.remoteMailbox, !uids.isEmpty {
                enqueueOp(PendingRemoteOp(kind: .setFlagged(uids: uids, mailbox: mailbox, flagged: thread.starred)))
            }
        }
    }

    func toggleRead(_ id: String) {
        updateThread(id, invalidateRemote: false) { $0.unread.toggle() }
        if let thread = thread(by: id) {
            let uids = remoteUIDs(for: thread)
            if let mailbox = thread.remoteMailbox, !uids.isEmpty {
                enqueueOp(PendingRemoteOp(kind: .setSeen(uids: uids, mailbox: mailbox, seen: !thread.unread)))
            }
        }
    }

    func markRead(_ id: String) {
        guard let thread = thread(by: id), thread.unread else { return }
        updateThread(id, invalidateRemote: false) { $0.unread = false }
        let uids = remoteUIDs(for: thread)
        if let mailbox = thread.remoteMailbox, !uids.isEmpty {
            enqueueOp(PendingRemoteOp(kind: .setSeen(uids: uids, mailbox: mailbox, seen: true)))
        }
    }

    func archive(_ id: String) {
        guard let thread = thread(by: id) else { return }
        let uids = remoteUIDs(for: thread)
        let source = thread.remoteMailbox
        ReminderCenter.cancelAll(for: id)
        updateThread(id) {
            $0.folder = .archive
            $0.unread = false
            $0.snoozedUntil = nil
            $0.followUpReminderAt = nil
            $0.followUpSentAt = nil
        }
        if let source, !uids.isEmpty {
            enqueueOp(PendingRemoteOp(kind: .move(uids: uids, from: source, toFolder: .archive)))
        }
    }

    func moveToTrash(_ id: String) {
        guard let thread = thread(by: id) else { return }
        let uids = remoteUIDs(for: thread)
        let source = thread.remoteMailbox
        ReminderCenter.cancelAll(for: id)
        updateThread(id) {
            $0.folder = .trash
            $0.unread = false
            $0.snoozedUntil = nil
            $0.followUpReminderAt = nil
            $0.followUpSentAt = nil
        }
        if let source, !uids.isEmpty {
            enqueueOp(PendingRemoteOp(kind: .move(uids: uids, from: source, toFolder: .trash)))
        }
    }

    func restoreToInbox(_ id: String) {
        guard let thread = thread(by: id) else { return }
        let uids = remoteUIDs(for: thread)
        let source = thread.remoteMailbox
        ReminderCenter.cancelSnooze(threadID: id)
        updateThread(id) {
            $0.folder = .inbox
            $0.unread = false
            $0.snoozedUntil = nil
        }
        if let source, !uids.isEmpty {
            enqueueOp(PendingRemoteOp(kind: .move(uids: uids, from: source, toFolder: .inbox)))
        }
    }

    // MARK: - Snooze and gentle reminders

    func snooze(_ id: String, until date: Date) {
        guard let thread = thread(by: id) else { return }
        let until = max(date, Date().addingTimeInterval(60))
        let sender = thread.counterpart(me: me).name
        let subject = thread.subject
        updateThread(id, invalidateRemote: false) {
            $0.folder = .snoozed
            $0.snoozedUntil = until
        }
        ReminderCenter.cancelSnooze(threadID: id)
        ReminderCenter.scheduleSnooze(threadID: id, until: until, sender: sender, subject: subject)
    }

    func unsnooze(_ id: String) {
        guard let thread = thread(by: id), thread.folder == .snoozed else { return }
        ReminderCenter.cancelSnooze(threadID: id)
        updateThread(id) {
            $0.folder = .inbox
            $0.snoozedUntil = nil
        }
    }

    func followUpReminderIsSet(_ id: String) -> Bool {
        thread(by: id)?.followUpReminderAt != nil
    }

    func setFollowUpReminder(_ id: String, enabled: Bool) {
        guard let thread = thread(by: id) else { return }
        let recipient = thread.messages.last?.to.first?.name ?? thread.counterpart(me: me).name
        let subject = thread.subject
        var scheduled: Date?
        updateThread(id, invalidateRemote: false) { thread in
            if enabled {
                let date = SnoozeSchedule.followUp()
                thread.followUpReminderAt = date
                thread.followUpSentAt = thread.latestMessage.date
                scheduled = date
            } else {
                thread.followUpReminderAt = nil
                thread.followUpSentAt = nil
            }
        }
        ReminderCenter.cancelFollowUp(threadID: id)
        if let scheduled {
            ReminderCenter.scheduleFollowUp(threadID: id, at: scheduled, recipient: recipient, subject: subject)
        }
    }

    func updateNotificationSetting(enabled: Bool) {
        if !enabled {
            ReminderCenter.cancelAllPending()
            return
        }
        let now = Date()
        for thread in threads {
            if thread.folder == .snoozed, let until = thread.snoozedUntil, until > now {
                ReminderCenter.scheduleSnooze(threadID: thread.id, until: until, sender: thread.counterpart(me: me).name, subject: thread.subject)
            }
            if let follow = thread.followUpReminderAt, follow > now {
                let recipient = thread.messages.last?.to.first?.name ?? ""
                ReminderCenter.scheduleFollowUp(threadID: thread.id, at: follow, recipient: recipient, subject: thread.subject)
            }
        }
    }

    func processDueReminders(now: Date = Date()) {
        var copy = threads
        var changed = false
        for index in copy.indices {
            if copy[index].folder == .snoozed, let until = copy[index].snoozedUntil, until <= now {
                copy[index].folder = .inbox
                copy[index].snoozedUntil = nil
                changed = true
            }
            if let followAt = copy[index].followUpReminderAt {
                let sentAt = copy[index].followUpSentAt ?? copy[index].latestMessage.date
                if hasReply(to: copy[index], after: sentAt, in: copy) {
                    copy[index].followUpReminderAt = nil
                    copy[index].followUpSentAt = nil
                    changed = true
                    ReminderCenter.cancelFollowUp(threadID: copy[index].id)
                } else if followAt <= now {
                    copy[index].followUpReminderAt = nil
                    copy[index].followUpSentAt = nil
                    changed = true
                }
            }
        }
        if changed {
            threads = copy
            rebuildCache()
            save()
        }
    }

    private func hasReply(to thread: EmailThread, after date: Date, in list: [EmailThread]) -> Bool {
        let key = MailSyncService.normalizedSubject(thread.subject)
        for candidate in list {
            for message in candidate.messages where message.date > date && message.from.id != me.id {
                if candidate.id == thread.id { return true }
                if !key.isEmpty, MailSyncService.normalizedSubject(candidate.subject) == key { return true }
            }
        }
        return false
    }

    func deleteForever(_ id: String) {
        ReminderCenter.cancelAll(for: id)
        if let thread = thread(by: id) {
            let uids = remoteUIDs(for: thread)
            if let mailbox = thread.remoteMailbox, !uids.isEmpty {
                enqueueOp(PendingRemoteOp(kind: .delete(uids: uids, mailbox: mailbox)))
            }
        }
        threads.removeAll { $0.id == id }
        analysisCache[id] = nil
        if remoteAnalyses[id] != nil {
            var next = remoteAnalyses
            next[id] = nil
            remoteAnalyses = next
        }
        save()
    }

    func sendReply(threadID: String, to recipients: [Person], body: String) {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        updateThread(threadID) { thread in
            let fallback = thread.replyRecipient(me: self.me)
            let recipientList = recipients.isEmpty ? [fallback] : recipients
            let message = MailMessage(from: self.me, to: recipientList, date: Date(), body: text)
            thread.messages.append(message)
            thread.unread = false
        }
    }

    @discardableResult
    func saveDraft(threadID: String?, to recipients: [Person], subject: String, body: String) -> String {
        let cleanSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalSubject = cleanSubject.isEmpty ? "Untitled draft" : cleanSubject
        let realAccount = activeAccount

        var oldDraftUIDs: [UInt32] = []
        var oldDraftMailbox: String?
        var previousDraftMessageID: String?
        let editingExistingDraft = threadID.flatMap { thread(by: $0) }.map { $0.folder == .drafts } ?? false
        if let threadID, let existing = thread(by: threadID), existing.folder == .drafts {
            oldDraftUIDs = remoteUIDs(for: existing)
            oldDraftMailbox = existing.remoteMailbox
            previousDraftMessageID = existing.messages.last?.rfcMessageID
        }

        let draftID: String
        if let threadID, let existing = thread(by: threadID), existing.folder == .drafts {
            draftID = threadID
            updateThread(threadID) { thread in
                thread.subject = finalSubject
                thread.unread = false
                if thread.messages.isEmpty {
                    thread.messages = [
                        MailMessage(
                            id: "draft-\(UUID().uuidString)",
                            from: self.me,
                            to: recipients,
                            date: Date(),
                            body: cleanBody,
                            rfcMessageID: realAccount == nil ? nil : Self.makeMessageID(email: self.me.email)
                        )
                    ]
                } else {
                    let last = thread.messages.count - 1
                    var message = thread.messages[last]
                    if realAccount != nil, message.id.hasPrefix("imap-") {
                        message.id = "draft-\(UUID().uuidString)"
                    }
                    message.from = self.me
                    message.to = recipients
                    message.date = Date()
                    message.body = cleanBody
                    if realAccount != nil, message.rfcMessageID == nil {
                        message.rfcMessageID = Self.makeMessageID(email: self.me.email)
                    }
                    thread.messages[last] = message
                }
            }
            _ = existing
        } else {
            draftID = "draft-\(UUID().uuidString)"
            let thread = EmailThread(
                id: draftID,
                folder: .drafts,
                subject: finalSubject,
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "draft-\(UUID().uuidString)",
                        from: me,
                        to: recipients,
                        date: Date(),
                        body: cleanBody,
                        rfcMessageID: realAccount == nil ? nil : Self.makeMessageID(email: me.email)
                    )
                ]
            )
            threads.append(thread)
            analysisCache[draftID] = Analyzer.analyzeThread(thread, me: me)
            save()
        }

        if realAccount != nil {
            if let oldDraftMailbox, !oldDraftUIDs.isEmpty {
                enqueueOp(PendingRemoteOp(kind: .delete(uids: oldDraftUIDs, mailbox: oldDraftMailbox), threadID: draftID))
            } else if editingExistingDraft, let previousDraftMessageID {
                enqueueOp(PendingRemoteOp(kind: .deleteDraftMessageID(previousDraftMessageID), threadID: draftID))
            }
            if let draftThread = thread(by: draftID), let message = draftThread.messages.last {
                let raw = draftRawData(thread: draftThread, message: message, recipients: recipients, subject: finalSubject, body: cleanBody)
                let appendOp = PendingRemoteOp(
                    kind: .append(folder: .drafts, raw: raw, flags: ["\\Draft", "\\Seen"], date: message.date),
                    threadID: draftID
                )
                replaceDraftAppend(appendOp)
            }
        }
        return draftID
    }

    private func replaceDraftAppend(_ op: PendingRemoteOp) {
        guard let account = activeAccount else { return }
        var ops = pendingOps(for: account.id)
        ops.removeAll { existing in
            guard existing.threadID == op.threadID else { return false }
            if case .append(.drafts, _, _, _) = existing.kind { return true }
            return false
        }
        ops.append(op)
        setPendingOps(ops, for: account.id)
        schedulePendingFlush()
    }

    private func draftRawData(thread: EmailThread, message: MailMessage, recipients: [Person], subject: String, body: String) -> Data {
        let mail = OutgoingMail(
            fromName: me.name,
            fromEmail: me.email,
            recipients: recipients,
            subject: subject.isEmpty ? "Untitled draft" : subject,
            body: body,
            date: message.date,
            messageID: message.rfcMessageID ?? Self.makeMessageID(email: me.email),
            inReplyTo: nil,
            references: []
        )
        return SMTPMessageBuilder.build(mail)
    }

    func sendDraft(threadID: String, to recipients: [Person], subject: String, body: String) {
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !recipients.isEmpty, !cleanBody.isEmpty else { return }
        updateThread(threadID) { thread in
            thread.folder = .sent
            thread.subject = cleanSubject.isEmpty ? "(No subject)" : cleanSubject
            thread.unread = false
            if thread.messages.isEmpty {
                thread.messages = [MailMessage(from: self.me, to: recipients, date: Date(), body: cleanBody)]
            } else {
                let last = thread.messages.count - 1
                var message = thread.messages[last]
                if self.activeAccount != nil, message.id.hasPrefix("imap-") {
                    message.id = "sent-\(UUID().uuidString)"
                }
                message.from = self.me
                message.to = recipients
                message.date = Date()
                message.body = cleanBody
                thread.messages[last] = message
            }
        }
    }

    @discardableResult
    func sendNew(to recipients: [Person], subject: String, body: String) -> String? {
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !recipients.isEmpty, !cleanBody.isEmpty else { return nil }
        let id = "sent-\(UUID().uuidString)"
        let thread = EmailThread(
            id: id,
            folder: .sent,
            subject: cleanSubject.isEmpty ? "(No subject)" : cleanSubject,
            unread: false,
            starred: false,
            messages: [MailMessage(from: me, to: recipients, date: Date(), body: cleanBody)]
        )
        threads.append(thread)
        analysisCache[id] = Analyzer.analyzeThread(thread, me: me)
        save()
        return id
    }

    // MARK: - Delivering new mail and replies

    @MainActor
    func deliverNew(to recipients: [Person], subject: String, body: String) async -> String? {
        guard let account = activeAccount else {
            _ = sendNew(to: recipients, subject: subject, body: body)
            return nil
        }
        return await deliver(account: account, kind: .new, threadID: nil, recipients: recipients, subject: subject, body: body)
    }

    @MainActor
    func deliverReply(threadID: String, to recipients: [Person], body: String) async -> String? {
        guard let account = activeAccount else {
            sendReply(threadID: threadID, to: recipients, body: body)
            return nil
        }
        return await deliver(account: account, kind: .reply, threadID: threadID, recipients: recipients, subject: "", body: body)
    }

    @MainActor
    func deliverDraft(threadID: String, to recipients: [Person], subject: String, body: String) async -> String? {
        guard let account = activeAccount else {
            sendDraft(threadID: threadID, to: recipients, subject: subject, body: body)
            return nil
        }
        return await deliver(account: account, kind: .draft, threadID: threadID, recipients: recipients, subject: subject, body: body)
    }

    private enum DeliveryKind {
        case new
        case reply
        case draft
    }

    @MainActor
    private func deliver(
        account: MailAccount,
        kind: DeliveryKind,
        threadID: String?,
        recipients: [Person],
        subject: String,
        body: String
    ) async -> String? {
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !recipients.isEmpty else { return "Add at least one valid recipient." }
        guard !cleanBody.isEmpty else { return "Write a message before sending." }
        let credentials: (password: String, accessToken: String?)
        do {
            credentials = try await mailCredentials(for: account)
        } catch {
            return error.localizedDescription
        }

        var outgoingSubject = cleanSubject
        var inReplyTo: String?
        var references: [String] = []
        var oldDraftUIDs: [UInt32] = []
        var oldDraftMailbox: String?
        var oldDraftMessageID: String?

        if let threadID, let thread = thread(by: threadID) {
            switch kind {
            case .reply:
                outgoingSubject = Self.replySubject(thread.subject)
                if let parent = thread.messages.last(where: { $0.rfcMessageID != nil }) {
                    let parentID = parent.rfcMessageID
                    inReplyTo = parentID
                    var refs = parent.rfcReferences ?? []
                    if let parentID, !refs.contains(parentID) { refs.append(parentID) }
                    references = refs
                }
            case .draft:
                oldDraftUIDs = remoteUIDs(for: thread)
                oldDraftMailbox = thread.remoteMailbox
                oldDraftMessageID = thread.messages.last?.rfcMessageID
            case .new:
                break
            }
        }

        let now = Date()
        let messageID = Self.makeMessageID(email: account.email)
        let outgoing = OutgoingMail(
            fromName: me.name,
            fromEmail: account.email,
            recipients: recipients,
            subject: outgoingSubject.isEmpty ? "(No subject)" : outgoingSubject,
            body: cleanBody,
            date: now,
            messageID: messageID,
            inReplyTo: inReplyTo,
            references: references
        )

        let result: Result<SendOutcome, Error> = await Task.detached(priority: .userInitiated) {
            Result {
                try MailSyncService.send(
                    account: account,
                    password: credentials.password,
                    mail: outgoing,
                    accessToken: credentials.accessToken
                )
            }
        }.value

        switch result {
        case .success:
            break
        case .failure(let error):
            return error.localizedDescription
        }

        let localMessage = MailMessage(
            id: "local-\(UUID().uuidString)",
            from: me,
            to: recipients,
            date: now,
            body: cleanBody,
            rfcMessageID: messageID,
            rfcInReplyTo: inReplyTo,
            rfcReferences: references
        )

        switch kind {
        case .new:
            let id = "sent-\(UUID().uuidString)"
            let thread = EmailThread(
                id: id,
                folder: .sent,
                subject: outgoingSubject.isEmpty ? "(No subject)" : outgoingSubject,
                unread: false,
                starred: false,
                messages: [localMessage]
            )
            threads.append(thread)
            analysisCache[id] = Analyzer.analyzeThread(thread, me: me)
            save()

        case .reply:
            guard let threadID else { return nil }
            updateThread(threadID) { thread in
                let fallback = thread.replyRecipient(me: self.me)
                var message = localMessage
                if message.to.isEmpty { message.to = [fallback] }
                thread.messages.append(message)
                thread.unread = false
            }

        case .draft:
            guard let threadID else { return nil }
            var newMessage = localMessage
            newMessage.id = "sent-\(UUID().uuidString)"
            updateThread(threadID) { thread in
                thread.folder = .sent
                thread.subject = outgoingSubject.isEmpty ? "(No subject)" : outgoingSubject
                thread.unread = false
                if thread.messages.isEmpty {
                    thread.messages = [newMessage]
                } else {
                    thread.messages[thread.messages.count - 1] = newMessage
                }
            }
            if let account = activeAccount {
                let filtered = pendingOps(for: account.id).filter { op in
                    guard op.threadID == threadID else { return true }
                    if case .append(.drafts, _, _, _) = op.kind { return false }
                    return true
                }
                setPendingOps(filtered, for: account.id)
            }
            if let oldDraftMailbox, !oldDraftUIDs.isEmpty {
                enqueueOp(PendingRemoteOp(kind: .delete(uids: oldDraftUIDs, mailbox: oldDraftMailbox), threadID: threadID))
            } else if let oldDraftMessageID {
                enqueueOp(PendingRemoteOp(kind: .deleteDraftMessageID(oldDraftMessageID), threadID: threadID))
            }
        }
        return nil
    }

    private static func makeMessageID(email: String) -> String {
        let domain = email.split(separator: "@").last.map(String.init) ?? "lumenmail.local"
        return "<\(UUID().uuidString.lowercased())@\(domain)>"
    }

    private static func replySubject(_ subject: String) -> String {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("re:") { return trimmed }
        return "Re: \(trimmed)"
    }

    func resetDemoMailbox() {
        for thread in threads where activeAccountID == MailAccount.demoID {
            ReminderCenter.cancelAll(for: thread.id)
        }
        let demoThreads = SeedData.threads()
        writeThreads(demoThreads, to: fileURL)
        if activeAccountID == MailAccount.demoID {
            threads = demoThreads
            remoteAnalyses = [:]
            enrichingThreadIDs = []
            selectedFolder = .inbox
            rebuildCache()
            save()
        }
    }

    func clearRemoteAnalyses() {
        guard !remoteAnalyses.isEmpty else { return }
        remoteAnalyses = [:]
    }

    // MARK: - AI

    private func setEnriching(_ id: String, _ value: Bool) {
        var next = enrichingThreadIDs
        if value {
            next.insert(id)
        } else {
            next.remove(id)
        }
        enrichingThreadIDs = next
    }

    @MainActor
    func enrichThreadIfNeeded(_ threadID: String) async {
        guard let thread = thread(by: threadID) else { return }
        guard thread.folder == .inbox || thread.folder == .archive else { return }
        guard thread.latestMessage.from.id != me.id else { return }
        guard remoteAnalyses[threadID] == nil, !enrichingThreadIDs.contains(threadID) else { return }

        let settings = AIEngine.currentSettings()
        guard settings.isConfigured || AIEngine.isOnDeviceModelAvailable else { return }

        setEnriching(threadID, true)
        defer { setEnriching(threadID, false) }

        let result = await AIEngine.enrichThread(thread, me: me, settings: settings)
        guard let current = self.thread(by: threadID),
              current.messages.count == thread.messages.count,
              current.latestMessage.id == thread.latestMessage.id else { return }
        var next = remoteAnalyses
        next[threadID] = result
        remoteAnalyses = next
    }

    @MainActor
    func askAssistant(_ question: String, history: [ConversationTurn] = []) async -> AssistantReply {
        await AIEngine.askInbox(
            question: question,
            threads: threads,
            me: me,
            settings: AIEngine.currentSettings(),
            history: history
        )
    }
}
