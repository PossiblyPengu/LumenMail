//
//  MIMEParser.swift
//  LumenMail
//
//  Reads a raw RFC 822 message into the app's MailMessage pieces: senders,
//  recipients, a readable plain-text body, and attachment names.
//

import Foundation

struct ParsedEmail {
    var from: Person
    var to: [Person]
    var cc: [Person]
    var subject: String
    var date: Date
    var body: String
    var attachments: [MailAttachment]
    var messageID: String?
    var references: [String]
    var inReplyTo: String?
}

enum MIMEParser {
    private struct HeaderBlock {
        var headers: [String: String]
        var body: Data
    }

    private struct PartContent {
        var plain: String?
        var html: String?
        var attachments: [MailAttachment]
    }

    static func parse(_ data: Data, fallbackDate: Date? = nil, fallbackFrom: Person? = nil) -> ParsedEmail {
        let block = splitHeadersAndBody(data)
        let headers = block.headers

        let from = parseAddresses(headers["from"] ?? "").first
            ?? fallbackFrom
            ?? Person(name: "Unknown sender", email: "")
        let to = parseAddresses(headers["to"] ?? "")
        let cc = parseAddresses(headers["cc"] ?? "")
        let subject = decodeEncodedWords(headerValue(headers, "subject") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let date = parseDate(headers["date"]) ?? fallbackDate ?? Date()
        let messageID = normalizedMessageID(headers["message-id"])
        let inReplyTo = parseMessageIDs(headers["in-reply-to"]).first
        let references = parseMessageIDs(headers["references"])

        let content = extractContent(block.body, headers: headers, isRoot: true)
        var text: String
        if let plain = content.plain, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = plain
        } else if let html = content.html, !html.isEmpty {
            text = htmlToText(html)
        } else {
            text = ""
        }
        // Some senders put full HTML documents inside a text/plain part. If
        // what arrived reads like a web page, render it as readable text too.
        if looksLikeHTML(text) {
            text = htmlToText(text)
        }

        return ParsedEmail(
            from: from,
            to: to,
            cc: cc,
            subject: subject,
            date: date,
            body: tidyBody(text),
            attachments: dedupeAttachments(content.attachments),
            messageID: messageID,
            references: references,
            inReplyTo: inReplyTo
        )
    }

    // MARK: - Headers

    private static func splitHeadersAndBody(_ data: Data) -> HeaderBlock {
        let separatorCRLF = Data("\r\n\r\n".utf8)
        let separatorLF = Data("\n\n".utf8)
        let crlfRange = data.range(of: separatorCRLF)
        let lfRange = data.range(of: separatorLF)
        let chosen: (Range<Data.Index>, Int)?
        if let crlfRange, let lfRange {
            if crlfRange.lowerBound <= lfRange.lowerBound {
                chosen = (crlfRange, 4)
            } else {
                chosen = (lfRange, 2)
            }
        } else if let crlfRange {
            chosen = (crlfRange, 4)
        } else if let lfRange {
            chosen = (lfRange, 2)
        } else {
            chosen = nil
        }

        guard let chosen else {
            return HeaderBlock(headers: [:], body: data)
        }
        let headerData = data.subdata(in: 0..<chosen.0.lowerBound)
        let bodyData = data.subdata(in: chosen.0.upperBound..<data.endIndex)
        let headerText = String(data: headerData, encoding: .isoLatin1) ?? ""
        return HeaderBlock(headers: parseHeaderLines(headerText), body: bodyData)
    }

    private static func parseHeaderLines(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var currentKey: String?
        var currentValue = ""

        func flush() {
            guard let key = currentKey else { return }
            if result[key] == nil {
                result[key] = currentValue.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            currentKey = nil
            currentValue = ""
        }

        for rawLine in text.components(separatedBy: .newlines) {
            if rawLine.hasPrefix(" ") || rawLine.hasPrefix("\t") {
                if currentKey != nil {
                    currentValue += " " + rawLine.trimmingCharacters(in: .whitespaces)
                }
                continue
            }
            flush()
            guard let colon = rawLine.firstIndex(of: ":") else { continue }
            let key = rawLine[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = rawLine[rawLine.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            currentKey = key
            currentValue = value
        }
        flush()
        return result
    }

    private static func headerValue(_ headers: [String: String], _ key: String) -> String? {
        headers[key]
    }

    // MARK: - Content extraction

    private static func extractContent(_ data: Data, headers: [String: String], isRoot: Bool) -> PartContent {
        let contentType = parseParameterHeader(headers["content-type"] ?? "text/plain")
        let mimeType = contentType.value.lowercased()
        let disposition = parseParameterHeader(headers["content-disposition"] ?? "")

        if mimeType.hasPrefix("multipart/") {
            guard let boundary = contentType.parameters["boundary"], !boundary.isEmpty else {
                return PartContent(plain: nil, html: nil, attachments: [])
            }
            var combined = PartContent(plain: nil, html: nil, attachments: [])
            for partData in splitMultipart(data, boundary: boundary) {
                let partBlock = splitHeadersAndBody(partData)
                let partContent = extractContent(partBlock.body, headers: partBlock.headers, isRoot: false)
                if combined.plain == nil, let plain = partContent.plain, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    combined.plain = plain
                }
                if combined.html == nil, let html = partContent.html, !html.isEmpty {
                    combined.html = html
                }
                combined.attachments.append(contentsOf: partContent.attachments)
            }
            return combined
        }

        let decoded = decodeTransfer(data, encoding: headers["content-transfer-encoding"])
        let charset = contentType.parameters["charset"]
        let filename = disposition.parameters["filename"]
            ?? contentType.parameters["name"]
            ?? disposition.parameters["filename*"]

        let isAttachment = disposition.value.lowercased() == "attachment"
            || (filename != nil && !filename!.isEmpty && !mimeType.hasPrefix("text/"))

        if mimeType == "text/plain" && !isAttachment {
            return PartContent(plain: decodeText(decoded, charset: charset), html: nil, attachments: [])
        }
        if mimeType == "text/html" && !isAttachment {
            return PartContent(plain: nil, html: decodeText(decoded, charset: charset), attachments: [])
        }
        if mimeType == "multipart/alternative" || mimeType == "multipart/mixed" || mimeType == "multipart/related" {
            return PartContent(plain: nil, html: nil, attachments: [])
        }
        if isAttachment || (filename != nil && !filename!.isEmpty) {
            let name = decodeEncodedWords(filename ?? "Attachment")
            let attachment = MailAttachment(name: name.isEmpty ? "Attachment" : name, size: formattedSize(decoded.count))
            return PartContent(plain: nil, html: nil, attachments: [attachment])
        }
        return PartContent(plain: nil, html: nil, attachments: [])
    }

    private static func splitMultipart(_ data: Data, boundary: String) -> [Data] {
        let marker = Data("--\(boundary)".utf8)
        var parts: [Data] = []
        var searchStart = data.startIndex
        var segmentStart: Data.Index?

        while let range = data.range(of: marker, options: [], in: searchStart..<data.endIndex) {
            if let start = segmentStart {
                var end = range.lowerBound
                // Trim the CRLF or LF before the boundary.
                if end > start, data[end - 1] == 10 { end -= 1 }
                if end > start, data[end - 1] == 13 { end -= 1 }
                if end > start {
                    parts.append(data.subdata(in: start..<end))
                }
            }
            var next = range.upperBound
            if next + 1 < data.endIndex, data[next] == 45, data[next + 1] == 45 {
                // Closing boundary.
                break
            }
            if next < data.endIndex, data[next] == 13 { next += 1 }
            if next < data.endIndex, data[next] == 10 { next += 1 }
            segmentStart = next
            searchStart = next
        }
        return parts
    }

    private static func decodeTransfer(_ data: Data, encoding: String?) -> Data {
        let value = (encoding ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value == "base64" {
            let cleaned = data.filter { byte in
                !(byte == 13 || byte == 10 || byte == 32 || byte == 9)
            }
            return Data(base64Encoded: cleaned, options: [.ignoreUnknownCharacters]) ?? data
        }
        if value == "quoted-printable" {
            return decodeQuotedPrintable(data)
        }
        return data
    }

    private static func decodeQuotedPrintable(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 61 { // '='
                if index + 2 < bytes.count, bytes[index + 1] == 13, bytes[index + 2] == 10 {
                    index += 3
                    continue
                }
                if index + 1 < bytes.count, bytes[index + 1] == 10 {
                    index += 2
                    continue
                }
                if index + 2 < bytes.count,
                   let high = hexValue(bytes[index + 1]),
                   let low = hexValue(bytes[index + 2]) {
                    output.append(high * 16 + low)
                    index += 3
                    continue
                }
            }
            output.append(byte)
            index += 1
        }
        return Data(output)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 48...57: return byte - 48
        case 65...70: return byte - 65 + 10
        case 97...102: return byte - 97 + 10
        default: return nil
        }
    }

    private static func decodeText(_ data: Data, charset: String?) -> String {
        let name = (charset ?? "utf-8").lowercased()
        if name.contains("utf-16") {
            if let text = String(data: data, encoding: .utf16) { return text }
        }
        if name.contains("windows-1252") || name.contains("cp1252") {
            if let text = String(data: data, encoding: .windowsCP1252) { return text }
        }
        if name.contains("iso-8859-1") || name.contains("latin") {
            if let text = String(data: data, encoding: .isoLatin1) { return text }
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .windowsCP1252) { return text }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    private static func parseParameterHeader(_ value: String) -> (value: String, parameters: [String: String]) {
        let pieces = splitSemicolons(value)
        let main = pieces.first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        var parameters: [String: String] = [:]
        for piece in pieces.dropFirst() {
            guard let equals = piece.firstIndex(of: "=") else { continue }
            let key = piece[..<equals].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var raw = piece[piece.index(after: equals)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.hasPrefix("\"") && raw.hasSuffix("\"") && raw.count >= 2 {
                raw = String(raw.dropFirst().dropLast())
            }
            raw = raw.replacingOccurrences(of: "\\\"", with: "\"")
            if !key.isEmpty { parameters[key] = raw }
        }
        return (main, parameters)
    }

    private static func splitSemicolons(_ value: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        var escaped = false
        for character in value {
            if escaped {
                current.append(character)
                escaped = false
                continue
            }
            if character == "\\" {
                current.append(character)
                escaped = true
                continue
            }
            if character == "\"" {
                inQuotes.toggle()
                current.append(character)
                continue
            }
            if character == ";" && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        result.append(current)
        return result
    }

    // MARK: - Encoded words and HTML

    private static func decodeEncodedWords(_ text: String) -> String {
        guard text.contains("=?") else { return text }
        let pattern = #"=\?([^?]+)\?([BbQq])\?([^?]*)\?="#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }

        var output = ""
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                output += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            }
            let charset = ns.substring(with: match.range(at: 1))
            let encoding = ns.substring(with: match.range(at: 2)).uppercased()
            let payload = ns.substring(with: match.range(at: 3))
            var decodedData: Data?
            if encoding == "B" {
                decodedData = Data(base64Encoded: payload, options: [.ignoreUnknownCharacters])
            } else {
                let plus = payload.replacingOccurrences(of: "_", with: " ")
                decodedData = decodeQuotedPrintable(Data(plus.utf8))
            }
            if let decodedData {
                output += decodeText(decodedData, charset: charset)
            } else {
                output += ns.substring(with: match.range)
            }
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            output += ns.substring(from: cursor)
        }
        return output
    }

    private static func looksLikeHTML(_ text: String) -> Bool {
        let lowered = text.lowercased()
        if lowered.contains("<!doctype html") || lowered.contains("<html") || lowered.contains("<head>") {
            return true
        }
        // At least two different block markers and a few occurrences overall,
        // so ordinary prose that mentions a tag or two is left alone.
        let markers = ["<div", "<table", "<p>", "<p ", "<span", "<br", "<a href"]
        let distinct = markers.filter { lowered.contains($0) }.count
        let total = markers.reduce(0) { $0 + lowered.components(separatedBy: $1).count - 1 }
        return distinct >= 2 && total >= 4
    }

    private static func htmlToText(_ html: String) -> String {
        var text = html
        // Comments and everything that is not meant to be read.
        text = text.replacingOccurrences(of: "(?s)<!--.*?-->", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?is)<head[^>]*>.*?</head>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?is)<(script|style|noscript|svg|title)[^>]*>.*?</\\1>", with: "", options: .regularExpression)
        // Line structure: breaks, block ends, list items, table cells.
        text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</(p|div|tr|li|h[1-6]|blockquote|pre|table|section|article|header|footer)>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)<li[^>]*>", with: "• ", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</t[dh]>|<wbr\\s*/?>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?s)<[^>]+>", with: "", options: .regularExpression)
        text = decodeHTMLEntities(text)
        return text
    }

    private static func decodeHTMLEntities(_ input: String) -> String {
        var text = input
        // Numeric (decimal and hex) character references first.
        text = decodeNumericEntities(text, pattern: "&#(\\d+);", radix: 10)
        text = decodeNumericEntities(text, pattern: "(?i)&#x([0-9a-f]+);", radix: 16)
        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&apos;", "'"), ("&copy;", "©"), ("&reg;", "®"),
            ("&trade;", "™"), ("&mdash;", "—"), ("&ndash;", "–"), ("&hellip;", "…"),
            ("&rsquo;", "’"), ("&lsquo;", "‘"), ("&ldquo;", "“"), ("&rdquo;", "”"),
            ("&bull;", "•"), ("&middot;", "·"), ("&laquo;", "«"), ("&raquo;", "»"),
            ("&deg;", "°"), ("&plusmn;", "±"), ("&times;", "×"), ("&divide;", "÷"),
            ("&sect;", "§"), ("&para;", "¶"), ("&pound;", "£"), ("&euro;", "€"),
            ("&yen;", "¥"), ("&cent;", "¢"), ("&eacute;", "é"), ("&egrave;", "è"),
            ("&agrave;", "à"), ("&ccedil;", "ç"), ("&uuml;", "ü"), ("&ouml;", "ö"),
            ("&auml;", "ä"), ("&szlig;", "ß"), ("&ntilde;", "ñ")
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        // Any unknown entity: drop the marker but keep the reading flow intact.
        text = text.replacingOccurrences(of: "&[A-Za-z]+;", with: " ", options: .regularExpression)
        return text
    }

    private static func decodeNumericEntities(_ input: String, pattern: String, radix: Int) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return input }

        var output = ""
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                output += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            }
            let digits = ns.substring(with: match.range(at: 1))
            if let value = Int(digits, radix: radix), value > 0, value < 0x110000, value != 0xFFFE, value != 0xFFFF,
               let scalar = Unicode.Scalar(value) {
                output.append(Character(scalar))
            }
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            output += ns.substring(from: cursor)
        }
        return output
    }

    private static func tidyBody(_ text: String) -> String {
        var cleaned = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        cleaned = cleaned.replacingOccurrences(of: "[ \\t]+\\n", with: "\n", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count > 20_000 {
            cleaned = String(cleaned.prefix(20_000)) + "…"
        }
        return cleaned
    }

    // MARK: - Addresses and dates

    static func parseAddresses(_ raw: String) -> [Person] {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let pieces = splitAddresses(raw)
        var result: [Person] = []
        for piece in pieces {
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            var name = ""
            var email = ""
            if let open = trimmed.firstIndex(of: "<"), let close = trimmed.firstIndex(of: ">"), open < close {
                email = String(trimmed[trimmed.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
                name = String(trimmed[..<open]).trimmingCharacters(in: .whitespaces)
                name = name.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            } else {
                email = trimmed
            }
            email = email.trimmingCharacters(in: CharacterSet(charactersIn: "<> "))
            if email.contains("@") {
                let decodedName = decodeEncodedWords(name)
                let personName = decodedName.isEmpty ? Person.from(email: email).name : decodedName
                result.append(Person(name: personName, email: email))
                continue
            }
            let pattern = #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#
            if let range = trimmed.range(of: pattern, options: .regularExpression) {
                let found = String(trimmed[range])
                let before = trimmed[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                let decodedName = decodeEncodedWords(before).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
                result.append(Person(name: decodedName.isEmpty ? Person.from(email: found).name : decodedName, email: found))
            }
        }
        return result
    }

    private static func splitAddresses(_ value: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        var inAngle = false
        for character in value {
            if character == "\"" { inQuotes.toggle() }
            if character == "<" && !inQuotes { inAngle = true }
            if character == ">" && !inQuotes { inAngle = false }
            if character == "," && !inQuotes && !inAngle {
                result.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private static func parseMessageIDs(_ raw: String?) -> [String] {
        guard let raw, !raw.isEmpty else { return [] }
        let pattern = #"<[^>]+>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = raw as NSString
        return regex.matches(in: raw, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range)
        }
    }

    private static func normalizedMessageID(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let first = parseMessageIDs(trimmed).first { return first }
        return trimmed.contains("@") ? "<\(trimmed)>" : nil
    }

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let cleaned = raw.replacingOccurrences(of: "\\s*\\([^)]*\\)\\s*$", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let formats = [
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm Z",
            "d MMM yyyy HH:mm:ss Z",
            "d MMM yyyy HH:mm Z",
            "EEE, d MMM yy HH:mm:ss Z",
            "EEE, d MMM yy HH:mm Z",
            "yyyy-MM-dd'T'HH:mm:ssZ"
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.isLenient = true
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: cleaned) { return date }
        }
        return nil
    }

    static func parseIMAPDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "d-MMM-yyyy HH:mm:ss Z"
        return formatter.date(from: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func dedupeAttachments(_ attachments: [MailAttachment]) -> [MailAttachment] {
        var seen = Set<String>()
        var result: [MailAttachment] = []
        for attachment in attachments {
            let key = attachment.name.lowercased() + "|" + attachment.size
            if seen.insert(key).inserted {
                result.append(attachment)
            }
        }
        return result
    }

    static func formattedSize(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return String(format: "%.0f KB", kb) }
        let mb = kb / 1024
        return String(format: "%.1f MB", mb)
    }
}
