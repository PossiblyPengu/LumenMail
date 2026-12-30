//
//  SeedData.swift
//  LumenMail
//

import Foundation

enum SeedData {
    static let me = Person(name: "Alex Rivera", email: "alex@lumen.mail")

    static func threads(now: Date = Date()) -> [EmailThread] {
        let mins: (Double) -> Date = { now.addingTimeInterval(-$0 * 60) }
        let hours: (Double) -> Date = { mins($0 * 60) }
        let days: (Double) -> Date = { mins($0 * 1440) }

        let priya = Person(name: "Priya Raman", email: "priya@lumen.work")
        let billing = Person(name: "Northwind Billing", email: "billing@northwind.io")
        let marcus = Person(name: "Marcus Chen", email: "marcus@northstar.studio")
        let sofia = Person(name: "Sofia Alvarez", email: "sofia.alvarez@hey.com")
        let github = Person(name: "GitHub", email: "notifications@github.com")
        let elena = Person(name: "Elena Rossi", email: "elena@rossilegal.com")
        let daniel = Person(name: "Daniel Okafor", email: "daniel@lumen.work")
        let team = Person(name: "Lumen Team", email: "team@lumen.work")
        let jamie = Person(name: "Jamie Park", email: "jamie.park@gmail.com")
        let rundown = Person(name: "The Rundown", email: "daily@therundown.ai")
        let notion = Person(name: "Notion", email: "team@mail.notion.so")
        let altoAir = Person(name: "Alto Air", email: "no-reply@altoair.com")
        let maya = Person(name: "Maya Lin", email: "maya@fieldnotes.co")
        let lumenTravel = Person(name: "Lumen Travel", email: "tickets@lumentravel.com")
        let dealsHub = Person(name: "Deals Hub", email: "hello@dealshub.example")

        return [
            EmailThread(
                id: "t-launch",
                folder: .inbox,
                subject: "Q3 launch: final copy + timeline",
                unread: true,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-launch-1",
                        from: priya,
                        to: [me],
                        date: mins(24),
                        body: "Hi Alex,\n\nWe are three days out from the Q3 launch and I need your sign-off on the final messaging before we lock the campaign on Thursday.\n\nTwo things I need from you today:\n1. Approve the homepage headline and hero copy in the attached brief.\n2. Confirm whether we are still holding the customer webinar on Sept 18.\n\nOnce I have both, I will hand everything to growth and we are clear to go. Can you reply by EOD?\n\nThanks,\nPriya",
                        attachments: [MailAttachment(name: "Q3-launch-final-copy.pdf", size: "2.4 MB")]
                    )
                ]
            ),
            EmailThread(
                id: "t-invoice",
                folder: .inbox,
                subject: "Invoice #4821 is past due",
                unread: true,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-invoice-1",
                        from: billing,
                        to: [me],
                        date: hours(1.2),
                        body: "Hi Alex,\n\nOur records show invoice #4821 for $2,480.00 was due on the 12th and is now past due.\n\nPlease arrange payment by Friday to keep your workspace active. If you have already sent it, reply with the payment reference and we will update our records. You can view the full invoice in the billing portal.\n\nBest,\nNorthwind Billing",
                        attachments: [MailAttachment(name: "Invoice-4821.pdf", size: "184 KB")]
                    )
                ]
            ),
            EmailThread(
                id: "t-design-review",
                folder: .inbox,
                subject: "Design review: onboarding flow v2",
                unread: true,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-design-1",
                        from: marcus,
                        to: [me],
                        date: hours(2.1),
                        body: "Hey Alex,\n\nI have dropped the new onboarding flow into Figma. I think we have finally cracked the activation step and cut it from 5 screens to 3.\n\nCould you review it before our sync tomorrow at 10? I would love your take on the empty states and whether the progress bar feels too heavy.\n\nThanks,\nMarcus"
                    )
                ]
            ),
            EmailThread(
                id: "t-coffee",
                folder: .inbox,
                subject: "Coffee next week?",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-coffee-1",
                        from: sofia,
                        to: [me],
                        date: hours(3.4),
                        body: "Hi Alex!\n\nIt has been ages. I am back in town next week and would love to catch up over coffee. Are you free Tuesday or Wednesday around 9?\n\nNo stress if the week is packed, we can find another time.\n\nSofia"
                    )
                ]
            ),
            EmailThread(
                id: "t-pr",
                folder: .inbox,
                subject: "[lumen/mail] PR #184: Smart reply chips",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-pr-1",
                        from: github,
                        to: [me],
                        date: hours(4.2),
                        body: "Maya Chen requested your review on pull request #184.\n\n\"Adds context-aware smart reply chips and tests for the fallback engine. Ready for a final look before we merge into main.\"\n\n1 commit, 12 files changed. Please leave your review before we cut the release on Thursday.\n\nView it on GitHub."
                    )
                ]
            ),
            EmailThread(
                id: "t-contract",
                folder: .inbox,
                subject: "Contract renewal: redlines attached",
                unread: true,
                starred: true,
                messages: [
                    MailMessage(
                        id: "m-contract-1",
                        from: elena,
                        to: [me],
                        date: hours(6.5),
                        body: "Hi Alex,\n\nAttached are the redlined terms for your renewal. Legal has accepted the data processing changes; the only open item is the 30-day termination clause on page 4.\n\nCould you sign and return the agreement by Friday so we can lock in your current rate? Happy to jump on a quick call if anything is unclear.\n\nWarm regards,\nElena",
                        attachments: [MailAttachment(name: "Renewal-redlines-v3.pdf", size: "1.1 MB")]
                    )
                ]
            ),
            EmailThread(
                id: "t-offsite",
                folder: .inbox,
                subject: "Offsite agenda + travel notes",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-offsite-1",
                        from: daniel,
                        to: [team, me],
                        date: hours(9),
                        body: "Hi team,\n\nThe agenda for the team offsite is now final. We will kick off at 9:30 on Thursday with a short retrospective, then move into product strategy for the rest of the day. Travel notes are in the shared doc.\n\nNothing is needed from you today, just book your train and let me know about any dietary requirements by Monday.\n\nBest,\nDaniel"
                    )
                ]
            ),
            EmailThread(
                id: "t-intro",
                folder: .inbox,
                subject: "Quick favor: intro to Maya?",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-intro-1",
                        from: jamie,
                        to: [me],
                        date: hours(11.3),
                        body: "Hey Alex,\n\nHope things are good! Maya is exploring a move into product design and I told her you would be the best person to talk to.\n\nWould you be open to a 20-minute intro call sometime next week? Totally fine if you are slammed, just thought I would ask.\n\nJamie"
                    )
                ]
            ),
            EmailThread(
                id: "t-rundown",
                folder: .inbox,
                subject: "5 AI tools that actually ship",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-rundown-1",
                        from: rundown,
                        to: [me],
                        date: days(1.1),
                        body: "Good morning! Here is what is worth your time today:\n\n• The five AI tools our team actually kept paying for after the trial ended\n• A practical guide to writing prompts that survive real users\n• One chart: where enterprise AI budgets went this quarter\n\nRead the full issue online.\n\nYou are receiving this newsletter because you signed up at therundown.ai. Unsubscribe at any time."
                    )
                ]
            ),
            EmailThread(
                id: "t-notion",
                folder: .inbox,
                subject: "What changed in your workspace",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-notion-1",
                        from: notion,
                        to: [me],
                        date: days(1.4),
                        body: "Here is your weekly workspace digest.\n\n• 6 pages were updated in Product HQ\n• 3 comments mention you in Launch Plan\n• 2 databases have new entries in Customer Research\n\nOpen Notion to see everything in one place.\n\nThis digest is sent automatically. Unsubscribe from weekly updates."
                    )
                ]
            ),
            EmailThread(
                id: "t-flight",
                folder: .inbox,
                subject: "Check-in is open for your Lisbon flight",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-flight-1",
                        from: altoAir,
                        to: [me],
                        date: days(2.1),
                        body: "Hi Alex,\n\nOnline check-in is now open for flight AA 204 to Lisbon on Sept 21. Your seat, 14A, is confirmed.\n\nBaggage drop closes 45 minutes before departure. Have a great trip."
                    )
                ]
            ),
            EmailThread(
                id: "t-sent-metrics",
                folder: .sent,
                subject: "Re: Weekly metrics check-in",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-sent-metrics-1",
                        from: me,
                        to: [daniel],
                        date: hours(22),
                        body: "Hi Daniel,\n\nNumbers look on track for the week. Activation is up 4 points since we simplified the onboarding checklist, and reply time is holding steady.\n\nI will pull together a short summary for the Monday review.\n\nBest,\nAlex"
                    )
                ]
            ),
            EmailThread(
                id: "t-draft-partner",
                folder: .drafts,
                subject: "Partnership idea: call next week?",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-draft-partner-1",
                        from: me,
                        to: [maya],
                        date: days(2),
                        body: "Hi Maya,\n\nI have been following what you are building at Fieldnotes and had an idea for a small collaboration around our launch playbook.\n\nWould you be open to a 20-minute call next week?\n\nBest,\nAlex"
                    )
                ]
            ),
            EmailThread(
                id: "t-archive-welcome",
                folder: .archive,
                subject: "Welcome to Lumen: your first week",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-archive-welcome-1",
                        from: priya,
                        to: [me],
                        date: days(9),
                        body: "Hi Alex,\n\nWelcome aboard! Your first week is mostly about listening and meeting the team. I have shared a short onboarding guide with the key people to talk to.\n\nNo action needed right now. Just bring your questions to our kickoff on Monday.\n\nThanks,\nPriya"
                    )
                ]
            ),
            EmailThread(
                id: "t-archive-rail",
                folder: .archive,
                subject: "Your offsite rail tickets",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-archive-rail-1",
                        from: lumenTravel,
                        to: [me],
                        date: days(5),
                        body: "Hi Alex,\n\nYour return rail tickets for the team offsite are confirmed. Departure is at 8:10 from Central Station, platform 4.\n\nYour booking reference is LT-88214. Safe travels!"
                    )
                ]
            ),
            EmailThread(
                id: "t-trash-deals",
                folder: .trash,
                subject: "You have won a $500 gift card!",
                unread: false,
                starred: false,
                messages: [
                    MailMessage(
                        id: "m-trash-deals-1",
                        from: dealsHub,
                        to: [me],
                        date: days(3),
                        body: "Congratulations! You have been selected for a $500 gift card. Claim your reward today by confirming your details.\n\nThis promotional message was sent by Deals Hub. Unsubscribe here."
                    )
                ]
            )
        ]
    }
}
