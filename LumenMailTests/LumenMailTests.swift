//
//  LumenMailTests.swift
//  LumenMailTests
//

import Foundation
import Testing
@testable import LumenMail

struct LumenMailTests {
    let me = SeedData.me

    @Test func launchEmailIsHighPriorityWithActionableSteps() {
        let thread = SeedData.threads().first { $0.id == "t-launch" }!
        let analysis = Analyzer.analyzeThread(thread, me: me)
        #expect(analysis.priority == .high)
        #expect(analysis.needsYou)
        #expect(analysis.category == .action)
        #expect(analysis.deadline == "by EOD")
        #expect(analysis.actionItems.count == 2)
        #expect(analysis.smartReplies.count == 3)
    }

    @Test func newslettersCanWait() {
        let thread = SeedData.threads().first { $0.id == "t-rundown" }!
        let analysis = Analyzer.analyzeThread(thread, me: me)
        #expect(analysis.category == .newsletter)
        #expect(!analysis.needsYou)
        #expect(analysis.actionItems.isEmpty)
        #expect(analysis.smartReplies.isEmpty)
    }

    @Test func invoiceAmountStaysInOneSentence() {
        let thread = SeedData.threads().first { $0.id == "t-invoice" }!
        let analysis = Analyzer.analyzeThread(thread, me: me)
        #expect(analysis.summary.contains("$2,480.00"))
        #expect(analysis.deadline == "by Friday")
        #expect(analysis.priority == .high)
    }

    @Test func explicitByDeadlineWins() {
        let thread = SeedData.threads().first { $0.id == "t-launch" }!
        let analysis = Analyzer.analyzeThread(thread, me: me)
        #expect(analysis.deadline == "by EOD")
    }

    @Test func assistantCatchesUpAndFindsDeadlines() {
        let threads = SeedData.threads()
        let catchUp = LocalAssistant.askLocally("Catch me up", threads: threads, me: me)
        #expect(catchUp.contains("Priya Raman"))
        #expect(catchUp.contains("Northwind Billing"))
        let deadlines = LocalAssistant.askLocally("Any deadlines?", threads: threads, me: me)
        #expect(deadlines.contains("by EOD") || deadlines.contains("by Friday"))
    }

    @Test func localRewriteMakesDraftFormal() {
        let draft = "Hey there,\n\nCould you please send me the files ASAP? Thanks so much!"
        let rewritten = Analyzer.localRewrite(draft, tone: .formal, signatureName: "Alex")
        #expect(rewritten.contains("Dear Sir or Madam,"))
        #expect(rewritten.contains("as soon as possible."))
        #expect(rewritten.contains("Kind regards,\nAlex"))
    }

    @Test func replyMovesThreadOutOfNeedsYou() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumenmail-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let store = MailStore(fileURL: fileURL)
        let launch = store.thread(by: "t-launch")!
        #expect(store.analysis(for: launch).needsYou)

        store.sendReply(
            threadID: "t-launch",
            to: [launch.replyRecipient(me: store.me)],
            body: "Approved. Keep the webinar on Sept 18."
        )

        let replied = store.thread(by: "t-launch")!
        #expect(replied.messages.count == 2)
        #expect(!store.analysis(for: replied).needsYou)

        let reloaded = MailStore(fileURL: fileURL)
        #expect(reloaded.thread(by: "t-launch")?.messages.count == 2)
    }

    @Test func draftBecomesSentAfterSending() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumenmail-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let store = MailStore(fileURL: fileURL)
        let recipient = Person.from(email: "maya@fieldnotes.co")
        let draftID = store.saveDraft(
            threadID: nil,
            to: [recipient],
            subject: "Hello",
            body: "Hi Maya,\n\nHello.\n\nBest,\nAlex"
        )
        #expect(store.thread(by: draftID)?.folder == .drafts)

        store.sendDraft(
            threadID: draftID,
            to: [recipient],
            subject: "Hello",
            body: "Hi Maya,\n\nSent.\n\nBest,\nAlex"
        )
        #expect(store.thread(by: draftID)?.folder == .sent)
    }

    @Test func summariesKeepDetailsAndLeadWithTheAsks() {
        let threads = SeedData.threads()
        let launch = threads.first { $0.id == "t-launch" }!
        let analysis = Analyzer.analyzeThread(launch, me: me)
        #expect(analysis.summary.hasPrefix("Approve the homepage"))
        #expect(analysis.summary.count > 160)
        #expect(analysis.summary.count <= 420)
        #expect(analysis.summary.contains("webinar"))
        for thread in threads where thread.folder == .inbox {
            let summary = Analyzer.analyzeThread(thread, me: me).summary
            #expect(summary.count <= 420)
        }
    }

    @Test func meaningRulesExplainIntentAndReplyExpectation() {
        let threads = SeedData.threads()

        func meaning(_ id: String) -> String {
            let thread = threads.first { $0.id == id }!
            return MeaningRules.explain(thread: thread, me: me, analysis: Analyzer.analyzeThread(thread, me: me))
        }

        let launch = meaning("t-launch")
        #expect(launch.contains("sign-off request"))
        #expect(launch.contains("A reply is expected by EOD."))
        #expect(launch.count < 400)

        let rundown = meaning("t-rundown")
        #expect(rundown.contains("informational tone"))
        #expect(rundown.contains("No hidden request."))
        #expect(rundown.contains("No reply is needed."))

        let coffee = meaning("t-coffee")
        #expect(coffee.contains("gentle wording"))
        #expect(coffee.contains("A reply is expected."))

        let offsite = meaning("t-offsite")
        #expect(offsite.contains("nothing is needed today"))
        #expect(offsite.contains("A reply is expected by Monday."))
    }

    @Test func localAssistantFollowsTheConversation() {
        let threads = SeedData.threads()
        let catchUp = LocalAssistant.askLocally("Catch me up", threads: threads, me: me)
        let firstHistory = [
            ConversationTurn(role: "user", content: "Catch me up"),
            ConversationTurn(role: "assistant", content: catchUp)
        ]

        let more = LocalAssistant.askConversationally(
            "Tell me more about the first one.",
            threads: threads,
            me: me,
            history: firstHistory
        )
        #expect(more.contains("Priya Raman"))
        #expect(more.contains("Next step"))
        #expect(more.contains("A reply is expected by EOD."))

        let replyHistory = firstHistory + [
            ConversationTurn(role: "user", content: "Tell me more about the first one."),
            ConversationTurn(role: "assistant", content: more)
        ]
        let reply = LocalAssistant.askConversationally(
            "What should I say to her?",
            threads: threads,
            me: me,
            history: replyHistory
        )
        #expect(reply.contains("A short reply to Priya Raman"))
        #expect(reply.contains("Hi Priya"))
    }

    @Test func cloudBackendConfigurationValidation() {
        #expect(AIProviderSettings(baseURL: "https://lumen-mail-ai.example.workers.dev/v1", model: "model").isConfigured)
        #expect(!AIProviderSettings(baseURL: "", model: "model").isConfigured)
        #expect(!AIProviderSettings(baseURL: "not a url", model: "model").isConfigured)
        #expect(!AIProviderSettings(baseURL: "https://lumen-mail-ai.example.workers.dev/v1", model: "").isConfigured)
    }

    @Test func parsesMultipartEmailIntoShortPieces() {
        let raw = """
        From: "Priya Raman" <priya@lumen.work>
        To: Alex Rivera <alex@lumen.mail>
        Subject: =?UTF-8?B?Q2Fmw6kgbWVldGluZw==?=
        Date: Tue, 15 Sep 2025 10:00:00 +0000
        Message-ID: <abc@lumen.work>
        MIME-Version: 1.0
        Content-Type: multipart/mixed; boundary="BOUND"

        --BOUND
        Content-Type: text/plain; charset=utf-8
        Content-Transfer-Encoding: base64

        SGVsbG8gQWxleCwKCkNhbiB5b3UgcmVwbHkgYnkgRU9EPw==
        --BOUND
        Content-Type: application/pdf; name="notes.pdf"
        Content-Disposition: attachment; filename="notes.pdf"
        Content-Transfer-Encoding: base64

        JVBERi0xLjQ=
        --BOUND--
        """
        let parsed = MIMEParser.parse(Data(raw.utf8))
        #expect(parsed.subject == "Café meeting")
        #expect(parsed.from.name == "Priya Raman")
        #expect(parsed.from.email == "priya@lumen.work")
        #expect(parsed.body.contains("Hello Alex"))
        #expect(parsed.body.contains("reply by EOD"))
        #expect(parsed.attachments.first?.name == "notes.pdf")
        #expect(parsed.messageID == "<abc@lumen.work>")
    }

    @Test func mapsProviderFoldersTidily() {
        let gmail = IMAPClient.mapFolders([
            IMAPMailbox(rawName: "INBOX", displayName: "INBOX", flags: []),
            IMAPMailbox(rawName: "[Gmail]/All Mail", displayName: "[Gmail]/All Mail", flags: ["\\all"]),
            IMAPMailbox(rawName: "[Gmail]/Sent Mail", displayName: "[Gmail]/Sent Mail", flags: ["\\sent"]),
            IMAPMailbox(rawName: "[Gmail]/Drafts", displayName: "[Gmail]/Drafts", flags: ["\\drafts"]),
            IMAPMailbox(rawName: "[Gmail]/Trash", displayName: "[Gmail]/Trash", flags: ["\\trash"])
        ])
        #expect(gmail.mailboxes[.inbox] == "INBOX")
        #expect(gmail.mailboxes[.archive] == "[Gmail]/All Mail")
        #expect(gmail.archiveIsAllMail)
        #expect(gmail.mailboxes[.sent] == "[Gmail]/Sent Mail")
        #expect(gmail.mailboxes[.drafts] == "[Gmail]/Drafts")
        #expect(gmail.mailboxes[.trash] == "[Gmail]/Trash")

        let icloud = IMAPClient.mapFolders([
            IMAPMailbox(rawName: "INBOX", displayName: "INBOX", flags: []),
            IMAPMailbox(rawName: "Sent Messages", displayName: "Sent Messages", flags: ["\\sent"]),
            IMAPMailbox(rawName: "Archive", displayName: "Archive", flags: ["\\archive"])
        ])
        #expect(icloud.mailboxes[.archive] == "Archive")
        #expect(!icloud.archiveIsAllMail)
        #expect(icloud.mailboxes[.sent] == "Sent Messages")
        #expect(IMAPClient.decodeModifiedUTF7("Entw&APw-rfe") == "Entwürfe")
    }

    @Test func htmlEmailsRenderAsReadableText() {
        let raw = """
        From: Maya Chen <maya@example.com>\r
        To: you@example.com\r
        Subject: Welcome\r
        Date: Tue, 1 Jul 2025 10:00:00 +0000\r
        Content-Type: text/html; charset="utf-8"\r
        Content-Transfer-Encoding: quoted-printable\r
        \r
        <html><head><style>p { color: red }</style></head><body>\r
        <h1>Hello</h1><p>Thanks for joining&amp; enjoy &#8212; it&#39;s free.</p>\r
        <ul><li>First item</li><li>Second item</li></ul>\r
        <p style="color:red">Visit <a href="https://example.com">our site</a>.</p>\r
        </body></html>\r
        """
        let parsed = MIMEParser.parse(Data(raw.utf8), fallbackDate: Date())
        #expect(!parsed.body.contains("<"))
        #expect(!parsed.body.contains("style"))
        #expect(parsed.body.contains("Hello"))
        #expect(parsed.body.contains("Thanks for joining& enjoy — it's free."))
        #expect(parsed.body.contains("• First item"))
        #expect(parsed.body.contains("our site"))
    }

    @Test func htmlInsidePlainPartRendersAsText() {
        let raw = """
        From: Daily News <news@example.com>\r
        To: you@example.com\r
        Subject: Newsletter\r
        Date: Tue, 1 Jul 2025 09:00:00 +0000\r
        Content-Type: text/plain; charset="utf-8"\r
        \r
        <html><body><div class="wrap"><p>Top story: markets rally today.</p>\r
        <p>More coverage <a href="https://example.com">here</a>.</p></div></body></html>\r
        """
        let parsed = MIMEParser.parse(Data(raw.utf8), fallbackDate: Date())
        #expect(!parsed.body.contains("<div"))
        #expect(!parsed.body.contains("<a href"))
        #expect(parsed.body.contains("Top story: markets rally today."))
    }

    @Test func plainTextEmailsStayUntouched() {
        let raw = """
        From: Dev <dev@example.com>\r
        To: you@example.com\r
        Subject: Code review\r
        Date: Tue, 1 Jul 2025 08:00:00 +0000\r
        Content-Type: text/plain; charset="utf-8"\r
        \r
        The docs show an example like <div class="x"> in the markup guide.\r
        See https://example.com/docs for the full list.\r
        """
        let parsed = MIMEParser.parse(Data(raw.utf8), fallbackDate: Date())
        #expect(parsed.body.contains("<div class=\"x\">"))
    }

    @Test func pendingChangesSurviveJSON() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let op = PendingRemoteOp(
            kind: .append(folder: .drafts, raw: Data("hello".utf8), flags: ["\\Draft"], date: Date()),
            threadID: "draft-1"
        )
        let data = try encoder.encode([op])
        let decoded = try decoder.decode([PendingRemoteOp].self, from: data)
        #expect(decoded.count == 1)
        #expect(decoded.first?.threadID == "draft-1")
        #expect(MailProvider.gmail.incomingPreset?.host == "imap.gmail.com")
        #expect(MailProvider.icloud.outgoingPreset?.security == .startTLS)
        #expect(MailAccount.demo.mailbox(for: .inbox) == "INBOX")
    }

    @Test func snoozeMovesToSnoozedAndReturnsToInbox() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumenmail-snooze-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let store = MailStore(fileURL: fileURL)
        let future = Date().addingTimeInterval(3600)
        store.snooze("t-launch", until: future)
        #expect(store.thread(by: "t-launch")?.folder == .snoozed)
        #expect(store.thread(by: "t-launch")?.snoozedUntil == future)
        #expect(store.threads(in: .snoozed).map(\.id) == ["t-launch"])

        let reloaded = MailStore(fileURL: fileURL)
        #expect(reloaded.thread(by: "t-launch")?.folder == .snoozed)

        store.processDueReminders(now: future.addingTimeInterval(1))
        #expect(store.thread(by: "t-launch")?.folder == .inbox)
        #expect(store.thread(by: "t-launch")?.snoozedUntil == nil)
    }

    @Test func senderCleanupHidesUnsubscribedMail() {
        let key = MailStore.unsubscribedSendersKey
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumenmail-cleanup-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let store = MailStore(fileURL: fileURL)
        let sender = "daily@therundown.ai"
        #expect(store.threads(in: .inbox).contains { $0.counterpart(me: store.me).email == sender })
        #expect(store.senderCleanupItems.contains { $0.email == sender })

        store.unsubscribeSender(sender)
        #expect(!store.threads(in: .inbox).contains { $0.counterpart(me: store.me).email == sender })
        #expect(store.unsubscribedCleanupItems.contains { $0.email == sender })

        let reloaded = MailStore(fileURL: fileURL)
        #expect(!reloaded.threads(in: .inbox).contains { $0.counterpart(me: reloaded.me).email == sender })

        reloaded.resubscribeSender(sender)
        #expect(reloaded.threads(in: .inbox).contains { $0.counterpart(me: reloaded.me).email == sender })
    }

    @Test func followUpReminderIsOptionalAndClearsOnReply() {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumenmail-followup-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let store = MailStore(fileURL: fileURL)
        let sent = store.threads(in: .sent).first!
        store.setFollowUpReminder(sent.id, enabled: true)
        #expect(store.followUpReminderIsSet(sent.id))
        store.setFollowUpReminder(sent.id, enabled: false)
        #expect(!store.followUpReminderIsSet(sent.id))

        let now = Date()
        #expect(SnoozeSchedule.laterToday(from: now) > now)
        #expect(SnoozeSchedule.tomorrow(from: now) > now)
        #expect(SnoozeSchedule.nextWeek(from: now) > now)
        #expect(SnoozeSchedule.followUp(from: now) > now)
    }

    @Test func accountsKeepPasswordLoginAndTrackOAuthSignIn() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let legacy = """
        {"id":"legacy","provider":"gmail","name":"Alex","email":"alex@gmail.com","username":"alex@gmail.com","incoming":{"host":"imap.gmail.com","port":993,"security":"tls"},"outgoing":{"host":"smtp.gmail.com","port":465,"security":"tls"},"createdAt":"2025-01-01T00:00:00Z"}
        """
        let decodedLegacy = try decoder.decode(MailAccount.self, from: Data(legacy.utf8))
        #expect(decodedLegacy.authMethod == nil)
        #expect(!decodedLegacy.usesOAuth)

        let oauthAccount = MailAccount(
            id: "oauth-1",
            provider: .outlook,
            name: "Alex",
            email: "alex@outlook.com",
            username: "alex@outlook.com",
            incoming: MailProvider.outlook.incomingPreset!,
            outgoing: MailProvider.outlook.outgoingPreset!,
            createdAt: Date(),
            lastSyncedAt: nil,
            folderMailboxes: nil,
            authMethod: .oauth
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let roundTrip = try decoder.decode(MailAccount.self, from: try encoder.encode(oauthAccount))
        #expect(roundTrip.usesOAuth)
        #expect(roundTrip.provider == .outlook)

        let tokens = OAuthTokenSet(
            accessToken: "access",
            refreshToken: "refresh",
            expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
            email: "alex@outlook.com",
            displayName: "Alex",
            provider: MailProvider.outlook.rawValue
        )
        let tokenData = try encoder.encode(tokens)
        let decodedTokens = try decoder.decode(OAuthTokenSet.self, from: tokenData)
        #expect(decodedTokens.accessToken == "access")
        #expect(decodedTokens.refreshToken == "refresh")
        #expect(decodedTokens.email == "alex@outlook.com")
        #expect(decodedTokens.provider == MailProvider.outlook.rawValue)
    }
}
