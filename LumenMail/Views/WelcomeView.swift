//
//  WelcomeView.swift
//  LumenMail
//
//  Shown while no account is connected: the app stays empty until the user
//  adds their first mailbox. No sample mail, no pressure.
//

import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var store: MailStore
    @State private var showAddAccount = false

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: "envelope.open.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.gold)
                        .frame(width: 52, height: 52)
                        .background(Theme.forest, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    Text("Lumen Mail")
                        .font(Theme.serif(.largeTitle, weight: .semibold))
                        .tracking(-0.4)
                        .foregroundStyle(Theme.ink)

                    Text("A calmer inbox. Add an account to bring your mail in — Gmail, iCloud, Outlook, or any IMAP server.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.cardPadding)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                        .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
                )
                .shadow(color: Theme.cardShadow, radius: 14, x: 0, y: 4)

                Button {
                    showAddAccount = true
                } label: {
                    Label("Add account", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.forest)
                .padding(.top, 20)

                Text("Sign-in stays between you and your provider. Mail is read quietly on this iPhone.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.screenPadding)
        }
        .sheet(isPresented: $showAddAccount) {
            AddAccountView()
                .environmentObject(store)
        }
    }
}
