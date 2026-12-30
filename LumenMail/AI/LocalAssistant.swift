//
//  LocalAssistant.swift
//  LumenMail
//
//  The offline half of the Lumen inbox assistant. Answers stay short: start
//  with one thing, then a little more if it helps.
//

import Foundation

struct AssistantEntry {
    let thread: EmailThread
    let analysis: ThreadAnalysis
}

enum LocalAssistant {
    static func inboxEntries(_ threads: [EmailThread], me: Person) -> [AssistantEntry] {
        threads
            .filter { $0.folder == .inbox }
            .map { AssistantEntry(thread: $0, analysis: Analyzer.analyzeThread($0, me: me)) }
            .sorted { $0.thread.lastActivity > $1.thread.lastActivity }
    }

    static func sortByPriority(_ entries: [AssistantEntry]) -> [AssistantEntry] {
        entries.sorted { first, second in
            if first.analysis.priority.rank != second.analysis.priority.rank {
                return first.analysis.priority.rank < second.analysis.priority.rank
            }
            if first.analysis.score != second.analysis.score {
                return first.analysis.score > second.analysis.score
            }
            return first.thread.lastActivity > second.thread.lastActivity
        }
    }

    static func detailFor(_ entry: AssistantEntry) -> String {
        let analysis = entry.analysis
        var detail = analysis.actionItems.first ?? analysis.summary
        if let deadline = analysis.deadline {
            let bareDeadline = deadline.rxReplace(#"^by\s+"#, with: "")
            if !detail.lowercased().contains(bareDeadline.lowercased()) {
                detail = detail.rxReplace(#"[.\s]+$"#, with: "") + " (by \(bareDeadline))."
            }
        }
        return MailText.trimTo(detail, max: 120)
    }

    static func entryLine(_ entry: AssistantEntry, me: Person) -> String {
        let sender = entry.thread.counterpart(me: me).name
        return "- **\(sender) — \(entry.thread.subject).** \(detailFor(entry))"
    }

    static func overviewText(_ entries: [AssistantEntry], me: Person) -> String {
        let unread = entries.filter { $0.thread.unread }.count
        let needs = entries.filter { $0.analysis.needsYou }.count
        let canWait = max(0, entries.count - needs)
        return [
            "**Inbox at a glance**",
            "",
            "- \(unread) unread",
            "- \(needs) \(needs == 1 ? "needs" : "need") a reply",
            "- \(canWait) can wait",
            "",
            "Ask \"What needs a reply?\" for a short list."
        ].joined(separator: "\n")
    }

    static func catchUpText(_ entries: [AssistantEntry], me: Person) -> String {
        let needs = sortByPriority(entries.filter { $0.analysis.needsYou })
        let low = entries
            .filter { !$0.analysis.needsYou }
            .sorted { $0.thread.lastActivity > $1.thread.lastActivity }
        var lines: [String] = []

        if needs.isEmpty {
            lines.append("**You're all caught up.** Nothing needs a reply.")
        } else {
            lines.append("**Start with one:**")
            lines.append(entryLine(needs[0], me: me))
            let rest = Array(needs.dropFirst())
            if !rest.isEmpty {
                lines.append("")
                lines.append("**Then:**")
                for entry in rest.prefix(2) {
                    lines.append(entryLine(entry, me: me))
                }
                if rest.count > 2 {
                    lines.append("")
                    lines.append("+ \(rest.count - 2) more need a reply.")
                }
            }
        }

        if !low.isEmpty {
            let names = low.prefix(3).map { "\($0.thread.counterpart(me: me).name) — \($0.thread.subject)" }.joined(separator: " · ")
            lines.append("")
            lines.append("**Can wait:** \(names).")
        }
        return lines.joined(separator: "\n")
    }

    static func replyText(_ entries: [AssistantEntry], me: Person) -> String {
        let waiting = sortByPriority(entries.filter { $0.analysis.needsReply })
        if waiting.isEmpty {
            return "**Nothing needs a reply.** You're all clear."
        }
        let phrase = waiting.count == 1 ? "1 email needs a reply." : "\(waiting.count) emails need a reply."
        var lines = ["**\(phrase)**", ""]
        for entry in waiting.prefix(3) {
            lines.append(entryLine(entry, me: me))
        }
        if waiting.count > 3 {
            lines.append("")
            lines.append("+ \(waiting.count - 3) more.")
        }
        lines.append("")
        lines.append("Open one to send a quick reply.")
        return lines.joined(separator: "\n")
    }

    static func deadlineText(_ entries: [AssistantEntry], me: Person) -> String {
        let withDeadlines = sortByPriority(entries.filter { $0.analysis.deadline != nil || $0.analysis.priority == .high })
        if withDeadlines.isEmpty {
            return "**No deadlines.** Nothing urgent stands out."
        }
        let phrase = withDeadlines.count == 1 ? "1 time-sensitive email." : "\(withDeadlines.count) time-sensitive emails."
        var lines = ["**\(phrase)**", ""]
        for entry in withDeadlines.prefix(3) {
            lines.append(entryLine(entry, me: me))
        }
        if withDeadlines.count > 3 {
            lines.append("")
            lines.append("+ \(withDeadlines.count - 3) more.")
        }
        return lines.joined(separator: "\n")
    }

    static func lowPriorityText(_ entries: [AssistantEntry], me: Person) -> String {
        let low = entries
            .filter { !$0.analysis.needsYou }
            .sorted { $0.thread.lastActivity > $1.thread.lastActivity }
        if low.isEmpty {
            return "**Nothing can wait.** Everything here needs a reply."
        }
        var lines = ["**\(low.count) can wait.** You can read these later.", ""]
        for entry in low.prefix(4) {
            lines.append("- **\(entry.thread.counterpart(me: me).name) — \(entry.thread.subject).**")
        }
        if low.count > 4 {
            lines.append("")
            lines.append("+ \(low.count - 4) more.")
        }
        return lines.joined(separator: "\n")
    }

    static func searchText(_ question: String, entries: [AssistantEntry], me: Person) -> String? {
        let tokens = question.lowercased()
            .rxReplace(#"[^a-z0-9@.\s]"#, with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { $0.count > 2 && !Analyzer.stopwords.contains($0) }
        if tokens.isEmpty { return nil }

        var matches: [(entry: AssistantEntry, score: Int)] = []
        for entry in entries {
            let latest = entry.thread.latestMessage
            let subject = entry.thread.subject.lowercased()
            let sender = (entry.thread.counterpart(me: me).name + " " + entry.thread.counterpart(me: me).email).lowercased()
            let body = latest.body.lowercased()
            var score = 0
            for token in tokens {
                if subject.contains(token) { score += 5 }
                if sender.contains(token) { score += 4 }
                if body.contains(token) { score += 1 }
            }
            if score > 0 { matches.append((entry, score)) }
        }
        if matches.isEmpty { return nil }

        matches.sort { $0.score > $1.score }
        var lines = ["**Closest matches:**", ""]
        for match in matches.prefix(2) {
            let entry = match.entry
            lines.append("- **\(entry.thread.counterpart(me: me).name) — \(entry.thread.subject).** \(MailText.trimTo(entry.analysis.summary, max: 90))")
        }
        return lines.joined(separator: "\n")
    }

    static func askLocally(_ question: String, threads: [EmailThread], me: Person) -> String {
        let query = question.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = inboxEntries(threads, me: me)
        if entries.isEmpty {
            return "Your inbox is empty. New mail will show up here."
        }

        if query.rxMatches(#"\b(reply|replies|respond|response|follow up|follow-up|waiting on me)\b"#) && !query.rxMatches(#"catch me up"#) {
            return replyText(entries, me: me)
        }
        if query.rxMatches(#"\b(deadline|deadlines|due|overdue|time-sensitive|time sensitive)\b"#) {
            return deadlineText(entries, me: me)
        }
        if query.rxMatches(#"\b(ignore|can wait|low priority|newsletter|newsletters|fyi|skip|archive)\b"#) {
            return lowPriorityText(entries, me: me)
        }
        if query.rxMatches(#"\b(catch me up|catch up|brief me|briefing|my inbox|my day|what needs my attention|needs my attention|what(?:'s| is) important|overview|triage|priorit)"#) {
            return catchUpText(entries, me: me)
        }
        if let found = searchText(query, entries: entries, me: me) {
            return found
        }
        if query.rxMatches(#"\b(summar|tell me about|what did|what happened|what about)\b"#) {
            return catchUpText(entries, me: me)
        }
        return overviewText(entries, me: me)
    }
}
