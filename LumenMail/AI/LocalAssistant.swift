//
//  LocalAssistant.swift
//  LumenMail
//
//  The offline half of the Lumen inbox assistant. It answers questions about
//  mail with the same priorities and summaries shown across the app.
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
                detail = detail.rxReplace(#"[.\s]+$"#, with: "") + " (deadline: \(deadline))."
            }
        }
        return detail
    }

    static func entryLine(_ entry: AssistantEntry, me: Person) -> String {
        let sender = entry.thread.counterpart(me: me).name
        return "- **\(sender) — \(entry.thread.subject).** \(detailFor(entry))"
    }

    static func overviewText(_ entries: [AssistantEntry], me: Person) -> String {
        let unread = entries.filter { $0.thread.unread }.count
        let needs = sortByPriority(entries.filter { $0.analysis.needsYou })
        var lines = ["**Inbox at a glance**", "", "- \(unread) unread of \(entries.count) conversations", "- \(needs.count) waiting on you"]
        if !needs.isEmpty {
            lines.append("")
            lines.append("**Start here:**")
            for entry in needs.prefix(3) {
                lines.append(entryLine(entry, me: me))
            }
        } else {
            lines.append("")
            lines.append("Nothing urgent is waiting on you right now.")
        }
        lines.append("")
        lines.append("Ask me things like \"What needs a reply?\", \"Any deadlines this week?\", or \"What can wait?\"")
        return lines.joined(separator: "\n")
    }

    static func catchUpText(_ entries: [AssistantEntry], me: Person) -> String {
        let needs = sortByPriority(entries.filter { $0.analysis.needsYou })
        let low = entries
            .filter { !$0.analysis.needsYou }
            .sorted { $0.thread.lastActivity > $1.thread.lastActivity }
        var lines: [String] = []

        if needs.isEmpty {
            lines.append("**You are all caught up.** Nothing in your inbox is waiting on a reply right now.")
        } else {
            let noun = needs.count == 1 ? "conversation" : "conversations"
            let verb = needs.count == 1 ? "needs" : "need"
            lines.append("**\(needs.count) \(noun) \(verb) you today.**")
            lines.append("")
            for entry in needs.prefix(4) {
                lines.append(entryLine(entry, me: me))
            }
        }

        if !low.isEmpty {
            lines.append("")
            let names = low.prefix(4).map { "\($0.thread.counterpart(me: me).name) — \($0.thread.subject)" }.joined(separator: " · ")
            lines.append("**Can wait:** \(names).")
        }
        return lines.joined(separator: "\n")
    }

    static func replyText(_ entries: [AssistantEntry], me: Person) -> String {
        let waiting = sortByPriority(entries.filter { $0.analysis.needsReply })
        if waiting.isEmpty {
            return "**Nothing is waiting on a reply.** You have cleared everything that needs an answer."
        }
        var lines = ["**\(waiting.count) email\(waiting.count == 1 ? " is" : "s are") waiting on a reply from you.**", ""]
        for entry in waiting.prefix(5) {
            lines.append(entryLine(entry, me: me))
        }
        lines.append("")
        lines.append("Open any thread to send one of its suggested replies in a couple of taps.")
        return lines.joined(separator: "\n")
    }

    static func deadlineText(_ entries: [AssistantEntry], me: Person) -> String {
        let withDeadlines = sortByPriority(entries.filter { $0.analysis.deadline != nil || $0.analysis.priority == .high })
        if withDeadlines.isEmpty {
            return "**No hard deadlines jumped out.** Nothing in your inbox is marked urgent right now."
        }
        var lines = ["**\(withDeadlines.count) time-sensitive email\(withDeadlines.count == 1 ? "" : "s") need attention.**", ""]
        for entry in withDeadlines.prefix(5) {
            lines.append(entryLine(entry, me: me))
        }
        return lines.joined(separator: "\n")
    }

    static func lowPriorityText(_ entries: [AssistantEntry], me: Person) -> String {
        let low = entries
            .filter { !$0.analysis.needsYou }
            .sorted { $0.thread.lastActivity > $1.thread.lastActivity }
        if low.isEmpty {
            return "**Nothing is sitting in the background.** Every inbox conversation currently needs you."
        }
        var lines = ["**\(low.count) email\(low.count == 1 ? "" : "s") can wait.**", ""]
        for entry in low.prefix(6) {
            lines.append("- **\(entry.thread.counterpart(me: me).name) — \(entry.thread.subject).** \(entry.analysis.summary)")
        }
        lines.append("")
        lines.append("These are mostly updates and newsletters, so it is safe to read them later or archive them.")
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
        let cleaned = question.rxReplace(#"\s+"#, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = ["**Here is what I found for \"\(cleaned)\":**", ""]
        for match in matches.prefix(3) {
            let entry = match.entry
            lines.append("- **\(entry.thread.counterpart(me: me).name) — \(entry.thread.subject).** \(entry.analysis.summary)")
        }
        return lines.joined(separator: "\n")
    }

    static func askLocally(_ question: String, threads: [EmailThread], me: Person) -> String {
        let query = question.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = inboxEntries(threads, me: me)
        if entries.isEmpty {
            return "Your inbox is empty right now. When new mail arrives, I can summarize it and flag what matters."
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
