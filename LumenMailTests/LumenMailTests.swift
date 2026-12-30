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

    @Test func summariesStayShortAndLeadWithTheAsks() {
        let threads = SeedData.threads()
        let launch = threads.first { $0.id == "t-launch" }!
        let analysis = Analyzer.analyzeThread(launch, me: me)
        #expect(analysis.summary.hasPrefix("Approve the homepage"))
        #expect(analysis.summary.count <= 160)
        for thread in threads where thread.folder == .inbox {
            let summary = Analyzer.analyzeThread(thread, me: me).summary
            #expect(summary.count <= 160)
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
}
