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
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("It may have been deleted.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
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
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sender.id == store.me.id ? "You" : sender.name)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(thread.subject)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.accent)
                            Text("In short")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        Text(analysis.summary)
                            .font(.body)
                            .lineSpacing(4)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.aiSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(Theme.aiStroke, lineWidth: 1)
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Next step")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(nextStep)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Theme.cardStroke, lineWidth: 1)
                    )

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
                        .padding(.vertical, 14)
                        .background(Theme.forest, in: Capsule())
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
        .padding(.vertical, 9)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().stroke(Theme.cardStroke, lineWidth: 1))
        .buttonStyle(.plain)
    }
}
