//
//  MailStore.swift
//  LumenMail
//
//  The single source of truth for the mailbox: local persistence, folder
//  queries, mail actions, and AI enrichment state.
//

import Foundation
import SwiftUI

final class MailStore: ObservableObject {
    @Published private(set) var threads: [EmailThread] = []
    @Published var selectedFolder: MailFolder = .inbox
    @Published private(set) var remoteAnalyses: [String: ThreadAnalysis] = [:]
    @Published private(set) var enrichingThreadIDs: Set<String> = []

    let me = SeedData.me

    private var analysisCache: [String: ThreadAnalysis] = [:]
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? MailStore.defaultFileURL()
        load()
    }

    // MARK: - Persistence

    private static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("LumenMail", isDirectory: true)
            .appendingPathComponent("mailbox.json")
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

    private func load() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? Self.decoder.decode([EmailThread].self, from: data) {
            threads = decoded
            rebuildCache()
            return
        }
        threads = SeedData.threads()
        rebuildCache()
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try Self.encoder.encode(threads)
            try data.write(to: fileURL, options: .atomic)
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
        threads.filter { $0.folder == .inbox && $0.unread }.count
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

    func toggleStar(_ id: String) {
        updateThread(id, invalidateRemote: false) { $0.starred.toggle() }
    }

    func toggleRead(_ id: String) {
        updateThread(id, invalidateRemote: false) { $0.unread.toggle() }
    }

    func markRead(_ id: String) {
        guard let thread = thread(by: id), thread.unread else { return }
        updateThread(id, invalidateRemote: false) { $0.unread = false }
    }

    func archive(_ id: String) {
        updateThread(id) {
            $0.folder = .archive
            $0.unread = false
        }
    }

    func moveToTrash(_ id: String) {
        updateThread(id) {
            $0.folder = .trash
            $0.unread = false
        }
    }

    func restoreToInbox(_ id: String) {
        updateThread(id) {
            $0.folder = .inbox
            $0.unread = false
        }
    }

    func deleteForever(_ id: String) {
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

        if let threadID, let existing = thread(by: threadID), existing.folder == .drafts {
            updateThread(threadID) { thread in
                thread.subject = finalSubject
                thread.unread = false
                if thread.messages.isEmpty {
                    thread.messages = [MailMessage(from: self.me, to: recipients, date: Date(), body: cleanBody)]
                } else {
                    let last = thread.messages.count - 1
                    thread.messages[last].from = self.me
                    thread.messages[last].to = recipients
                    thread.messages[last].date = Date()
                    thread.messages[last].body = cleanBody
                }
            }
            return threadID
        }

        let id = "draft-\(UUID().uuidString)"
        let thread = EmailThread(
            id: id,
            folder: .drafts,
            subject: finalSubject,
            unread: false,
            starred: false,
            messages: [MailMessage(from: me, to: recipients, date: Date(), body: cleanBody)]
        )
        threads.append(thread)
        analysisCache[id] = Analyzer.analyzeThread(thread, me: me)
        save()
        return id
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
                thread.messages[last].from = self.me
                thread.messages[last].to = recipients
                thread.messages[last].date = Date()
                thread.messages[last].body = cleanBody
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

    func resetDemoMailbox() {
        threads = SeedData.threads()
        remoteAnalyses = [:]
        enrichingThreadIDs = []
        selectedFolder = .inbox
        rebuildCache()
        save()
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
