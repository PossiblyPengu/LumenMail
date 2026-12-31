//
//  SMTPClient.swift
//  LumenMail
//
//  Sends outgoing mail over SMTP with SSL/TLS or STARTTLS and a plain
//  username and password (an app password for the big providers).
//

import Foundation

struct OutgoingMail {
    var fromName: String
    var fromEmail: String
    var recipients: [Person]
    var cc: [Person] = []
    var subject: String
    var body: String
    var date: Date = Date()
    var messageID: String
    var inReplyTo: String?
    var references: [String] = []
}

enum SMTPMessageBuilder {
    static func build(_ mail: OutgoingMail) -> Data {
        var headers: [String] = []
        headers.append("From: \(formatAddress(name: mail.fromName, email: mail.fromEmail))")
        if !mail.recipients.isEmpty {
            headers.append("To: \(mail.recipients.map { formatAddress(name: $0.name, email: $0.email) }.joined(separator: ", "))")
        }
        if !mail.cc.isEmpty {
            headers.append("Cc: \(mail.cc.map { formatAddress(name: $0.name, email: $0.email) }.joined(separator: ", "))")
        }
        headers.append("Subject: \(encodeHeader(mail.subject))")
        headers.append("Date: \(rfc2822(mail.date))")
        headers.append("Message-ID: \(mail.messageID)")
        if let inReplyTo = mail.inReplyTo, !inReplyTo.isEmpty {
            headers.append("In-Reply-To: \(inReplyTo)")
        }
        if !mail.references.isEmpty {
            headers.append("References: \(mail.references.joined(separator: " "))")
        }
        headers.append("MIME-Version: 1.0")
        headers.append("Content-Type: text/plain; charset=utf-8")
        headers.append("Content-Transfer-Encoding: base64")

        let body = mail.body.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let encodedBody = wrapBase64(Data(body.utf8).base64EncodedString())
        let message = headers.joined(separator: "\r\n") + "\r\n\r\n" + encodedBody + "\r\n"
        return Data(message.utf8)
    }

    private static func formatAddress(name: String, email: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "<\(email)>" }
        if !trimmed.allSatisfy({ $0.isASCII }) || trimmed.contains("=?") {
            return "\(encodeHeader(trimmed)) <\(email)>"
        }
        let specials = CharacterSet(charactersIn: "()<>[]:;@\\,.\"")
        if trimmed.rangeOfCharacter(from: specials) != nil {
            let escaped = trimmed
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\" <\(email)>"
        }
        return "\(trimmed) <\(email)>"
    }

    static func encodeHeader(_ text: String) -> String {
        let cleaned = text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        if cleaned.allSatisfy({ $0.isASCII && $0 != "?" }) && !cleaned.contains("=?") {
            return cleaned
        }
        let base64 = Data(cleaned.utf8).base64EncodedString()
        return "=?UTF-8?B?\(base64)?="
    }

    private static func rfc2822(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter.string(from: date)
    }

    private static func wrapBase64(_ text: String) -> String {
        var lines: [String] = []
        var index = text.startIndex
        while index < text.endIndex {
            let end = text.index(index, offsetBy: 76, limitedBy: text.endIndex) ?? text.endIndex
            lines.append(String(text[index..<end]))
            index = end
        }
        return lines.joined(separator: "\r\n")
    }

    static func rfc2822Date(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter.string(from: date)
    }
}

final class SMTPClient {
    private let settings: MailServerSettings
    private let username: String
    private let password: String
    private let oauthAccessToken: String?
    private let connection = MailConnection()
    private var capabilities: Set<String> = []
    private var isOpen = false

    init(settings: MailServerSettings, username: String, password: String, oauthAccessToken: String? = nil) {
        self.settings = settings
        self.username = username
        self.password = password
        self.oauthAccessToken = oauthAccessToken
    }

    deinit {
        connection.close()
    }

    func verify() throws {
        try openAndAuthenticate()
        try quit()
    }

    func send(raw: Data, from email: String, recipients: [String]) throws {
        try openAndAuthenticate()
        defer { try? quit() }

        try command("MAIL FROM:<\(email)>", expecting: [250])
        for recipient in recipients {
            do {
                try command("RCPT TO:<\(recipient)>", expecting: [250, 251])
            } catch let error as MailServiceError {
                if case .server = error {
                    throw MailServiceError.server("The server did not accept \(recipient).")
                }
                throw error
            }
        }
        try command("DATA", expecting: [354])

        var payload = raw
        if payload.isEmpty { payload = Data("\r\n".utf8) }
        let text = String(data: payload, encoding: .utf8) ?? String(data: payload, encoding: .isoLatin1) ?? ""
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let stuffed = lines.map { $0.hasPrefix(".") ? "." + $0 : $0 }.joined(separator: "\r\n")
        try connection.write(stuffed + "\r\n.\r\n")
        let reply = try readReply()
        guard replyCode(reply) == 250 else {
            throw mapError(reply, fallback: "The server did not accept the message.")
        }
    }

    private func openAndAuthenticate() throws {
        try connection.open(host: settings.host, port: settings.port, security: settings.security)
        isOpen = true
        let greeting = try readReply()
        guard replyCode(greeting) == 220 else {
            throw mapError(greeting, fallback: "The mail server said hello in an unexpected way.")
        }

        try ehlo()

        if settings.security == .startTLS {
            guard capabilities.contains("STARTTLS") else {
                throw MailServiceError.message("This server does not offer STARTTLS. Try SSL/TLS on port 465.")
            }
            try command("STARTTLS", expecting: [220])
            try connection.startTLS(host: settings.host)
            capabilities = []
            try ehlo()
        }

        try authenticate()
    }

    private func ehlo() throws {
        try connection.write("EHLO lumenmail.local\r\n")
        let reply = try readReply()
        guard replyCode(reply) == 250 else {
            throw mapError(reply, fallback: "The mail server did not answer.")
        }
        capabilities = []
        for line in reply.dropFirst() {
            let trimmed = line.dropFirst(min(4, line.count)).trimmingCharacters(in: .whitespaces)
            let upper = trimmed.uppercased()
            capabilities.insert(upper)
            for token in upper.split(whereSeparator: { $0 == " " || $0 == "=" }) {
                capabilities.insert(String(token))
            }
        }
    }

    private func authenticate() throws {
        if let oauthAccessToken, !oauthAccessToken.isEmpty {
            try authenticateXOAUTH2(oauthAccessToken)
            return
        }
        do {
            let hasPlain = capabilities.contains("PLAIN") || capabilities.contains("AUTH PLAIN")
            let hasLogin = capabilities.contains("LOGIN") || capabilities.contains("AUTH LOGIN")
            if hasPlain || !hasLogin {
                do {
                    let payload = "\u{0}\(username)\u{0}\(password)"
                    let encoded = Data(payload.utf8).base64EncodedString()
                    try command("AUTH PLAIN \(encoded)", expecting: [235])
                    return
                } catch let error as MailServiceError {
                    if case .auth = error { throw error }
                    if hasLogin { try login(); return }
                    throw error
                }
            }
            try login()
        } catch let error as MailServiceError {
            if case .server = error {
                throw MailServiceError.auth("Email or password was not accepted by the mail server.")
            }
            throw error
        }
    }

    private func authenticateXOAUTH2(_ token: String) throws {
        let payload = "user=\(username)\u{01}auth=Bearer \(token)\u{01}\u{01}"
        let encoded = Data(payload.utf8).base64EncodedString()
        try connection.write("AUTH XOAUTH2 \(encoded)\r\n")
        let reply = try readReply()
        let code = replyCode(reply)
        if code == 235 { return }
        if code == 334 {
            try connection.write("\r\n")
            let finalReply = try readReply()
            if replyCode(finalReply) == 235 { return }
            throw mapError(finalReply, fallback: "Sign-in failed. Add the account again.")
        }
        throw mapError(reply, fallback: "Sign-in failed. Add the account again.")
    }

    private func login() throws {
        try command("AUTH LOGIN", expecting: [334])
        try command(Data(username.utf8).base64EncodedString(), expecting: [334])
        try command(Data(password.utf8).base64EncodedString(), expecting: [235])
    }

    private func command(_ text: String, expecting codes: [Int]) throws {
        try connection.write(text + "\r\n")
        let reply = try readReply()
        let code = replyCode(reply)
        if !codes.contains(code) {
            throw mapError(reply, fallback: "The mail server did not accept that.")
        }
    }

    private func quit() throws {
        guard isOpen else { return }
        isOpen = false
        try? connection.write("QUIT\r\n")
        _ = try? connection.readLine()
        connection.close()
    }

    private func readReply() throws -> [String] {
        var lines: [String] = []
        while true {
            let line = try connection.readLine()
            lines.append(line)
            let code = replyCode([line])
            if code == 0 { break }
            if line.count == 3 { break }
            let separator = line[line.index(line.startIndex, offsetBy: 3)]
            if separator == " " { break }
            if lines.count > 100 {
                throw MailServiceError.server("The mail server sent too many lines.")
            }
        }
        return lines
    }

    private func replyCode(_ lines: [String]) -> Int {
        guard let first = lines.first, first.count >= 3 else { return 0 }
        return Int(first.prefix(3)) ?? 0
    }

    private func mapError(_ lines: [String], fallback: String) -> MailServiceError {
        let code = replyCode(lines)
        let message = lines.joined(separator: " ")
        if code == 535 || code == 534 || code == 530 {
            return .auth("Email or password was not accepted by the mail server.")
        }
        if code == 0 {
            return .offline(fallback)
        }
        let cleaned = message
            .replacingOccurrences(of: "\(code) ", with: "")
            .replacingOccurrences(of: "\(code)-", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return .server(cleaned.isEmpty ? fallback : cleaned)
    }
}
