//
//  AIEngine.swift
//  LumenMail
//
//  Where every AI request goes. Best free model first:
//    1. your own Cloudflare Worker (Workers AI, no key in the app),
//    2. Apple's free on-device model (Foundation Models, Apple Intelligence),
//    3. the built-in on-device rules, so nothing ever stops working.
//

import Foundation

struct AIProviderSettings: Sendable {
    var baseURL: String
    var model: String

    var isConfigured: Bool {
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBase.isEmpty, !trimmedModel.isEmpty,
              let url = URL(string: trimmedBase),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }
}

struct AssistantReply: Sendable {
    let text: String
    let warning: String?
    let model: String?
}

struct DraftResult: Sendable {
    let text: String
    let warning: String?
}

struct MeaningResult: Sendable {
    let text: String
    let warning: String?
    let source: AnalysisSource
}

struct ConversationTurn: Sendable {
    let role: String
    let content: String

    init(role: String, content: String) {
        self.role = role
        self.content = content
    }
}

struct AIProviderError: LocalizedError, Sendable {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}

private struct ChatMessagePayload: Encodable {
    let role: String
    let content: String
}

private struct ChatRequest: Encodable {
    let model: String
    let messages: [ChatMessagePayload]
}

private struct ModelResponse {
    let text: String
    let source: AnalysisSource
    let model: String?
}

enum AIEngine {
    static let baseURLKey = "ai.cloudURL"
    static let modelKey = "ai.model"
    static let useCloudKey = "ai.useCloud"

    /// The Lumen Cloud Worker deployed on Cloudflare, used out of the box. A different URL can be set in Settings.
    static let defaultCloudURL = "https://lumen-mail-ai.andrewcalabrese86.workers.dev/v1"

    /// Gemma 4 26B on Workers AI: the strongest free model there that still leaves plenty of the daily 10,000 free
    /// Neurons for a full day of email.
    static let defaultModel = "@cf/google/gemma-4-26b-a4b-it"

    // MARK: - Configuration

    static var isCloudEnabled: Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: useCloudKey) == nil { return true }
        return defaults.bool(forKey: useCloudKey)
    }

    static func cloudURL() -> String {
        let stored = UserDefaults.standard.string(forKey: baseURLKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return stored.isEmpty ? defaultCloudURL : stored
    }

    static func model() -> String {
        let stored = UserDefaults.standard.string(forKey: modelKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return stored.isEmpty ? defaultModel : stored
    }

    static func setCloudURL(_ value: String) {
        set(value, forKey: baseURLKey)
    }

    static func setModel(_ value: String) {
        set(value, forKey: modelKey)
    }

    private static func set(_ value: String, forKey key: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(trimmed, forKey: key)
        }
    }

    static var hasBackend: Bool {
        let urlString = cloudURL()
        guard !urlString.isEmpty,
              let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    static var hasCloudAccess: Bool {
        hasBackend && isCloudEnabled
    }

    static var isOnDeviceModelAvailable: Bool {
        OnDeviceModel.isAvailable
    }

    static var hasAnyModel: Bool {
        hasCloudAccess || isOnDeviceModelAvailable
    }

    static var engineKey: String {
        if hasCloudAccess { return "cloud" }
        if isOnDeviceModelAvailable { return "device" }
        return "basic"
    }

    static var engineLabel: String {
        if hasCloudAccess { return "Lumen Cloud" }
        if isOnDeviceModelAvailable { return "Apple Intelligence" }
        return "Basic on-device"
    }

    static var engineNote: String {
        if hasCloudAccess { return "Using Lumen Cloud. Falls back on-device if needed." }
        if isOnDeviceModelAvailable { return "Using Apple Intelligence on this iPhone. Works offline." }
        return "Using the built-in on-device tools. Works offline."
    }

    static func currentSettings() -> AIProviderSettings {
        AIProviderSettings(baseURL: cloudURL(), model: model())
    }

    static func resetCloudSettings() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: baseURLKey)
        defaults.removeObject(forKey: modelKey)
        defaults.set(true, forKey: useCloudKey)
    }

    private static func userMessage(_ error: Error) -> String {
        if let providerError = error as? AIProviderError { return providerError.message }
        return error.localizedDescription
    }

    // MARK: - Choosing a model

    /// Runs the best available free model: Lumen Cloud first, then Apple Intelligence on the iPhone.
    private static func complete(
        system: String,
        user: String,
        history: [ConversationTurn] = [],
        compact: (system: String, user: String)? = nil,
        settings: AIProviderSettings,
        maxTokens: Int
    ) async throws -> ModelResponse {
        var lastError: Error?

        if settings.isConfigured {
            do {
                var messages = [ChatMessagePayload(role: "system", content: system)]
                for turn in history.suffix(14) {
                    let role = turn.role == "assistant" ? "assistant" : "user"
                    let content = turn.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !content.isEmpty {
                        messages.append(ChatMessagePayload(role: role, content: String(content.prefix(2500))))
                    }
                }
                messages.append(ChatMessagePayload(role: "user", content: user))
                let text = try await callProvider(settings: settings, messages: messages)
                return ModelResponse(text: text, source: .model, model: settings.model)
            } catch {
                lastError = error
            }
        }

        if OnDeviceModel.isAvailable {
            do {
                let prompt = compact ?? (system: system, user: user)
                let text = try await OnDeviceModel.complete(
                    system: prompt.system,
                    user: prompt.user,
                    maxTokens: maxTokens
                )
                return ModelResponse(text: text, source: .deviceModel, model: nil)
            } catch {
                if lastError == nil { lastError = error }
            }
        }

        throw lastError ?? AIProviderError("No AI model is available right now.")
    }

    // MARK: - Cloud transport

    private static func callProvider(settings: AIProviderSettings, messages: [ChatMessagePayload]) async throws -> String {
        let base = settings.baseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .rxReplace(#"/+$"#, with: "")
        let endpoint = base.hasSuffix("/chat/completions") ? base : base + "/chat/completions"
        guard let url = URL(string: endpoint) else {
            throw AIProviderError("The cloud backend address is not a valid URL.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try JSONEncoder().encode(ChatRequest(model: settings.model, messages: messages))
        } catch {
            throw AIProviderError("Could not prepare the AI request.")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            if error.code == .timedOut {
                throw AIProviderError("The cloud backend took too long to respond.")
            }
            throw AIProviderError("Could not reach your Cloudflare backend. Check the connection and the backend URL in Settings.")
        } catch {
            throw AIProviderError("Could not reach your Cloudflare backend. Check the connection and the backend URL in Settings.")
        }

        guard let http = response as? HTTPURLResponse else {
            throw AIProviderError("The cloud backend returned an unexpected response.")
        }

        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]

        if !(200...299).contains(http.statusCode) {
            var providerMessage = ""
            if let json {
                if let nested = json["error"] as? [String: Any], let message = nested["message"] as? String {
                    providerMessage = message
                } else if let message = json["message"] as? String {
                    providerMessage = message
                }
            }
            switch http.statusCode {
            case 401, 403:
                throw AIProviderError("The cloud backend rejected the request.")
            case 402:
                throw AIProviderError("The cloud AI backend has no remaining free allocation right now.")
            case 429:
                throw AIProviderError("The cloud AI backend is rate-limiting requests. Try again shortly.")
            case 404:
                if providerMessage.isEmpty {
                    throw AIProviderError("The cloud backend endpoint was not found. Check the URL in Settings.")
                }
                throw AIProviderError("Cloud backend error: \(MailText.trimTo(providerMessage, max: 140))")
            default:
                if providerMessage.isEmpty {
                    throw AIProviderError("Cloud backend error (\(http.statusCode)).")
                }
                throw AIProviderError("Cloud backend error: \(MailText.trimTo(providerMessage, max: 140))")
            }
        }

        if let json,
           let choices = json["choices"] as? [[String: Any]],
           let message = choices.first?["message"] as? [String: Any] {
            if let content = message["content"] as? String {
                let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if let parts = message["content"] as? [[String: Any]] {
                let joined = parts.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                if !joined.isEmpty { return joined }
            }
        }
        throw AIProviderError("The cloud backend returned an empty response.")
    }

    private static func parseJSONObject(_ text: String) throws -> [String: Any] {
        var source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        source = source.rxReplace(#"^```(?:json)?\s*"#, with: "")
        source = source.rxReplace(#"\s*```$"#, with: "")
        if let data = source.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        if let start = source.firstIndex(of: "{"), let end = source.lastIndex(of: "}"), start < end {
            let slice = String(source[start...end])
            if let data = slice.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return object
            }
        }
        throw AIProviderError("The AI returned an unexpected format.")
    }

    // MARK: - Thread analysis

    private static let enrichSystem = [
        "You are Lumen, a calm email assistant for people with ADHD and autism.",
        "Analyze the latest message in the thread for the mailbox owner.",
        "Return ONLY a valid JSON object, with no markdown fences, using exactly these keys:",
        "{\"summary\": string (2 to 4 complete sentences in plain text, up to 90 words, keeping the key details: who is asking, what they want, dates, times, amounts, names, and deadlines; do not compress it to one sentence), \"actionItems\": string[] (max 3 short imperative tasks, empty if none), \"needsReply\": boolean, \"priority\": \"high\"|\"medium\"|\"low\", \"category\": \"action\"|\"meeting\"|\"fyi\"|\"newsletter\", \"deadline\": string|null (short, e.g. \"by Friday\" or null), \"smartReplies\": [{\"label\": string, \"text\": string}]}",
        "smartReplies must contain 3 ready-to-send replies in the voice of the mailbox owner, each short and plain with a brief greeting and sign-off, or an empty array when the message is a newsletter, FYI, or sent by the owner.",
        "Use calm, literal, plain language. No pressure, no guilt, no exclamation marks. Be specific and grounded only in the email. Never invent facts, dates or commitments. If the email says no action is needed but still asks for something, surface the real ask."
    ].joined(separator: "\n")

    static func enrichThread(_ thread: EmailThread, me: Person, settings: AIProviderSettings) async -> ThreadAnalysis {
        let local = Analyzer.analyzeThread(thread, me: me)
        guard settings.isConfigured || OnDeviceModel.isAvailable else { return local }
        do {
            let cloudContext = buildThreadContext(thread: thread, me: me, compact: false)
            let deviceContext = buildThreadContext(thread: thread, me: me, compact: true)
            let reply = try await complete(
                system: enrichSystem,
                user: cloudContext,
                compact: (enrichSystem, deviceContext),
                settings: settings,
                maxTokens: 800
            )
            let raw = try parseJSONObject(reply.text)
            return normalizeEnrichment(
                raw,
                local: local,
                thread: thread,
                me: me,
                source: reply.source,
                model: reply.model
            )
        } catch {
            var fallback = local
            fallback.warning = userMessage(error) + " Showing the simple summary instead."
            return fallback
        }
    }

    private static func normalizeEnrichment(
        _ raw: [String: Any],
        local: ThreadAnalysis,
        thread: EmailThread,
        me: Person,
        source: AnalysisSource,
        model: String?
    ) -> ThreadAnalysis {
        let message = Analyzer.latestMessage(thread)
        let fromMe = Analyzer.isFromMe(message, me: me)

        let priority = (raw["priority"] as? String).flatMap(MailPriority.init(rawValue:)) ?? local.priority
        var category = (raw["category"] as? String).flatMap(MailCategory.init(rawValue:)) ?? local.category
        if fromMe { category = .fyi }

        var needsReply = (raw["needsReply"] as? Bool) ?? local.needsReply
        if !fromMe && (category == .action || category == .meeting) { needsReply = true }
        if category == .newsletter || fromMe { needsReply = false }

        let rawSummary = (raw["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let summary = rawSummary.isEmpty ? local.summary : rawSummary

        var actionItems = local.actionItems
        if let rawItems = raw["actionItems"] as? [Any] {
            let parsed: [String] = rawItems.compactMap { item in
                if let text = item as? String {
                    let trimmed = MailText.trimTo(text, max: 140)
                    return trimmed.isEmpty ? nil : trimmed
                }
                if let dictionary = item as? [String: Any] {
                    let value = (dictionary["text"] as? String)
                        ?? (dictionary["title"] as? String)
                        ?? (dictionary["task"] as? String)
                        ?? ""
                    let trimmed = MailText.trimTo(value, max: 140)
                    return trimmed.isEmpty ? nil : trimmed
                }
                return nil
            }
            actionItems = Array(parsed.prefix(4))
        }

        var deadline = local.deadline
        if raw.keys.contains("deadline") {
            if raw["deadline"] is NSNull {
                deadline = nil
            } else if let rawDeadline = raw["deadline"] as? String {
                let trimmed = MailText.trimTo(rawDeadline, max: 60)
                deadline = trimmed.isEmpty ? nil : trimmed
            }
        }

        var smartReplies = local.smartReplies
        if fromMe || category == .newsletter {
            smartReplies = []
        } else if let rawReplies = raw["smartReplies"] as? [Any] {
            smartReplies = normalizeReplies(rawReplies, fallback: local.smartReplies)
        }

        return ThreadAnalysis(
            priority: priority,
            score: local.score,
            category: category,
            needsReply: needsReply,
            needsYou: !fromMe && needsReply && category != .newsletter,
            summary: MailText.trimTo(summary, max: 700),
            actionItems: actionItems,
            deadline: deadline,
            smartReplies: smartReplies,
            source: source,
            model: model,
            warning: nil
        )
    }

    private static func normalizeReplies(_ raw: [Any], fallback: [SmartReply]) -> [SmartReply] {
        var out: [SmartReply] = []
        for item in raw {
            if let text = item as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    out.append(SmartReply(label: "Suggested reply", text: String(trimmed.prefix(1600))))
                }
                continue
            }
            if let dictionary = item as? [String: Any] {
                let text = ((dictionary["text"] as? String)
                    ?? (dictionary["body"] as? String)
                    ?? (dictionary["reply"] as? String)
                    ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty { continue }
                let rawLabel = ((dictionary["label"] as? String)
                    ?? (dictionary["title"] as? String)
                    ?? (dictionary["intent"] as? String)
                    ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let label = rawLabel.isEmpty ? "Suggested reply" : MailText.trimTo(rawLabel, max: 28)
                out.append(SmartReply(label: label, text: String(text.prefix(1600))))
            }
        }
        return out.isEmpty ? fallback : Array(out.prefix(3))
    }

    // MARK: - What does this email mean?

    private static let explainSystem = [
        "You are Lumen, a calm email assistant for people with ADHD and autism.",
        "Explain what the latest email in this thread likely means.",
        "Write exactly 2 or 3 short, literal sentences in plain language, 60 words or fewer in total. No markdown, no bullets, no labels.",
        "First sentence: what the sender most likely wants and how the tone reads (for example direct, friendly, firm, urgent, or informational).",
        "Second sentence: any indirect request or social cue (for example gentle wording that still asks for an answer). If there is none, write \"No hidden request.\"",
        "Last sentence: say clearly whether a reply is expected. Use \"A reply is expected.\" (with a short deadline if the email gives one) or \"No reply is needed.\"",
        "Use cautious wording such as \"reads as\" or \"likely\". Ground every sentence only in the email. Never invent facts, dates or commitments. Never diagnose, label or judge the sender or the reader."
    ].joined(separator: "\n")

    static func explainEmail(
        thread: EmailThread,
        me: Person,
        settings: AIProviderSettings
    ) async -> MeaningResult {
        let analysis = Analyzer.analyzeThread(thread, me: me)
        let localText = MeaningRules.explain(thread: thread, me: me, analysis: analysis)
        guard settings.isConfigured || OnDeviceModel.isAvailable else {
            return MeaningResult(text: localText, warning: nil, source: .local)
        }

        do {
            let cloudContext = buildThreadContext(thread: thread, me: me, compact: false)
            let deviceContext = buildThreadContext(thread: thread, me: me, compact: true)
            let reply = try await complete(
                system: explainSystem,
                user: cloudContext,
                compact: (explainSystem, deviceContext),
                settings: settings,
                maxTokens: 220
            )
            var text = cleanMeaning(reply.text)
            guard !text.isEmpty else {
                throw AIProviderError("The AI returned an empty explanation.")
            }

            let lower = text.lowercased()
            let namesReply = lower.contains("reply is expected")
                || lower.contains("no reply is needed")
                || lower.contains("no reply needed")
                || lower.contains("reply is not needed")
            if !namesReply {
                text += " " + MeaningRules.replyExpectationSentence(analysis: analysis)
            }
            return MeaningResult(text: text, warning: nil, source: reply.source)
        } catch {
            return MeaningResult(
                text: localText,
                warning: userMessage(error) + " Showing a careful on-device reading instead.",
                source: .local
            )
        }
    }

    private static func cleanMeaning(_ text: String) -> String {
        var cleaned = text
            .rxReplace(#"(?m)^\s*[-*•]\s+"#, with: "")
            .rxReplace(#"(?m)^\s*#+\s*"#, with: "")
        cleaned = cleaned.rxReplace(#"\s+"#, with: " ")
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " \"\n\t"))
        return String(cleaned.prefix(600))
    }

    // MARK: - Drafting

    private static func defaultReply(thread: EmailThread, me: Person) -> String {
        let recipientName = Analyzer.firstNameOf(thread.latestMessage, me: me)
        return "Hi \(recipientName),\n\nThanks for your email. I have got it and will get back to you shortly.\n\nBest,\n\(me.firstName)"
    }

    static func generateReply(
        thread: EmailThread,
        me: Person,
        settings: AIProviderSettings,
        notes: String? = nil
    ) async -> DraftResult {
        let localAnalysis = Analyzer.analyzeThread(thread, me: me)
        let localText = localAnalysis.smartReplies.first?.text ?? defaultReply(thread: thread, me: me)
        guard settings.isConfigured || OnDeviceModel.isAvailable else {
            return DraftResult(text: localText, warning: nil)
        }

        let system = "You write email replies on behalf of \(me.name) <\(me.email)>. Write a short, calm, ready-to-send reply to the latest message in the thread. Use plain language, at most 80 words, with one clear next step if needed. Be warm, literal and grounded only in the thread. Include a brief greeting and sign-off. Return only the reply body, with no subject line and no markdown."
        let trimmedNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let notesLine = trimmedNotes.isEmpty
            ? ""
            : "\n\nRough notes from the mailbox owner to weave into the reply (do not copy them verbatim):\n"
        let user = buildThreadContext(thread: thread, me: me, compact: false) + notesLine + String(trimmedNotes.prefix(1500))
        let compactUser = buildThreadContext(thread: thread, me: me, compact: true) + notesLine + String(trimmedNotes.prefix(600))

        do {
            let reply = try await complete(
                system: system,
                user: user,
                compact: (system, compactUser),
                settings: settings,
                maxTokens: 280
            )
            return DraftResult(text: reply.text, warning: nil)
        } catch {
            return DraftResult(
                text: localText,
                warning: userMessage(error) + " Using a simple draft instead."
            )
        }
    }

    private static func simpleDraft(recipients: [Person], subject: String, notes: String?, me: Person) -> String {
        let greetingName = recipients.first.map { $0.firstName.isEmpty ? "there" : $0.firstName } ?? "there"
        let cleanNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cleanSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = ["Hi \(greetingName),", ""]
        if !cleanNotes.isEmpty {
            lines.append(cleanNotes)
        } else if !cleanSubject.isEmpty {
            let lowered = cleanSubject.prefix(1).lowercased() + String(cleanSubject.dropFirst())
            lines.append("I wanted to reach out about \(lowered).")
        } else {
            lines.append("I wanted to reach out and connect with you.")
        }
        lines.append("")
        lines.append("Best,")
        lines.append(me.firstName)
        return lines.joined(separator: "\n")
    }

    private static func localDraftText(
        recipients: [Person],
        subject: String,
        notes: String?,
        me: Person
    ) -> (text: String, usedExistingDraft: Bool) {
        let clean = notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !clean.isEmpty && clean.rxMatches(#"^(hi|hey|hello|dear)\b"#) {
            let polished = Analyzer.localRewrite(clean, tone: .formal, signatureName: me.firstName)
            return (polished.isEmpty ? clean : polished, true)
        }
        return (simpleDraft(recipients: recipients, subject: subject, notes: clean.isEmpty ? nil : clean, me: me), false)
    }

    static func draftNewMessage(
        recipients: [Person],
        subject: String,
        notes: String?,
        me: Person,
        settings: AIProviderSettings
    ) async -> DraftResult {
        let local = localDraftText(recipients: recipients, subject: subject, notes: notes, me: me)
        let localText = local.text
        guard settings.isConfigured || OnDeviceModel.isAvailable else {
            return DraftResult(text: localText, warning: nil)
        }

        let cleanNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let recipientLine = recipients.map { "\($0.name) <\($0.email)>" }.joined(separator: ", ")
        let recipientText = recipientLine.isEmpty ? "not specified" : recipientLine
        let subjectText = subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "not specified" : subject

        func draftPrompt(notesLimit: Int) -> String {
            let notesLine: String
            if cleanNotes.isEmpty {
                notesLine = "Rough notes from the mailbox owner: none — write a short, natural message that fits the subject."
            } else if cleanNotes.rxMatches(#"^(hi|hey|hello|dear)\b"#) {
                notesLine = "Current draft from the mailbox owner (revise and polish it, keeping their intent, facts and commitments):\n\(String(cleanNotes.prefix(notesLimit)))"
            } else {
                notesLine = "Rough notes from the mailbox owner:\n\(String(cleanNotes.prefix(notesLimit)))"
            }
            return [
                "Recipients: \(recipientText)",
                "Subject: \(subjectText)",
                notesLine
            ].joined(separator: "\n")
        }

        let system = "You write emails on behalf of \(me.name) <\(me.email)>. Write a short, calm, ready-to-send email body from the mailbox owner to the recipients. Follow the subject and the owner's rough notes or current draft when they are given. Use plain, literal language, at most 100 words, with a brief greeting and sign-off. Return only the email body, no subject line and no markdown."

        do {
            let reply = try await complete(
                system: system,
                user: draftPrompt(notesLimit: 2500),
                compact: (system, draftPrompt(notesLimit: 800)),
                settings: settings,
                maxTokens: 280
            )
            return DraftResult(text: reply.text, warning: nil)
        } catch {
            let fallbackNote = local.usedExistingDraft
                ? " Kept your draft with a simple polish."
                : " Using a simple draft instead."
            return DraftResult(
                text: localText,
                warning: userMessage(error) + fallbackNote
            )
        }
    }

    static func rewriteText(
        text: String,
        tone: RewriteTone,
        me: Person,
        settings: AIProviderSettings
    ) async -> DraftResult {
        let localText = Analyzer.localRewrite(text, tone: tone, signatureName: me.firstName)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (settings.isConfigured || OnDeviceModel.isAvailable), !trimmed.isEmpty else {
            return DraftResult(text: localText, warning: nil)
        }

        let toneGuidance: [RewriteTone: String] = [
            .shorter: "shorter and more direct while keeping every fact, name, number and commitment",
            .friendlier: "warmer and friendlier while staying professional and keeping every fact and commitment",
            .formal: "more formal and polished while keeping every fact and commitment"
        ]
        let system = "You rewrite email drafts on behalf of \(me.name). Rewrite the email to be \(toneGuidance[tone] ?? "clearer and more polished"). Use plain, calm language. Return only the rewritten email body, no commentary, no markdown and no subject line."

        do {
            let result = try await complete(
                system: system,
                user: trimmed,
                compact: (system, String(trimmed.prefix(1800))),
                settings: settings,
                maxTokens: 280
            )
            return DraftResult(text: result.text, warning: nil)
        } catch {
            return DraftResult(
                text: localText,
                warning: userMessage(error) + " Using a simple rewrite instead."
            )
        }
    }

    // MARK: - Inbox assistant

    private static let askSystem = [
        "You are Lumen, a calm email assistant for people with ADHD and autism.",
        "You are having an ongoing conversation with the mailbox owner. Use the earlier messages to understand follow-ups such as \"the first one\", \"tell me more\", or \"what should I say?\".",
        "Answer using only the inbox context and earlier messages. Use plain, literal language and lead with the most important point. Keep it short: at most 3 short bullets or 2 short paragraphs.",
        "Refer to senders and subjects by name. Bold the key phrase at the start of each bullet when listing emails.",
        "If asked to catch up, name one thing to start with, then at most 2 more, then what can wait.",
        "If asked about one email, stay on that email and do not repeat the whole list.",
        "If asked what to say or for a reply, write a short, calm, ready-to-send reply in the mailbox owner's voice, with a greeting and sign-off.",
        "If asked to find something, list at most 2 closest matches with a one-line reason.",
        "Avoid pressure, guilt or urgency unless the email is truly urgent. Never invent emails, facts, dates or commitments. If the context does not contain the answer, say so plainly."
    ].joined(separator: "\n")

    static func askInbox(
        question: String,
        threads: [EmailThread],
        me: Person,
        settings: AIProviderSettings,
        history: [ConversationTurn] = []
    ) async -> AssistantReply {
        let local = LocalAssistant.askConversationally(question, threads: threads, me: me, history: history)
        guard settings.isConfigured || OnDeviceModel.isAvailable else {
            return AssistantReply(text: local, warning: nil, model: nil)
        }

        let safeHistory = Array(history.suffix(10))
        let cloudSystem = askSystem + "\n\n" + buildInboxContext(threads: threads, me: me, compact: false)
        let deviceSystem = askSystem + "\n\n" + buildInboxContext(threads: threads, me: me, compact: true)
        let deviceUser = conversationPrompt(question: question, history: safeHistory)

        do {
            let reply = try await complete(
                system: cloudSystem,
                user: question,
                history: safeHistory,
                compact: (deviceSystem, deviceUser),
                settings: settings,
                maxTokens: 420
            )
            let normalized = reply.text.rxReplace(#"(?m)^\s*[*•]\s+"#, with: "- ")
            return AssistantReply(text: normalized, warning: nil, model: reply.model)
        } catch {
            return AssistantReply(
                text: local,
                warning: userMessage(error) + " Showing the simple on-device answer instead.",
                model: nil
            )
        }
    }

    private static func conversationPrompt(question: String, history: [ConversationTurn]) -> String {
        let recent = history.suffix(4).map { turn -> String in
            let speaker = turn.role == "assistant" ? "Lumen" : "Mailbox owner"
            return "\(speaker): \(String(turn.content.prefix(260)))"
        }
        guard !recent.isEmpty else { return "New question: \(question)" }
        return "Earlier conversation:\n" + recent.joined(separator: "\n") + "\n\nNew question: \(question)"
    }

    // MARK: - Context builders

    private static func buildThreadContext(thread: EmailThread, me: Person, compact: Bool) -> String {
        let all = thread.messages
        let latest = Analyzer.latestMessage(thread)
        let earlierLimit = compact ? 280 : 900
        let bodyLimit = compact ? 2200 : 5000
        let earlier = all.dropLast().map { message in
            "From: \(message.from.name) <\(message.from.email)>\n" + String(message.body.prefix(earlierLimit))
        }.joined(separator: "\n\n---\n\n")
        let recipients = latest.to.map { "\($0.name) <\($0.email)>" }.joined(separator: ", ")
        let attachments = latest.attachments.map(\.name).joined(separator: ", ")

        var lines = [
            "Mailbox owner: \(me.name) <\(me.email)>",
            "Folder: \(thread.folder.rawValue)",
            "Subject: \(thread.subject)"
        ]
        if !earlier.isEmpty {
            lines.append("Earlier in thread:\n" + earlier)
        }
        lines.append("Latest message:")
        lines.append("From: \(latest.from.name) <\(latest.from.email)>")
        lines.append("To: \(recipients)")
        lines.append("Date: \(latest.date.ISO8601Format())")
        lines.append("Attachments: \(attachments.isEmpty ? "none" : attachments)")
        lines.append("Body:\n" + String(latest.body.prefix(bodyLimit)))
        return lines.joined(separator: "\n")
    }

    private static func buildInboxContext(threads: [EmailThread], me: Person, compact: Bool) -> String {
        let limit = compact ? 6 : 12
        let bodyLimit = compact ? 280 : 900
        let summaryLimit = compact ? 320 : 650
        let entries: [[String: Any]] = LocalAssistant.inboxEntries(threads, me: me).prefix(limit).map { entry in
            let latest = entry.thread.latestMessage
            let analysis = entry.analysis
            return [
                "from": "\(entry.thread.counterpart(me: me).name) <\(entry.thread.counterpart(me: me).email)>",
                "subject": entry.thread.subject,
                "received": latest.date.ISO8601Format(),
                "unread": entry.thread.unread,
                "starred": entry.thread.starred,
                "localPriority": analysis.priority.rawValue,
                "category": analysis.category.rawValue,
                "needsReply": analysis.needsReply,
                "summary": MailText.trimTo(analysis.summary, max: summaryLimit),
                "actionItems": analysis.actionItems,
                "deadline": analysis.deadline ?? NSNull(),
                "body": String(latest.body.prefix(bodyLimit))
            ] as [String: Any]
        }

        let header = "Mailbox owner: \(me.name) <\(me.email)>\nInbox threads (JSON):\n"
        if let data = try? JSONSerialization.data(withJSONObject: entries, options: []),
           let json = String(data: data, encoding: .utf8) {
            return header + json
        }
        return header + "[]"
    }
}
