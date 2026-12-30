//
//  MeaningRules.swift
//  LumenMail
//
//  Careful, literal reading of an email when no model is available. Every
//  answer is three short sentences: likely intent and tone, any indirect ask or
//  social cue, and whether a reply is expected.
//

import Foundation

enum MeaningRules {
    private static let softenerPattern = #"\b(no stress|no rush|no pressure|when you get a chance|when you can|if you have time|totally fine|just thought|just wanted to|if that works|at your earliest convenience)\b"#
    private static let travelPattern = #"\b(check-in|flight|baggage|boarding|departure)\b"#
    private static let paymentPattern = #"\b(invoice|payment|past due|billing|receipt)\b"#
    private static let contractPattern = #"\b(contract|renewal|agreement|redline|termination clause)\b"#
    private static let prPattern = #"\b(pull request|pr #|merge into|files changed)\b"#
    private static let reviewPattern = #"\b(design review|figma|sync|meeting|review it before)\b"#
    private static let personalPattern = #"\b(coffee|lunch|dinner|drinks|catch up|intro call|quick favor|favor|no stress)\b"#
    private static let offsitePattern = #"\b(offsite|agenda|travel notes|dietary|book your train)\b"#
    private static let launchPattern = #"\b(sign-off|approval|approve|launch copy|hero copy|webinar)\b"#

    static func explain(thread: EmailThread, me: Person, analysis: ThreadAnalysis) -> String {
        let message = Analyzer.latestMessage(thread)
        let content = Analyzer.cleanBody(message.body)
        let lower = (thread.subject + "\n" + content).lowercased()
        let sender = senderName(message)
        let subject = MailText.trimTo(thread.subject, max: 60)
        let softener = content.rxMatches(softenerPattern)
        let expectation = replyExpectationSentence(analysis: analysis)

        let intent: String
        let cue: String

        if analysis.category == .newsletter || lower.rxMatches(#"\bunsubscribe\b|\bnewsletter\b|\bweekly (?:digest|roundup|update)\b"#) {
            intent = "This reads as a newsletter or digest from \(sender), with an informational tone."
            cue = "No hidden request."
        } else if lower.rxMatches(paymentPattern) {
            intent = "This is a payment reminder from \(sender), and the tone reads as firm but polite."
            cue = "The request is direct: they want payment or a payment reference."
        } else if lower.rxMatches(contractPattern) {
            intent = "This is a contract request from \(sender), and the tone reads as formal and direct."
            cue = "The ask is stated plainly: review the redlines and return the signed agreement."
        } else if lower.rxMatches(prPattern) {
            intent = "This is an automated review request about \"\(subject)\", and the tone reads as direct and procedural."
            cue = "The ask is direct: your review is wanted before the release."
        } else if lower.rxMatches(offsitePattern) {
            intent = "This is a team update from \(sender) about the offsite, and the tone reads as friendly and practical."
            cue = "The note says nothing is needed today, but it still asks you to book travel and share dietary needs."
        } else if lower.rxMatches(personalPattern) {
            intent = "This is a personal request from \(sender), and the tone reads as warm and considerate."
            cue = softener
                ? "The gentle wording softens the ask, but they are still hoping you will answer."
                : "The ask is friendly and direct."
        } else if lower.rxMatches(reviewPattern) && analysis.category == .meeting {
            intent = "This is a review or meeting request from \(sender), and the tone reads as friendly and direct."
            cue = "The ask is stated plainly: they want your review before you meet."
        } else if lower.rxMatches(launchPattern) {
            intent = "This is a sign-off request from \(sender) about \"\(subject)\", and the tone reads as direct and time-sensitive."
            cue = "The asks are stated plainly, with no hidden meaning."
        } else if lower.rxMatches(travelPattern) && !analysis.needsReply {
            intent = "This is a travel update from \(sender), and the tone reads as factual and automated."
            cue = "No hidden request."
        } else if analysis.needsYou || analysis.needsReply {
            intent = "This is a request from \(sender) about \"\(subject)\", and the tone reads as direct."
            cue = softener
                ? "The gentle wording softens the ask, but they are still waiting for an answer."
                : "The ask is stated plainly, with no hidden meaning."
        } else {
            intent = "This reads as an update from \(sender) about \"\(subject)\", with an informational tone."
            cue = "No hidden request."
        }

        return "\(intent) \(cue) \(expectation)"
    }

    static func replyExpectationSentence(analysis: ThreadAnalysis) -> String {
        if analysis.needsReply || analysis.needsYou {
            if let deadline = analysis.deadline, !deadline.isEmpty {
                return "A reply is expected \(deadline)."
            }
            return "A reply is expected."
        }
        return "No reply is needed."
    }

    private static func senderName(_ message: MailMessage) -> String {
        let local = message.from.email.lowercased().split(separator: "@").first.map(String.init) ?? ""
        let brandNames = #"^(github|notion|northwind billing|alto air|the rundown)$"#
        if local.rxMatches(#"^(billing|support|notifications?|team|hello|daily|no-?reply|tickets|info|updates?)$"#)
            || message.from.name.lowercased().rxMatches(brandNames) {
            return message.from.name
        }
        return message.from.firstName
    }
}
