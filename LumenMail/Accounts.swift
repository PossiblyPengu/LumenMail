//
//  Accounts.swift
//  LumenMail
//
//  Mailbox accounts: provider presets, server settings, and the built-in demo
//  account. Passwords are kept in the keychain, never in these structs.
//

import Foundation

enum MailSecurity: String, Codable, CaseIterable, Identifiable, Sendable {
    case tls
    case startTLS
    case none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tls: return "SSL/TLS"
        case .startTLS: return "STARTTLS"
        case .none: return "None"
        }
    }
}

struct MailServerSettings: Codable, Hashable, Sendable {
    var host: String
    var port: Int
    var security: MailSecurity
}

enum MailProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case demo
    case gmail
    case icloud
    case outlook
    case custom

    var id: String { rawValue }

    static let connectable: [MailProvider] = [.gmail, .icloud, .outlook, .custom]

    var title: String {
        switch self {
        case .demo: return "Sample mailbox"
        case .gmail: return "Gmail"
        case .icloud: return "iCloud"
        case .outlook: return "Outlook"
        case .custom: return "Custom IMAP"
        }
    }

    var icon: String {
        switch self {
        case .demo: return "tray"
        case .gmail: return "envelope"
        case .icloud: return "icloud"
        case .outlook: return "envelope.open"
        case .custom: return "server.rack"
        }
    }

    var incomingPreset: MailServerSettings? {
        switch self {
        case .gmail:
            return MailServerSettings(host: "imap.gmail.com", port: 993, security: .tls)
        case .icloud:
            return MailServerSettings(host: "imap.mail.me.com", port: 993, security: .tls)
        case .outlook:
            return MailServerSettings(host: "outlook.office365.com", port: 993, security: .tls)
        case .demo, .custom:
            return nil
        }
    }

    var outgoingPreset: MailServerSettings? {
        switch self {
        case .gmail:
            return MailServerSettings(host: "smtp.gmail.com", port: 465, security: .tls)
        case .icloud:
            return MailServerSettings(host: "smtp.mail.me.com", port: 587, security: .startTLS)
        case .outlook:
            return MailServerSettings(host: "smtp-mail.outlook.com", port: 587, security: .startTLS)
        case .demo, .custom:
            return nil
        }
    }

    var passwordHint: String {
        switch self {
        case .gmail:
            return "Use an app password from your Google Account. Turn on 2-Step Verification and IMAP first."
        case .icloud:
            return "Use an app-specific password from your Apple Account."
        case .outlook:
            return "Use an app password if two-step verification is on."
        case .custom:
            return "Use the password for this mail server."
        case .demo:
            return ""
        }
    }

    var passwordLinkTitle: String? {
        switch self {
        case .gmail: return "Open Google app passwords"
        case .icloud: return "Open Apple Account"
        case .outlook: return "Open Microsoft security"
        case .custom, .demo: return nil
        }
    }

    var passwordURL: URL? {
        switch self {
        case .gmail: return URL(string: "https://myaccount.google.com/apppasswords")
        case .icloud: return URL(string: "https://account.apple.com/account/manage")
        case .outlook: return URL(string: "https://account.microsoft.com/security")
        case .custom, .demo: return nil
        }
    }
}

enum MailAuthMethod: String, Codable, Sendable {
    case password
    case oauth
}

struct MailAccount: Codable, Hashable, Identifiable, Sendable {
    static let demoID = "demo"
    /// Marks an app with no connected accounts yet; the inbox is empty.
    static let noAccountID = "none"

    var id: String
    var provider: MailProvider
    var name: String
    var email: String
    var username: String
    var incoming: MailServerSettings
    var outgoing: MailServerSettings
    var createdAt: Date
    var lastSyncedAt: Date?
    var folderMailboxes: [String: String]?
    var authMethod: MailAuthMethod? = nil

    var isDemo: Bool { id == Self.demoID }
    var usesOAuth: Bool { authMethod == .oauth }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return Person.from(email: email).name
    }

    func mailbox(for folder: MailFolder) -> String? {
        if let mapped = folderMailboxes?[folder.rawValue] {
            return mapped
        }
        if folder == .inbox { return "INBOX" }
        return nil
    }

    static let demo = MailAccount(
        id: demoID,
        provider: .demo,
        name: SeedData.me.name,
        email: SeedData.me.email,
        username: SeedData.me.email,
        incoming: MailServerSettings(host: "", port: 0, security: .none),
        outgoing: MailServerSettings(host: "", port: 0, security: .none),
        createdAt: .distantPast,
        lastSyncedAt: nil,
        folderMailboxes: nil
    )
}

struct AccountSyncStatus: Equatable {
    var isSyncing: Bool = false
    var lastSyncedAt: Date?
    var note: String?

    var isOffline: Bool {
        guard let note else { return false }
        return note.localizedCaseInsensitiveContains("offline") || note.localizedCaseInsensitiveContains("reach")
    }
}
