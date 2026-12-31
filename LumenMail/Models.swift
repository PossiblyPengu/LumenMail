//
//  Models.swift
//  LumenMail
//

import Foundation

struct Person: Codable, Hashable, Identifiable, Sendable {
    var name: String
    var email: String

    var id: String { email.lowercased() }

    var firstName: String {
        if let first = name.split(separator: " ").first, !first.isEmpty {
            return String(first)
        }
        return email.split(separator: "@").first.map(String.init) ?? name
    }

    var initials: String {
        let letters = name
            .split(whereSeparator: { $0 == " " || $0 == "." || $0 == "-" })
            .prefix(2)
            .compactMap { $0.first }
            .map(String.init)
            .joined()
        if !letters.isEmpty { return letters.uppercased() }
        return String(email.prefix(1)).uppercased()
    }

    static func from(email: String) -> Person {
        let local = email.split(separator: "@").first.map(String.init) ?? email
        let words = local
            .replacingOccurrences(of: #"[._\-+]+"#, with: " ", options: .regularExpression)
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return Person(name: words.joined(separator: " "), email: email)
    }
}

struct MailAttachment: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var size: String

    init(id: String = UUID().uuidString, name: String, size: String) {
        self.id = id
        self.name = name
        self.size = size
    }
}

struct MailMessage: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var from: Person
    var to: [Person]
    var cc: [Person]
    var date: Date
    var body: String
    var attachments: [MailAttachment]
    var rfcMessageID: String? = nil
    var rfcInReplyTo: String? = nil
    var rfcReferences: [String]? = nil

    init(
        id: String = UUID().uuidString,
        from: Person,
        to: [Person],
        cc: [Person] = [],
        date: Date = Date(),
        body: String,
        attachments: [MailAttachment] = [],
        rfcMessageID: String? = nil,
        rfcInReplyTo: String? = nil,
        rfcReferences: [String]? = nil
    ) {
        self.id = id
        self.from = from
        self.to = to
        self.cc = cc
        self.date = date
        self.body = body
        self.attachments = attachments
        self.rfcMessageID = rfcMessageID
        self.rfcInReplyTo = rfcInReplyTo
        self.rfcReferences = rfcReferences
    }
}

enum MailFolder: String, Codable, CaseIterable, Identifiable, Sendable {
    case inbox
    case starred
    case snoozed
    case sent
    case drafts
    case archive
    case trash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inbox: return "Inbox"
        case .starred: return "Starred"
        case .snoozed: return "Snoozed"
        case .sent: return "Sent"
        case .drafts: return "Drafts"
        case .archive: return "Archive"
        case .trash: return "Trash"
        }
    }

    var icon: String {
        switch self {
        case .inbox: return "tray"
        case .starred: return "star"
        case .snoozed: return "clock"
        case .sent: return "paperplane"
        case .drafts: return "doc.text"
        case .archive: return "archivebox"
        case .trash: return "trash"
        }
    }

    var emptyIcon: String {
        switch self {
        case .inbox: return "envelope.open"
        case .starred: return "star"
        case .snoozed: return "moon.zzz"
        case .sent: return "paperplane"
        case .drafts: return "square.and.pencil"
        case .archive: return "archivebox"
        case .trash: return "trash"
        }
    }

    var emptyTitle: String {
        switch self {
        case .inbox: return "No mail"
        case .starred: return "No starred mail"
        case .snoozed: return "Nothing snoozed"
        case .sent: return "Nothing sent yet"
        case .drafts: return "No drafts"
        case .archive: return "Nothing archived"
        case .trash: return "Trash is empty"
        }
    }

    var emptyMessage: String {
        switch self {
        case .inbox: return "New mail will show up here."
        case .starred: return "Star messages you want to find later."
        case .snoozed: return "Emails you snooze wait here."
        case .sent: return "Messages you send show up here."
        case .drafts: return "Drafts you save show up here."
        case .archive: return "Archived mail shows up here."
        case .trash: return "Deleted mail shows up here."
        }
    }
}

struct EmailThread: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var folder: MailFolder
    var subject: String
    var unread: Bool
    var starred: Bool
    var messages: [MailMessage]
    var remoteMailbox: String? = nil
    var accountID: String? = nil
    var snoozedUntil: Date? = nil
    var followUpReminderAt: Date? = nil
    var followUpSentAt: Date? = nil

    var latestMessage: MailMessage {
        if let message = messages.last { return message }
        return MailMessage(
            id: "empty-\(id)",
            from: Person(name: "Unknown", email: ""),
            to: [],
            date: .distantPast,
            body: ""
        )
    }

    var firstMessage: MailMessage {
        messages.first ?? latestMessage
    }

    var lastActivity: Date { latestMessage.date }

    func counterpart(me: Person) -> Person {
        if let incoming = messages.last(where: { $0.from.id != me.id }) {
            return incoming.from
        }
        if let outgoing = messages.last(where: { !$0.to.isEmpty }) {
            return outgoing.to.first { $0.id != me.id } ?? outgoing.to[0]
        }
        return latestMessage.from
    }

    func listTitle(me: Person) -> String {
        if folder == .drafts {
            let names = latestMessage.to.filter { $0.id != me.id }.map(\.name).filter { !$0.isEmpty }
            return names.isEmpty ? "New draft" : "Draft to \(names.joined(separator: ", "))"
        }
        let hasIncoming = messages.contains { $0.from.id != me.id }
        if !hasIncoming {
            let names = latestMessage.to.filter { $0.id != me.id }.map(\.name).filter { !$0.isEmpty }
            return names.isEmpty ? "No recipient" : "To: \(names.joined(separator: ", "))"
        }
        return counterpart(me: me).name
    }

    func replyRecipient(me: Person) -> Person {
        if latestMessage.from.id != me.id {
            return latestMessage.from
        }
        if let incoming = messages.last(where: { $0.from.id != me.id }) {
            return incoming.from
        }
        return counterpart(me: me)
    }
}

enum MailPriority: String, Codable, CaseIterable, Sendable {
    case high
    case medium
    case low

    var label: String {
        switch self {
        case .high: return "High"
        case .medium: return "Medium"
        case .low: return "Low"
        }
    }

    var rank: Int {
        switch self {
        case .high: return 0
        case .medium: return 1
        case .low: return 2
        }
    }
}

enum MailCategory: String, Codable, Sendable {
    case action
    case meeting
    case fyi
    case newsletter

    var label: String {
        switch self {
        case .action: return "Action"
        case .meeting: return "Meeting"
        case .fyi: return "FYI"
        case .newsletter: return "Newsletter"
        }
    }
}

enum AnalysisSource: String, Codable, Sendable {
    case local
    case deviceModel
    case model

    var label: String {
        switch self {
        case .local: return "Basic on-device"
        case .deviceModel: return "Apple Intelligence"
        case .model: return "Lumen Cloud"
        }
    }
}

struct SmartReply: Codable, Hashable, Identifiable, Sendable {
    var label: String
    var text: String

    var id: String { label + "|" + text }
}

struct ThreadAnalysis: Codable, Hashable, Sendable {
    var priority: MailPriority
    var score: Int
    var category: MailCategory
    var needsReply: Bool
    var needsYou: Bool
    var summary: String
    var actionItems: [String]
    var deadline: String?
    var smartReplies: [SmartReply]
    var source: AnalysisSource
    var model: String?
    var warning: String?
}

enum RewriteTone: String, CaseIterable, Identifiable, Sendable {
    case shorter
    case friendlier
    case formal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shorter: return "Shorter"
        case .friendlier: return "Friendlier"
        case .formal: return "Formal"
        }
    }

    var icon: String {
        switch self {
        case .shorter: return "arrow.down.right.and.arrow.up.left"
        case .friendlier: return "face.smiling"
        case .formal: return "building.columns"
        }
    }
}

struct SenderCleanupItem: Identifiable, Hashable, Sendable {
    let name: String
    let email: String
    let unreadCount: Int
    let canWaitCount: Int

    var id: String { email }

    var detail: String {
        var parts: [String] = []
        if unreadCount > 0 {
            parts.append("\(unreadCount) unread")
        }
        if canWaitCount > 0 {
            parts.append("\(canWaitCount) can wait")
        }
        return parts.joined(separator: " · ")
    }
}
