//
//  IMAPClient.swift
//  LumenMail
//
//  A small IMAP client for reading recent mail, flags, folders, and moving
//  messages. It uses the app's plain username and password (app passwords
//  for Gmail, iCloud, and Outlook).
//

import Foundation

struct IMAPMailbox: Hashable, Sendable {
    var rawName: String
    var displayName: String
    var flags: Set<String>
}

struct IMAPFetchedMessage: Sendable {
    var uid: UInt32
    var flags: Set<String>
    var internalDate: Date?
    var raw: Data
    var gmailLabels: [String] = []
}

struct IMAPFolderMap: Sendable {
    var mailboxes: [MailFolder: String]
    var gmailExtensions: Bool
    var archiveIsAllMail: Bool

    func mailbox(for folder: MailFolder) -> String? {
        if let direct = mailboxes[folder] { return direct }
        if folder == .inbox { return "INBOX" }
        return nil
    }
}

final class IMAPClient {
    private let settings: MailServerSettings
    private let username: String
    private let password: String
    private let accessToken: String?
    private let connection = MailConnection()
    private var tagNumber = 0
    private var selectedMailbox: String?
    private var selectedReadOnly = false
    private var capabilities: Set<String> = []
    private var isOpen = false
    private var isPreauthenticated = false

    private struct Record {
        var text: String
        var literal: Data?
    }

    init(settings: MailServerSettings, username: String, password: String, accessToken: String? = nil) {
        self.settings = settings
        self.username = username
        self.password = password
        self.accessToken = accessToken
    }

    deinit {
        connection.close()
    }

    var gmailExtensions: Bool {
        capabilities.contains("X-GM-EXT-1")
    }

    // MARK: - Session

    func verify() throws {
        try open()
        try login()
        _ = try listMailboxes()
        closeSession()
    }

    func open() throws {
        try connection.open(host: settings.host, port: settings.port, security: settings.security)
        isOpen = true
        let greeting = try connection.readLine()
        let upper = greeting.uppercased()
        if upper.hasPrefix("* BYE") {
            throw MailServiceError.offline("The mail server closed the connection.")
        }
        guard upper.hasPrefix("* OK") || upper.hasPrefix("* PREAUTH") else {
            throw MailServiceError.server(cleanIMAPText(greeting))
        }
        isPreauthenticated = upper.hasPrefix("* PREAUTH")
        if let range = greeting.range(of: "[CAPABILITY ", options: .caseInsensitive),
           let end = greeting[range.upperBound...].firstIndex(of: "]") {
            let list = greeting[range.upperBound..<end]
            capabilities = Set(list.uppercased().split(separator: " ").map(String.init))
        }
        if settings.security == .startTLS {
            if !capabilities.contains("STARTTLS") {
                try refreshCapabilities()
            }
            guard capabilities.contains("STARTTLS") else {
                throw MailServiceError.message("This IMAP server does not offer STARTTLS. Try SSL/TLS on port 993.")
            }
            let records = try command("STARTTLS")
            try checkOK(records, tag: lastTag, context: .general)
            try connection.startTLS(host: settings.host)
            capabilities = []
            try refreshCapabilities()
        }
    }

    func login() throws {
        if !isPreauthenticated {
            if let accessToken, !accessToken.isEmpty {
                try authenticateXOAUTH2(accessToken)
            } else {
                let records = try command("LOGIN \(quoted(username)) \(quoted(password))")
                try checkOK(records, tag: lastTag, context: .login)
            }
        }
        try refreshCapabilities()
    }

    private func authenticateXOAUTH2(_ token: String) throws {
        let payload = "user=\(username)\u{01}auth=Bearer \(token)\u{01}\u{01}"
        let encoded = Data(payload.utf8).base64EncodedString()
        let tag = nextTag()
        try connection.write("\(tag) AUTHENTICATE XOAUTH2 \(encoded)\r\n")
        var records: [Record] = []
        while true {
            let line = try connection.readLine()
            if line.hasPrefix("+") {
                try connection.write("\r\n")
                continue
            }
            if line.hasPrefix(tag + " ") {
                records.append(Record(text: line, literal: nil))
                break
            }
            records.append(Record(text: line, literal: nil))
            if records.count > 200 {
                throw MailServiceError.server("The mail server took too long to answer.")
            }
        }
        try checkOK(records, tag: tag, context: .login)
    }

    func refreshCapabilities() throws {
        let records = try command("CAPABILITY")
        if let line = records.first(where: { $0.text.uppercased().hasPrefix("* CAPABILITY") }) {
            let list = line.text.dropFirst("* CAPABILITY".count)
            capabilities = Set(list.uppercased().split(separator: " ").map(String.init))
        }
    }

    func closeSession() {
        if isOpen {
            _ = try? command("LOGOUT")
            connection.close()
            isOpen = false
            selectedMailbox = nil
        }
    }

    // MARK: - Folders

    func listMailboxes() throws -> [IMAPMailbox] {
        let records = try command("LIST \"\" \"*\"")
        try checkOK(records, tag: lastTag, context: .general)

        var mailboxes: [IMAPMailbox] = []
        for record in records {
            guard record.text.uppercased().hasPrefix("* LIST ") else { continue }
            guard let open = record.text.firstIndex(of: "(") else { continue }
            guard let close = record.text[open...].firstIndex(of: ")") else { continue }
            let flagText = record.text[record.text.index(after: open)..<close]
            let flags = Set(flagText.lowercased().split(separator: " ").map(String.init))
            var remainder = record.text[record.text.index(after: close)...].trimmingCharacters(in: .whitespaces)
            // Skip the hierarchy delimiter ("." or "/" or NIL).
            if remainder.hasPrefix("\"") {
                if let delimiterEnd = closingQuote(in: remainder, startingAt: remainder.startIndex) {
                    remainder = String(remainder[remainder.index(after: delimiterEnd)...]).trimmingCharacters(in: .whitespaces)
                }
            } else if remainder.uppercased().hasPrefix("NIL") {
                remainder = String(remainder.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            } else if let space = remainder.firstIndex(of: " ") {
                remainder = String(remainder[remainder.index(after: space)...]).trimmingCharacters(in: .whitespaces)
            }

            let rawName: String
            if remainder.hasPrefix("\"") {
                rawName = unquote(remainder)
            } else if let literal = record.literal {
                rawName = String(data: literal, encoding: .utf8) ?? String(data: literal, encoding: .isoLatin1) ?? ""
            } else {
                rawName = remainder
            }
            guard !rawName.isEmpty else { continue }
            let display = Self.decodeModifiedUTF7(rawName)
            mailboxes.append(IMAPMailbox(rawName: rawName, displayName: display, flags: flags))
        }
        return mailboxes
    }

    func folderMap() throws -> IMAPFolderMap {
        let boxes = try listMailboxes()
        let map = Self.mapFolders(boxes)
        return IMAPFolderMap(
            mailboxes: map.mailboxes,
            gmailExtensions: gmailExtensions,
            archiveIsAllMail: map.archiveIsAllMail
        )
    }

    static func mapFolders(_ mailboxes: [IMAPMailbox]) -> (mailboxes: [MailFolder: String], archiveIsAllMail: Bool) {
        var result: [MailFolder: String] = [:]
        let usable = mailboxes.filter { !$0.flags.contains("\\noselect") && !$0.flags.contains("\\nonexistent") }

        func pick(_ category: MailFolder, special: String, names: [String], exclude: Set<String> = []) -> IMAPMailbox? {
            if let flagged = usable.first(where: { $0.flags.contains(special) }) {
                return flagged
            }
            return usable.first { box in
                let lower = box.displayName.lowercased()
                let last = lower.split(separator: "/").last.map(String.init) ?? lower
                return names.contains(where: { last == $0 || lower == $0 }) && !exclude.contains(lower)
            }
        }

        if let inbox = usable.first(where: { $0.displayName.lowercased() == "inbox" || $0.rawName.uppercased() == "INBOX" }) {
            result[.inbox] = inbox.rawName
        } else {
            result[.inbox] = "INBOX"
        }
        if let sent = pick(.sent, special: "\\sent", names: ["sent", "sent mail", "sent messages", "sent items"]) {
            result[.sent] = sent.rawName
        }
        if let drafts = pick(.drafts, special: "\\drafts", names: ["drafts", "draft"]) {
            result[.drafts] = drafts.rawName
        }
        if let trash = pick(.trash, special: "\\trash", names: ["trash", "deleted messages", "deleted items", "bin"]) {
            result[.trash] = trash.rawName
        }
        var archiveIsAllMail = false
        if let archive = pick(.archive, special: "\\archive", names: ["archive", "archives"]) {
            result[.archive] = archive.rawName
        } else if let allMail = usable.first(where: { box in
            box.flags.contains("\\all") || box.displayName.lowercased().contains("all mail")
        }) {
            result[.archive] = allMail.rawName
            archiveIsAllMail = true
        }
        return (result, archiveIsAllMail)
    }

    // MARK: - Selecting and searching

    func select(mailbox: String, readonly: Bool = false) throws {
        if selectedMailbox == mailbox && (readonly || !selectedReadOnly) { return }
        let verb = readonly ? "EXAMINE" : "SELECT"
        let records = try command("\(verb) \(quoted(mailbox))")
        try checkOK(records, tag: lastTag, context: .select)
        selectedMailbox = mailbox
        selectedReadOnly = readonly
    }

    func createMailbox(_ mailbox: String) throws {
        let records = try command("CREATE \(quoted(mailbox))")
        try checkOK(records, tag: lastTag, context: .general)
        selectedMailbox = nil
    }

    func searchAllUIDs(limit: Int) throws -> [UInt32] {
        let records = try command("UID SEARCH ALL")
        try checkOK(records, tag: lastTag, context: .general)
        var uids = parseSearchResults(records)
        uids.sort()
        if limit > 0 && uids.count > limit {
            return Array(uids.suffix(limit))
        }
        return uids
    }

    func searchMessageID(_ messageID: String, mailbox: String) throws -> [UInt32] {
        try select(mailbox: mailbox, readonly: true)
        let records = try command("UID SEARCH HEADER Message-ID \(quoted(messageID))")
        try checkOK(records, tag: lastTag, context: .general)
        return parseSearchResults(records)
    }

    private func parseSearchResults(_ records: [Record]) -> [UInt32] {
        var uids: [UInt32] = []
        for record in records where record.text.uppercased().hasPrefix("* SEARCH") {
            let parts = record.text.split(separator: " ").dropFirst(2)
            for part in parts {
                if let value = UInt32(part) { uids.append(value) }
            }
        }
        return uids
    }

    func fetchMessages(uids: [UInt32]) throws -> [IMAPFetchedMessage] {
        guard !uids.isEmpty else { return [] }
        var fetched: [IMAPFetchedMessage] = []
        var index = 0
        let chunkSize = 12
        while index < uids.count {
            let end = min(index + chunkSize, uids.count)
            let chunk = uids[index..<end].map(String.init).joined(separator: ",")
            let fields = gmailExtensions
                ? "UID FLAGS INTERNALDATE X-GM-LABELS BODY.PEEK[]"
                : "UID FLAGS INTERNALDATE BODY.PEEK[]"
            let records = try command("UID FETCH \(chunk) (\(fields))")
            try checkOK(records, tag: lastTag, context: .general)

            for record in records {
                guard record.text.uppercased().contains("FETCH") else { continue }
                let line = record.text
                guard let uid = matchNumber(in: line, pattern: #"\bUID\s+(\d+)"#).flatMap({ UInt32($0) }) else { continue }
                let flagsText = matchText(in: line, pattern: #"\bFLAGS\s+\(([^)]*)\)"#) ?? ""
                let flags = Set(flagsText.lowercased().split(separator: " ").map(String.init))
                let internalRaw = matchText(in: line, pattern: #"\bINTERNALDATE\s+"([^"]+)""#)
                let labelsRaw = matchText(in: line, pattern: #"\bX-GM-LABELS\s+\(([^)]*)\)"#) ?? ""
                let labels = labelsRaw.lowercased().split(separator: " ").map { token -> String in
                    String(token).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                }
                let raw = record.literal ?? Data()
                fetched.append(
                    IMAPFetchedMessage(
                        uid: uid,
                        flags: flags,
                        internalDate: MIMEParser.parseIMAPDate(internalRaw),
                        raw: raw,
                        gmailLabels: labels
                    )
                )
            }
            index = end
        }
        return fetched
    }

    // MARK: - Changes

    func setFlag(uids: [UInt32], flag: String, enabled: Bool, mailbox: String) throws {
        guard !uids.isEmpty else { return }
        try select(mailbox: mailbox)
        let list = uids.map(String.init).joined(separator: ",")
        let mode = enabled ? "+" : "-"
        let records = try command("UID STORE \(list) \(mode)FLAGS.SILENT (\(flag))")
        try checkOK(records, tag: lastTag, context: .general)
    }

    func setGmailInboxLabel(uids: [UInt32], enabled: Bool, mailbox: String) throws {
        guard !uids.isEmpty else { return }
        try select(mailbox: mailbox)
        let list = uids.map(String.init).joined(separator: ",")
        let mode = enabled ? "+" : "-"
        let records = try command("UID STORE \(list) \(mode)X-GM-LABELS (\\Inbox)")
        try checkOK(records, tag: lastTag, context: .general)
    }

    func copyMove(uids: [UInt32], from source: String, to destination: String) throws {
        guard !uids.isEmpty else { return }
        try select(mailbox: source)
        let list = uids.map(String.init).joined(separator: ",")
        if capabilities.contains("MOVE") {
            let records = try command("UID MOVE \(list) \(quoted(destination))")
            try checkOK(records, tag: lastTag, context: .general)
            return
        }
        let copyRecords = try command("UID COPY \(list) \(quoted(destination))")
        try checkOK(copyRecords, tag: lastTag, context: .general)
        try deleteFromSelected(uids: uids)
    }

    func deleteMessages(uids: [UInt32], mailbox: String) throws {
        guard !uids.isEmpty else { return }
        try select(mailbox: mailbox)
        try deleteFromSelected(uids: uids)
    }

    private func deleteFromSelected(uids: [UInt32]) throws {
        let list = uids.map(String.init).joined(separator: ",")
        let storeRecords = try command("UID STORE \(list) +FLAGS.SILENT (\\Deleted)")
        try checkOK(storeRecords, tag: lastTag, context: .general)
        if capabilities.contains("UIDPLUS") {
            let expunge = try command("UID EXPUNGE \(list)")
            try checkOK(expunge, tag: lastTag, context: .general)
        } else {
            let expunge = try command("EXPUNGE")
            try checkOK(expunge, tag: lastTag, context: .general)
        }
    }

    func append(mailbox: String, raw: Data, flags: [String], date: Date) throws {
        let tag = nextTag()
        let flagList = flags.isEmpty ? "" : "(\(flags.joined(separator: " "))) "
        let dateString = Self.imapDate(date)
        let header = "\(tag) APPEND \(quoted(mailbox)) \(flagList)\"\(dateString)\" {\(raw.count)}\r\n"
        try connection.write(header)

        var sawContinuation = false
        var responses: [Record] = []
        while true {
            let line = try connection.readLine()
            if line.hasPrefix("+") {
                try connection.write(raw)
                try connection.write("\r\n")
                sawContinuation = true
                continue
            }
            if line.hasPrefix(tag + " ") {
                responses.append(Record(text: line, literal: nil))
                break
            }
            responses.append(Record(text: line, literal: nil))
            if responses.count > 200 {
                throw MailServiceError.server("The mail server took too long to answer.")
            }
        }
        if !sawContinuation {
            // Some servers reject with a tagged line right away.
            try checkOK(responses, tag: tag, context: .general)
            return
        }
        try checkOK(responses, tag: tag, context: .general)
    }

    // MARK: - Command plumbing

    private var lastTag: String {
        "LM\(String(format: "%04d", tagNumber))"
    }

    private func nextTag() -> String {
        tagNumber += 1
        return "LM\(String(format: "%04d", tagNumber))"
    }

    private func command(_ body: String) throws -> [Record] {
        let tag = nextTag()
        try connection.write("\(tag) \(body)\r\n")
        var records: [Record] = []
        while true {
            let line = try connection.readLine()
            if line.uppercased().hasPrefix("* BYE") {
                throw MailServiceError.offline("The mail server closed the connection.")
            }
            if line.hasPrefix(tag + " ") {
                records.append(Record(text: line, literal: nil))
                break
            }
            if let size = literalSize(in: line) {
                let data = try connection.readExactly(size)
                let remainder = (try? connection.readLine()) ?? ""
                let combined = remainder.isEmpty ? line : line + remainder
                records.append(Record(text: combined, literal: data))
            } else {
                records.append(Record(text: line, literal: nil))
            }
            if records.count > 2000 {
                throw MailServiceError.server("The mail server sent too much data.")
            }
        }
        return records
    }

    private func checkOK(_ records: [Record], tag: String, context: Context) throws {
        guard let final = records.last(where: { $0.text.hasPrefix(tag + " ") }) ?? records.last else {
            throw MailServiceError.server("The mail server did not answer.")
        }
        let parts = final.text.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        let status = parts.count > 1 ? String(parts[1]).uppercased() : ""
        if status == "OK" { return }
        let detail = parts.count > 2 ? String(parts[2]) : final.text
        let cleaned = cleanIMAPText(detail)
        let upper = detail.uppercased()
        if context == .login || upper.contains("AUTHENTICATIONFAILED") || upper.contains("INVALID CREDENTIALS") || upper.contains("AUTHENTICATE") {
            if context == .login || upper.contains("AUTHENTICATIONFAILED") || upper.contains("INVALID CREDENTIALS") {
                throw MailServiceError.auth("Email or password was not accepted. Check the app password.")
            }
        }
        if context == .select && (upper.contains("NONEXISTENT") || upper.contains("DOESN'T EXIST") || upper.contains("NOT FOUND")) {
            throw MailServiceError.server("That mail folder is not on the server.")
        }
        throw MailServiceError.server(cleaned.isEmpty ? "The mail server did not accept that." : cleaned)
    }

    private enum Context {
        case general
        case login
        case select
    }

    private func cleanIMAPText(_ text: String) -> String {
        text.replacingOccurrences(of: #"^\[[^\]]+\]\s*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func literalSize(in line: String) -> Int? {
        guard let range = line.range(of: #"\{(\d+)\+?\}$"#, options: .regularExpression) else { return nil }
        let inner = line[range].trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
        let digits = inner.hasSuffix("+") ? String(inner.dropLast()) : inner
        return Int(digits)
    }

    private func quoted(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private func unquote(_ value: String) -> String {
        var text = value
        if text.hasPrefix("\"") && text.hasSuffix("\"") && text.count >= 2 {
            text = String(text.dropFirst().dropLast())
        }
        return text.replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private func closingQuote(in text: String, startingAt start: String.Index) -> String.Index? {
        var index = text.index(after: start)
        var escaped = false
        while index < text.endIndex {
            let character = text[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                return index
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func imapDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "d-MMM-yyyy HH:mm:ss Z"
        return formatter.string(from: date)
    }

    private func matchNumber(in text: String, pattern: String) -> Int? {
        matchText(in: text, pattern: pattern).flatMap(Int.init)
    }

    private func matchText(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    static func decodeModifiedUTF7(_ raw: String) -> String {
        guard raw.contains("&") else { return raw }
        var result = ""
        var index = raw.startIndex
        while index < raw.endIndex {
            let character = raw[index]
            if character == "&" {
                if let dash = raw[index...].firstIndex(of: "-") {
                    let encoded = String(raw[raw.index(after: index)..<dash])
                    if encoded.isEmpty {
                        result.append("&")
                    } else if let decoded = decodeUTF7Chunk(encoded) {
                        result.append(decoded)
                    } else {
                        result.append("&" + encoded + "-")
                    }
                    index = raw.index(after: dash)
                    continue
                }
            }
            result.append(character)
            index = raw.index(after: index)
        }
        return result
    }

    private static func decodeUTF7Chunk(_ encoded: String) -> String? {
        var base64 = encoded.replacingOccurrences(of: ",", with: "/")
        while base64.count % 4 != 0 { base64.append("=") }
        guard let data = Data(base64Encoded: base64) else { return nil }
        let units = stride(from: 0, to: data.count - 1, by: 2).map { offset -> UInt16 in
            (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
        }
        return String(decoding: units, as: UTF16.self)
    }
}
