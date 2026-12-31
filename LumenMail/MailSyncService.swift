//
//  MailSyncService.swift
//  LumenMail
//
//  Quiet mailbox sync: pulls recent mail from the mapped folders, turns it
//  into tidy threads, and replays any changes made while offline.
//

import Foundation

struct PendingRemoteOp: Codable, Identifiable, Equatable, Sendable {
    enum Kind: Codable, Equatable, Sendable {
        case setSeen(uids: [UInt32], mailbox: String, seen: Bool)
        case setFlagged(uids: [UInt32], mailbox: String, flagged: Bool)
        case move(uids: [UInt32], from: String, toFolder: MailFolder)
        case delete(uids: [UInt32], mailbox: String)
        case deleteDraftMessageID(String)
        case append(folder: MailFolder, raw: Data, flags: [String], date: Date)
    }

    var id: String = UUID().uuidString
    var kind: Kind
    var threadID: String? = nil
}

struct SyncOutcome: Sendable {
    var threads: [EmailThread]
    var folderMailboxes: [String: String]
    var syncedAt: Date
}

struct SendOutcome: Sendable {
    var appendedToSent: Bool
    var appendNote: String?
}

enum MailSyncService {
    // MARK: - Account verification

    static func verify(account: MailAccount, password: String, accessToken: String? = nil) throws {
        let imap = IMAPClient(settings: account.incoming, username: account.username, password: password, accessToken: accessToken)
        try imap.verify()

        let smtp = SMTPClient(settings: account.outgoing, username: account.username, password: password, oauthAccessToken: accessToken)
        try smtp.verify()
    }

    // MARK: - Sync

    static func sync(account: MailAccount, password: String, pendingOps: [PendingRemoteOp], accessToken: String? = nil) throws -> SyncOutcome {
        let client = IMAPClient(settings: account.incoming, username: account.username, password: password, accessToken: accessToken)
        try client.open()
        try client.login()
        var map = try client.folderMap()
        if map.mailbox(for: .archive) == nil {
            do {
                try client.createMailbox("Archive")
                var updated = map
                updated.mailboxes[.archive] = "Archive"
                map = updated
            } catch {
                // Keep going; archive stays local if the server will not create it.
            }
        }

        for op in pendingOps {
            do {
                try apply(op, client: client, map: map)
            } catch let error as MailServiceError {
                switch error {
                case .server:
                    // Stale change (for example a message already moved elsewhere).
                    continue
                default:
                    throw error
                }
            }
        }

        let plan: [(MailFolder, Int)] = [
            (.inbox, 30),
            (.sent, 15),
            (.drafts, 15),
            (.archive, 40),
            (.trash, 10)
        ]

        var serverThreads: [EmailThread] = []
        let accountPerson = Person(name: account.displayName, email: account.email)

        for (folder, limit) in plan {
            guard let mailbox = map.mailbox(for: folder) else { continue }
            do {
                try client.select(mailbox: mailbox, readonly: true)
                let uids = try client.searchAllUIDs(limit: limit)
                let fetched = try client.fetchMessages(uids: uids)
                let entries = fetched.compactMap { item -> ParsedEntry? in
                    if folder == .archive && map.archiveIsAllMail, !item.gmailLabels.isEmpty {
                        let excluded: Set<String> = ["\\inbox", "\\sent", "\\drafts", "\\trash", "\\spam"]
                        if item.gmailLabels.contains(where: { excluded.contains($0) }) {
                            return nil
                        }
                    }
                    let parsed = MIMEParser.parse(
                        item.raw,
                        fallbackDate: item.internalDate,
                        fallbackFrom: folder == .drafts || folder == .sent ? accountPerson : nil
                    )
                    return ParsedEntry(folder: folder, mailbox: mailbox, fetched: item, parsed: parsed)
                }
                serverThreads.append(contentsOf: buildThreads(entries, account: account))
            } catch let error as MailServiceError {
                switch error {
                case .offline, .timeout, .auth, .message:
                    throw error
                case .server:
                    continue
                }
            }
        }

        client.closeSession()

        var folderMap: [String: String] = [:]
        for (folder, mailbox) in map.mailboxes {
            folderMap[folder.rawValue] = mailbox
        }
        return SyncOutcome(threads: serverThreads, folderMailboxes: folderMap, syncedAt: Date())
    }

    static func pushPendingOps(account: MailAccount, password: String, ops: [PendingRemoteOp], accessToken: String? = nil) throws {
        guard !ops.isEmpty else { return }
        let client = IMAPClient(settings: account.incoming, username: account.username, password: password, accessToken: accessToken)
        try client.open()
        try client.login()
        var map = try client.folderMap()
        if map.mailbox(for: .archive) == nil,
           ops.contains(where: { op in
               if case .move(_, _, let folder) = op.kind { return folder == .archive }
               return false
           }) {
            do {
                try client.createMailbox("Archive")
                var updated = map
                updated.mailboxes[.archive] = "Archive"
                map = updated
            } catch {
                // Leave archive local if the server will not create it.
            }
        }
        for op in ops {
            do {
                try apply(op, client: client, map: map)
            } catch let error as MailServiceError {
                switch error {
                case .server:
                    continue
                default:
                    throw error
                }
            }
        }
        client.closeSession()
    }

    private static func apply(_ op: PendingRemoteOp, client: IMAPClient, map: IMAPFolderMap) throws {
        switch op.kind {
        case .setSeen(let uids, let mailbox, let seen):
            try client.setFlag(uids: uids, flag: "\\Seen", enabled: seen, mailbox: mailbox)

        case .setFlagged(let uids, let mailbox, let flagged):
            try client.setFlag(uids: uids, flag: "\\Flagged", enabled: flagged, mailbox: mailbox)

        case .move(let uids, let source, let toFolder):
            if toFolder == .archive {
                if map.gmailExtensions && map.archiveIsAllMail {
                    try client.setGmailInboxLabel(uids: uids, enabled: false, mailbox: source)
                } else if let target = map.mailbox(for: .archive) {
                    try client.copyMove(uids: uids, from: source, to: target)
                } else {
                    throw MailServiceError.server("No Archive folder on this mail server.")
                }
            } else if toFolder == .inbox {
                if map.gmailExtensions && map.archiveIsAllMail && source == map.mailbox(for: .archive) {
                    try client.setGmailInboxLabel(uids: uids, enabled: true, mailbox: source)
                } else {
                    try client.copyMove(uids: uids, from: source, to: "INBOX")
                }
            } else if let target = map.mailbox(for: toFolder) {
                try client.copyMove(uids: uids, from: source, to: target)
            } else {
                throw MailServiceError.server("That folder is not on the server.")
            }

        case .delete(let uids, let mailbox):
            try client.deleteMessages(uids: uids, mailbox: mailbox)

        case .deleteDraftMessageID(let messageID):
            guard let mailbox = map.mailbox(for: .drafts) else {
                throw MailServiceError.server("No Drafts folder on this mail server.")
            }
            let uids = try client.searchMessageID(messageID, mailbox: mailbox)
            if !uids.isEmpty {
                try client.deleteMessages(uids: uids, mailbox: mailbox)
            }

        case .append(let folder, let raw, let flags, let date):
            guard let mailbox = map.mailbox(for: folder) else {
                throw MailServiceError.server("That folder is not on the server.")
            }
            try client.append(mailbox: mailbox, raw: raw, flags: flags, date: date)
        }
    }

    // MARK: - Sending

    static func send(account: MailAccount, password: String, mail: OutgoingMail, accessToken: String? = nil) throws -> SendOutcome {
        let raw = SMTPMessageBuilder.build(mail)
        let recipients = (mail.recipients + mail.cc)
            .map { $0.email.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let smtp = SMTPClient(settings: account.outgoing, username: account.username, password: password, oauthAccessToken: accessToken)
        try smtp.send(raw: raw, from: account.email, recipients: recipients)

        var appended = false
        var note: String?
        do {
            let imap = IMAPClient(settings: account.incoming, username: account.username, password: password, accessToken: accessToken)
            try imap.open()
            try imap.login()
            let map = try imap.folderMap()
            if let sent = map.mailbox(for: .sent) {
                try imap.append(mailbox: sent, raw: raw, flags: ["\\Seen"], date: mail.date)
                appended = true
            }
            imap.closeSession()
        } catch {
            note = error.localizedDescription
        }
        return SendOutcome(appendedToSent: appended, appendNote: note)
    }

    // MARK: - Thread building

    private struct ParsedEntry {
        var folder: MailFolder
        var mailbox: String
        var fetched: IMAPFetchedMessage
        var parsed: ParsedEmail
    }

    private static func buildThreads(_ entries: [ParsedEntry], account: MailAccount) -> [EmailThread] {
        guard !entries.isEmpty else { return [] }
        var groups: [String: [ParsedEntry]] = [:]
        for entry in entries {
            let key = groupKey(for: entry)
            groups[key, default: []].append(entry)
        }

        var threads: [EmailThread] = []
        for (key, group) in groups {
            let sorted = group.sorted { left, right in
                if left.parsed.date != right.parsed.date { return left.parsed.date < right.parsed.date }
                return left.fetched.uid < right.fetched.uid
            }
            let folder = sorted[0].folder
            let mailbox = sorted[0].mailbox
            let messages = sorted.map { entry -> MailMessage in
                MailMessage(
                    id: "imap-\(entry.fetched.uid)",
                    from: entry.parsed.from,
                    to: entry.parsed.to,
                    cc: entry.parsed.cc,
                    date: entry.parsed.date,
                    body: entry.parsed.body,
                    attachments: entry.parsed.attachments,
                    rfcMessageID: entry.parsed.messageID,
                    rfcInReplyTo: entry.parsed.inReplyTo,
                    rfcReferences: entry.parsed.references
                )
            }
            let subject = sorted.reversed().compactMap { entry -> String? in
                let trimmed = entry.parsed.subject.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }.first ?? "(No subject)"

            let unread: Bool
            switch folder {
            case .inbox, .archive:
                unread = sorted.contains { !$0.fetched.flags.contains("\\seen") }
            case .sent, .drafts, .trash, .starred, .snoozed:
                unread = false
            }
            let starred = sorted.contains { $0.fetched.flags.contains("\\flagged") }
            let threadID = "\(account.id)-\(folder.rawValue)-\(stableKey(key))"

            threads.append(
                EmailThread(
                    id: threadID,
                    folder: folder,
                    subject: subject,
                    unread: unread,
                    starred: starred,
                    messages: messages,
                    remoteMailbox: mailbox,
                    accountID: account.id
                )
            )
        }
        return threads
    }

    private static func groupKey(for entry: ParsedEntry) -> String {
        if entry.folder == .drafts {
            if let id = entry.parsed.messageID { return "draft:" + id.lowercased() }
            return "draft:uid-\(entry.fetched.uid)"
        }
        let subject = normalizedSubject(entry.parsed.subject)
        if !subject.isEmpty {
            return "subj:" + subject
        }
        if let id = entry.parsed.messageID { return "id:" + id.lowercased() }
        return "uid:\(entry.fetched.uid)"
    }

    static func normalizedSubject(_ subject: String) -> String {
        var text = subject.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let prefixes = ["re:", "fwd:", "fw:", "aw:", "wg:", "sv:"]
        var changed = true
        while changed {
            changed = false
            for prefix in prefixes where text.hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
            }
        }
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return text
    }

    static func stableKey(_ text: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    // MARK: - Helpers for local threading

    static func threadKeyForLocal(subject: String) -> String {
        let key = normalizedSubject(subject)
        return key.isEmpty ? "no-subject" : key
    }
}
