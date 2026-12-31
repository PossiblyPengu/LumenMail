//
//  FocusModeView.swift
//  LumenMail
//
//  One email at a time, full screen: the short version, one next step,
//  and Reply. Done goes back to the inbox without changing anything.
//

import SwiftUI

struct FocusModeView: View {
    @EnvironmentObject private var store: MailStore

    let threadID: String
    let onDone: () -> Void

    @State private var composeConfig: ComposeConfig?

    private var thread: EmailThread? {
        store.thread(by: threadID)
    }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()

            if let thread {
                focusContent(thread)
            } else {
                VStack(spacing: 12) {
                    Text("Email not found")
                        .font(Theme.serif(.title3, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text("It may have been deleted.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkSoft)
                    doneButton
                        .padding(.top, 8)
                }
                .padding(24)
            }
        }
        .calmDisplay()
        .sheet(item: $composeConfig) { config in
            ComposeView(config: config)
                .environmentObject(store)
        }
    }

    private func focusContent(_ thread: EmailThread) -> some View {
        let analysis = store.analysis(for: thread)
        let sender = thread.counterpart(me: store.me)
        let nextStep: String
        if analysis.needsYou {
            nextStep = analysis.actionItems.first ?? "Reply when you're ready."
        } else if analysis.category == .newsletter {
            nextStep = "Just reading. No reply needed."
        } else {
            nextStep = "No reply needed."
        }

        return VStack(spacing: 0) {
            HStack {
                Spacer()
                doneButton
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(sender.id == store.me.id ? "YOU" : sender.name.uppercased())
                            .font(.system(.caption2, weight: .semibold))
                            .tracking(1.6)
                            .foregroundStyle(Theme.accent)
                        Text(thread.subject)
                            .font(Theme.serif(.title2, weight: .semibold))
                            .tracking(-0.3)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.accent)
                            Text("IN SHORT")
                                .font(.system(.caption2, weight: .semibold))
                                .tracking(1.4)
                                .foregroundStyle(Theme.accent)
                        }
                        Text(analysis.summary)
                            .font(.body)
                            .lineSpacing(5)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.aiSurface, in: RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
                            .stroke(Theme.aiStroke, lineWidth: Theme.hairline)
                    )
                    .shadow(color: Theme.cardShadow, radius: 14, x: 0, y: 3)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("NEXT STEP")
                            .font(.system(.caption2, weight: .semibold))
                            .tracking(1.4)
                            .foregroundStyle(Theme.inkSoft)
                        Text(nextStep)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                            .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
                    )
                    .shadow(color: Theme.cardShadow, radius: 12, x: 0, y: 2)

                    Button {
                        composeConfig = ComposeConfig.reply(thread: thread, me: store.me)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrowshape.turn.up.left.fill")
                                .font(.subheadline.weight(.semibold))
                            Text("Reply")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(Theme.cream)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Theme.forest, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.top, 28)
                .padding(.bottom, 32)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var doneButton: some View {
        Button("Done") {
            onDone()
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
        )
        .buttonStyle(.plain)
    }
}
