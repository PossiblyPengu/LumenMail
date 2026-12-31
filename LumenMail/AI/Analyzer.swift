//
//  Analyzer.swift
//  LumenMail
//
//  The on-device mail intelligence layer. It never needs a network connection:
//  the same rules back up the cloud model so summaries, priorities, suggested
//  replies and the inbox assistant keep working offline.
//

import Foundation

extension String {
    func rxMatches(_ pattern: String) -> Bool {
        range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func rxFirst(_ pattern: String) -> String? {
        guard let range = range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(self[range])
    }

    func rxReplace(_ pattern: String, with template: String, caseInsensitive: Bool = true) -> String {
        replacingOccurrences(
            of: pattern,
            with: template,
            options: caseInsensitive ? [.regularExpression, .caseInsensitive] : [.regularExpression]
        )
    }

    func rxAll(_ pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let source = self as NSString
        let range = NSRange(location: 0, length: source.length)
        return regex.matches(in: self, range: range).map { source.substring(with: $0.range) }
    }

    func rxMatchCount(_ pattern: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return 0 }
        return regex.numberOfMatches(in: self, range: NSRange(location: 0, length: (self as NSString).length))
    }
}

enum MailText {
    static func collapseWhitespace(_ text: String) -> String {
        text.rxReplace(#"\s+"#, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func trimTo(_ text: String, max: Int) -> String {
        let clean = collapseWhitespace(text)
        guard clean.count > max, max > 1 else { return clean }
        let cut = String(clean.prefix(max - 1))
        let threshold = Int(Double(max) * 0.6)
        if let lastSpace = cut.lastIndex(of: " "),
           cut.distance(from: cut.startIndex, to: lastSpace) > threshold {
            let shortened = String(cut[..<lastSpace])
            return shortened.rxReplace(#"[,:;\s]+$"#, with: "") + "…"
        }
        return cut.rxReplace(#"[,:;\s]+$"#, with: "") + "…"
    }
}

enum Analyzer {
    static let stopwords: Set<String> = [
        "the", "and", "for", "you", "your", "are", "with", "this", "that", "from", "have", "has",
        "was", "were", "will", "would", "could", "should", "can", "about", "what", "when", "where",
        "which", "who", "why", "how", "any", "all", "into", "out", "not", "but", "his", "her",
        "our", "their", "they", "them", "she", "him", "its", "been", "being", "does", "did", "had",
        "please", "just", "need", "needs", "today", "tomorrow", "there", "here", "than", "then",
        "some", "more", "most", "very", "also", "get", "got", "let", "know", "me", "my", "i", "a",
        "an", "to", "of", "in", "on", "at", "is", "it", "be", "do", "if", "or", "as", "by", "we"
    ]

    private static let greetingPattern = #"^(hi|hey|hello|dear|good (morning|afternoon|evening))\b[^.!?]{0,50}[,!]?$"#
    private static let signoffPattern = #"^(thanks|thank you|best|warm regards|kind regards|regards|cheers|talk soon|sent from my)\b[^.!?]{0,40}[,!]?$"#

    private static let actionPatterns: [String] = [
        #"\b(?:can|could|would|will) you\b"#,
        #"\bplease\s+(?:approve|arrange|check|confirm|review|reply|respond|send|sign|pay|book|share|leave|let me know|take a look|have a look)\b"#,
        #"\bneed(?:s|ed)?\s+(?:your|you to)\b"#,
        #"\b(?:your|a)\s+(?:sign-off|approval|review|feedback|take|rsvp|confirmation)\b"#,
        #"\b(?:let me know|reply by|respond by|rsvp|sign and return|review it|open to|are you free|are you available|confirm whether)\b"#,
        #"\baction required\b"#
    ]

    private static let startsWithVerbPattern = #"^(?:approve|confirm|review|sign|send|pay|arrange|book|reply|respond|rsvp|share|check|prepare|update|draft|schedule|call|email|let me know|get back)\b"#

    private static let newsletterPattern = #"\bunsubscribe\b|\bnewsletter\b|\bweekly (?:digest|roundup|update)\b|(?:^|[._-])(?:news|newsletter|digest|daily|marketing)@|@(?:mail\.)?(?:substack|beehiiv|mailchimp|therundown)"#
    private static let urgentPattern = #"\b(today|eod|asap|urgent|past due|overdue|immediately|right away|end of day)\b"#
    private static let moderatePattern = #"\b(tomorrow|tonight|this week|next week|monday|tuesday|wednesday|thursday|friday|saturday|sunday|deadline|due)\b"#
    private static let meetingPattern = #"\b(sync|meeting|invite|rsvp|calendar|zoom|huddle|design review)\b"#
    private static let sentenceKeywordPattern = #"\b(?:need|needs|sign-off|approve|confirm|deadline|due|launch|review|sign|payment|invoice|contract|renewal|offsite|agenda|friday|monday|tomorrow|today|eod|webinar|rsvp|intro|call|coffee|open to|ready|updated|comments)\b"#
    private static let noUrgencyPattern = #"\b(?:nothing is needed from you today|no action (?:is )?needed(?: right now)?|nothing is needed right now)\b"#
    private static let timeTokenPattern = #"(today|tonight|tomorrow|EOD|ASAP|end of day|next week|monday|tuesday|wednesday|thursday|friday|saturday|sunday|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\.?\s+\d{1,2})"#
    private static let signatureNamePattern = #"^[A-Z][A-Za-z'’-]+(?:\s+[A-Z][A-Za-z'’-]+)?$"#

    // MARK: - Message helpers

    static func latestMessage(_ thread: EmailThread) -> MailMessage {
        thread.latestMessage
    }

    static func isFromMe(_ message: MailMessage, me: Person) -> Bool {
        message.from.id == me.id
    }

    static func firstNameOf(_ message: MailMessage, me: Person) -> String {
        let local = message.from.email.lowercased().split(separator: "@").first.map(String.init) ?? ""
        if local.rxMatches(#"^(billing|support|notifications?|team|hello|daily|no-?reply|tickets|info|updates?)$"#) {
            return "there"
        }
        let first = message.from.name.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ").first.map(String.init) ?? ""
        if first.isEmpty || ["github", "notion", "team", "support", "billing"].contains(first.lowercased()) {
            return "there"
        }
        return first
    }

    static func cleanBody(_ body: String) -> String {
        var lines = body.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { line in
                if line.isEmpty { return false }
                if line.rxMatches(greetingPattern) { return false }
                if line.rxMatches(signoffPattern) { return false }
                return true
            }
        // A bare name on the final line is a signature, not content.
        if let last = lines.last, last.split(separator: " ").count <= 2, last.rxMatches(signatureNamePattern) {
            lines.removeLast()
        }
        return lines.joined(separator: "\n")
    }

    static func extractSentences(_ body: String) -> [String] {
        var out: [String] = []
        let decimalMarker = "§DOT§"
        for rawLine in cleanBody(body).components(separatedBy: .newlines) {
            let line = rawLine.rxReplace(#"^\s*(?:\d+[.)]|[-*•])\s+"#, with: "")
            if line.isEmpty { continue }
            // Keep decimals such as $2,480.00 in one piece while splitting sentences.
            let protected = line.rxReplace(#"(\d)\.(\d)"#, with: "$1\(decimalMarker)$2")
            let parts = protected.rxAll(#"[^.!?]+(?:[.!?]+|$)"#)
            for part in parts {
                let sentence = part
                    .replacingOccurrences(of: decimalMarker, with: ".")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let alphanumeric = sentence.rxReplace(#"[^a-zA-Z0-9]"#, with: "")
                if alphanumeric.count > 2 { out.append(sentence) }
            }
        }
        return out
    }

    static func trimTo(_ text: String, max: Int) -> String {
        MailText.trimTo(text, max: max)
    }

    static func extractDeadline(_ text: String) -> String? {
        // An explicit "by …" commitment wins over other dates mentioned in the note.
        if let explicit = text.rxFirst(#"\bby\s+"# + timeTokenPattern + #"\b"#) {
            return explicit.rxReplace(#"\s+"#, with: " ")
        }
        let relative = text.rxFirst(#"\b(?:before|due|until|on)\s+"# + timeTokenPattern + #"\b"#)
        if let relative {
            return relative.rxReplace(#"\s+"#, with: " ")
        }
        return text.rxFirst(#"\b(today|tonight|tomorrow|EOD|ASAP)\b"#)
    }

    static func extractActionItems(_ sentences: [String]) -> [String] {
        var items: [String] = []
        for sentence in sentences {
            let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.rxMatches(#":\s*$"#) { continue }

            let isReplyTimeRequest = trimmed.rxMatches(#"^(?:can|could|would) you (?:please )?(?:reply|respond|confirm|get back|let me know)\b[^?]*\b(?:by|before|today|tomorrow|eod)\b"#)
            if isReplyTimeRequest { continue }

            let isQuestionTask = trimmed.hasSuffix("?") && trimmed.rxMatches(#"\b(?:can|could|would|will) you\b|\bneed (?:your|me to)\b"#)
            let isRequest = trimmed.rxMatches(#"\b(?:please|need your|need you to|let me know|sign and return|confirm whether|reply by|respond by|rsvp|book your|your sign-off)\b"#)
            let isImperative = trimmed.rxMatches(startsWithVerbPattern)

            // Narrated context ("We are three days out and I need your sign-off…") belongs in
            // the summary; the concrete numbered asks that follow become the checklist.
            if !isQuestionTask && !isImperative && trimmed.count > 100 { continue }

            if isQuestionTask || isRequest || isImperative {
                items.append(trimTo(trimmed, max: 180))
            }
        }
        return Array(items.prefix(3))
    }

    // MARK: - Summaries

    private static func scoreSentence(_ sentence: String) -> Int {
        var score = 0
        let words = sentence.split(whereSeparator: { $0.isWhitespace })
        if words.count < 4 { score -= 3 }
        if sentence.contains("?") { score += 1 }
        if sentence.rxMatches(#"\d"#) { score += 1 }
        score += min(4, sentence.rxMatchCount(sentenceKeywordPattern) * 2)
        if sentence.rxMatches(#"^(?:good morning|good afternoon|hello|hi|hey)\b"#) { score -= 2 }
        return score
    }

    private static func summarizeSentences(_ sentences: [String], subject: String) -> String {
        if sentences.isEmpty {
            return subject.isEmpty ? "No content to summarize." : subject
        }
        let joined = sentences.joined(separator: " ")
        if joined.count <= 420 { return joined }

        let ranked = sentences.enumerated()
            .map { (sentence: $0.element, index: $0.offset, score: scoreSentence($0.element)) }
            .sorted { first, second in
                if first.score != second.score { return first.score > second.score }
                return first.index < second.index
            }
        let picked = ranked.prefix(4).sorted { $0.index < $1.index }
        return trimTo(picked.map(\.sentence).joined(separator: " "), max: 420)
    }

    // MARK: - Suggested replies

    private static func wrapReply(message: MailMessage, body: String, me: Person) -> String {
        let signature = me.firstName
        return "Hi \(firstNameOf(message, me: me)),\n\n\(body)\n\nBest,\n\(signature)"
    }

    private static func buildSmartReplies(
        thread: EmailThread,
        analysis: ThreadAnalysis,
        text: String,
        me: Person
    ) -> [SmartReply] {
        let message = latestMessage(thread)
        if analysis.category == .newsletter || analysis.category == .fyi || isFromMe(message, me: me) {
            return []
        }
        let lower = (thread.subject + "\n" + text).lowercased()
        let options: [(label: String, body: String)]

        if lower.rxMatches(#"invoice|payment|past due|billing|receipt"#) {
            options = [
                ("Pay this week", "Thanks for the reminder. I will arrange payment for the invoice by Friday and send over the payment reference."),
                ("Already paid", "I believe this was already sent. I will dig up the payment reference and reply with it today."),
                ("Need a copy", "Could you resend the invoice with our PO number included? I will make sure it goes into this week's payment run.")
            ]
        } else if lower.rxMatches(#"contract|renewal|agreement|redline|termination clause"#) {
            options = [
                ("Sign by Friday", "Thanks for sending the redlines over. I have reviewed the open item and will sign and return the agreement by Friday."),
                ("Quick call first", "Before I sign, could we jump on a quick call to align on the termination clause? I am free tomorrow morning."),
                ("Reviewing now", "I am reviewing the open item with our team and will confirm my decision by tomorrow.")
            ]
        } else if lower.rxMatches(#"pull request|pr #|merge into|files changed"#) {
            options = [
                ("On it today", "Thanks for flagging this. I will review the pull request today and leave my notes before we move ahead."),
                ("Need context", "Thanks for sending this over. Could you point me to the key files to focus on? I will take a look right after."),
                ("Later today", "I cannot get to this right now, but I will leave my review first thing tomorrow.")
            ]
        } else if lower.rxMatches(#"design review|figma|empty states|progress bar"#) {
            options = [
                ("Review before sync", "Thanks for putting this together. I will review the flow before our sync tomorrow and bring my notes on the empty states."),
                ("Looks promising", "This is heading in the right direction. I will leave comments on the progress bar in Figma today so we can talk it through tomorrow."),
                ("Need a little more time", "I will not get a proper look today, but I will review it first thing tomorrow morning before we meet.")
            ]
        } else if lower.rxMatches(#"launch|sign-off|final copy|hero copy|webinar|campaign"#) {
            options = [
                ("Approve all", "Approved. The final copy works for me, and we should keep the customer webinar on Sept 18. You are clear to lock it and move forward with the launch."),
                ("Approve with tweak", "I am happy with the direction. I have one small tweak to the hero copy and will drop comments in the brief now, then you are clear to lock it."),
                ("Hold the webinar", "Let us hold the final sign-off until we align on the webinar. I will confirm my decision by EOD today.")
            ]
        } else if lower.rxMatches(#"coffee|lunch|dinner|drinks|catch up"#) {
            options = [
                ("Tuesday works", "I would love to. Tuesday around 9 works for me. Same place as last time?"),
                ("Wednesday works", "Count me in. Wednesday at 9 sounds perfect. Looking forward to catching up."),
                ("Next week instead", "This week is a bit packed for me. Could we aim for the following week instead? I would love to see you.")
            ]
        } else if lower.rxMatches(#"intro call|intro to|quick favor|favor|20-minute intro"#) {
            options = [
                ("Happy to help", "I would be happy to help. Send over an intro and we will find a time next week."),
                ("Next week works", "I am swamped for the next few days, but next week is open. Could you suggest a couple of times that work for Maya?"),
                ("Short call", "Happy to do a quick 20-minute call. Send over a few options for next week and I will make one work.")
            ]
        } else if lower.rxMatches(#"offsite|agenda|travel|train|dietary|logistics"#) {
            options = [
                ("Booked", "Thanks for organizing. I have just booked my train and will send over my dietary requirements today."),
                ("Will confirm", "Thanks for pulling the agenda together. I will book my travel and confirm any dietary requirements by Monday."),
                ("Need details", "Thanks for sharing. Could you point me to the right travel link? I will get it booked and let you know about food by Monday.")
            ]
        } else if lower.rxMatches(#"meeting|sync|invite|rsvp|calendar|zoom|huddle"#) {
            options = [
                ("Works for me", "That time works for me. Please send the invite and I will be there."),
                ("Slightly later?", "I can make that work, but would 30 minutes later suit you? If not, the original time is fine."),
                ("Send details", "Thanks for setting this up. Could you send over the agenda and dial-in details before we meet?")
            ]
        } else {
            options = [
                ("Got it", "Thanks for the note. Got it and I will take care of it."),
                ("On it", "Thanks for flagging this. I will look into it and get back to you shortly."),
                ("Need more detail", "Thanks for sending this over. Could you share a little more detail so I can make sure I get it right?")
            ]
        }

        return options.prefix(3).map { option in
            SmartReply(label: option.label, text: wrapReply(message: message, body: option.body, me: me))
        }
    }

    // MARK: - Thread analysis

    static func analyzeThread(_ thread: EmailThread, me: Person) -> ThreadAnalysis {
        let message = latestMessage(thread)
        let body = message.body
        let subject = thread.subject
        let content = cleanBody(body)
        let sentences = extractSentences(body)
        let fromMe = isFromMe(message, me: me)
        let lower = (subject + "\n" + content).lowercased()
        let isNewsletter = lower.rxMatches(newsletterPattern)

        var score = 12
        var needsReply = false
        var category: MailCategory = .fyi

        if !isNewsletter && !fromMe {
            let hasQuestion = content.contains("?")
            let explicitAsk = actionPatterns.contains { content.rxMatches($0) }
                || sentences.contains { $0.rxMatches(startsWithVerbPattern) }
            needsReply = hasQuestion || explicitAsk

            if needsReply {
                let isMeeting = lower.rxMatches(meetingPattern) && !lower.rxMatches(#"intro call|coffee|lunch|dinner"#)
                category = isMeeting ? .meeting : .action
            }

            score += 15
            if needsReply { score += 24 }
            if content.rxMatches(#"\b(?:can|could|would|will) you\b|\bneed(?:s)? your\b|\bplease\b"#) { score += 15 }
            let urgencyContent = content.rxReplace(noUrgencyPattern, with: "")
            if urgencyContent.rxMatches(urgentPattern) { score += 22 }
            if urgencyContent.rxMatches(moderatePattern) { score += 10 }
            if thread.starred { score += 4 }
            if !message.attachments.isEmpty { score += 3 }
        } else if isNewsletter {
            score = 14
            category = .newsletter
            needsReply = false
        } else {
            score = 8
            category = .fyi
            needsReply = false
        }

        score = max(5, min(98, fromMe ? 8 : score))
        let priority: MailPriority
        if fromMe {
            priority = .low
        } else if score >= 78 {
            priority = .high
        } else if score >= 34 {
            priority = .medium
        } else {
            priority = .low
        }

        let deadline = isNewsletter || fromMe ? nil : extractDeadline(content)
        let actionItems = isNewsletter || fromMe ? [] : extractActionItems(sentences)
        let summary: String
        if actionItems.count >= 2 {
            // Lead with the concrete asks, then keep one line of context.
            let asks = actionItems.prefix(3).joined(separator: " ")
            let context = sentences.first { sentence in
                let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count >= 40 else { return false }
                if asks.lowercased().contains(String(trimmed.prefix(40)).lowercased()) { return false }
                return scoreSentence(trimmed) >= 4
            }
            let combined = context.map { asks + " " + $0 } ?? asks
            summary = trimTo(combined, max: 420)
        } else {
            summary = summarizeSentences(sentences, subject: subject)
        }
        let needsYou = !fromMe && (category == .action || category == .meeting)

        var result = ThreadAnalysis(
            priority: priority,
            score: score,
            category: category,
            needsReply: needsReply,
            needsYou: needsYou,
            summary: summary,
            actionItems: actionItems,
            deadline: deadline,
            smartReplies: [],
            source: .local,
            model: nil,
            warning: nil
        )
        result.smartReplies = buildSmartReplies(thread: thread, analysis: result, text: content, me: me)
        return result
    }

    // MARK: - Local rewriting

    private static func hasClosing(_ text: String) -> Bool {
        let tail = text.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .suffix(3)
            .joined(separator: " ")
        return tail.rxMatches(#"\b(?:best|regards|kind regards|warm regards|best regards|thanks|thank you|cheers|sincerely)\b"#)
    }

    static func localRewrite(_ text: String, tone: RewriteTone, signatureName: String) -> String {
        var out = text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if out.isEmpty { return "" }

        switch tone {
        case .shorter:
            out = out.rxReplace(#"\bI hope this (?:email )?finds you well\.?\s*"#, with: "")
            out = out.rxReplace(#"\bHope (?:this finds you well|you(?:'re| are) doing well)\.?\s*"#, with: "")
            out = out.rxReplace(#"\bI just wanted to\b"#, with: "I wanted to")
            out = out.rxReplace(#"\bat this point in time\b"#, with: "now")
            out = out.rxReplace(#"\bin order to\b"#, with: "to")
            out = out.rxReplace(#"\bdue to the fact that\b"#, with: "because")
            out = out.rxReplace(#"\bI would really appreciate it if you could\b"#, with: "Please")
            out = out.rxReplace(#"\bWould it be possible for you to\b"#, with: "Could you")
            out = out.rxReplace(#"\bplease let me know if you have any questions\.?"#, with: "Let me know if you have questions.")
            out = out.rxReplace(#"\b(?:really|actually|basically|very)\s+"#, with: "")
            out = out.rxReplace(#"[ \t]{2,}"#, with: " ")
            out = out.rxReplace(#"\n{3,}"#, with: "\n\n")
            return out.trimmingCharacters(in: .whitespacesAndNewlines)

        case .friendlier:
            if !out.rxMatches(#"^(hi|hey|hello|dear)\b"#) {
                out = "Hi there,\n\n" + out
            }
            out = out.rxReplace(#"(^|[.!?]\s+)Please\b"#, with: "$1Could you please")
            out = out.rxReplace(#"\bI need you to\b"#, with: "I would really appreciate it if you could")
            out = out.rxReplace(#"\bASAP\b"#, with: "when you get a chance")
            out = out.rxReplace(#"(^|[.!?]\s+)Send me\b"#, with: "$1Could you send me")
            out = out.rxReplace(#"\n{3,}"#, with: "\n\n")
            out = out.trimmingCharacters(in: .whitespacesAndNewlines)
            if !hasClosing(out) {
                out += "\n\nThanks so much!\n\(signatureName)"
            }
            return out

        case .formal:
            let contractions: [(String, String)] = [
                (#"\bI'm\b"#, "I am"), (#"\bI've\b"#, "I have"), (#"\bI'd\b"#, "I would"), (#"\bI'll\b"#, "I will"),
                (#"\byou're\b"#, "you are"), (#"\bwe're\b"#, "we are"), (#"\bthey're\b"#, "they are"),
                (#"\bdon't\b"#, "do not"), (#"\bcan't\b"#, "cannot"), (#"\bwon't\b"#, "will not"),
                (#"\bit's\b"#, "it is"), (#"\bthat's\b"#, "that is"), (#"\blet's\b"#, "let us"),
                (#"\bwe'll\b"#, "we will"), (#"\byou'll\b"#, "you will")
            ]
            for (pattern, replacement) in contractions {
                out = out.rxReplace(pattern, with: replacement)
            }
            out = out.rxReplace(#"^(?:hey|hi)\s+there\s*,"#, with: "Dear Sir or Madam,", caseInsensitive: true)
            out = out.rxReplace(#"^(?:hey|hi)\b([^,\n]*),"#, with: "Dear$1,", caseInsensitive: true)
            out = out.rxReplace(#"(^|[.!?]\s+)Could you please\b"#, with: "$1Please")
            out = out.rxReplace(#"\bI would really appreciate it if you could\b"#, with: "Please")
            out = out.rxReplace(#"\bwhen you get a chance\b"#, with: "at your earliest convenience")
            out = out.rxReplace(#"\bASAP\b"#, with: "as soon as possible")
            out = out.rxReplace(#"(?m)([.!?])\s+(Thanks so much!?|Thank you[!,]?|Thanks[!,]?|Cheers[!,]?|Best regards,?|Best,?|Kind regards,?|Warm regards,?|Sincerely,?|Regards,?)\s*$"#, with: "$1\n\n$2")
            let closingLinePattern = #"(?m)^[ \t]*(?:thanks(?:\s+so\s+much)?[!,]?|thank\s+you[!,]?|cheers[!,]?|best(?:\s+regards)?[!,]?|kind\s+regards[!,]?|warm\s+regards[!,]?|sincerely[!,]?|regards[!,]?)[ \t]*$"#
            out = out.rxReplace(closingLinePattern, with: "")
            out = out.rxReplace(#"(?m)\n+[ \t]*[A-Z][A-Za-z'’-]+(?:\s+[A-Z][A-Za-z'’-]+)?[ \t]*$"#, with: "")
            out = out.rxReplace(#"((?:^|[.!?]\s+)(?:Please|Could you please)\b[^?\n]*)\?"#, with: "$1.")
            out = out.rxReplace(#"\n{3,}"#, with: "\n\n")
            out = out.trimmingCharacters(in: .whitespacesAndNewlines)
            if !out.isEmpty {
                out += "\n\nKind regards,\n\(signatureName)"
            }
            return out
        }
    }
}
