//
//  AccountsView.swift
//  LumenMail
//
//  A short list of mailboxes: the sample mailbox and any real accounts.
//  Sync is quiet; nothing here adds badges or unread counts.
//

import SwiftUI

struct AccountsView: View {
    @EnvironmentObject private var store: MailStore
    @State private var showAddAccount = false
    @State private var pendingRemoval: MailAccount?
    @State private var showRemoveConfirm = false

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    intro
                    ForEach(store.allAccounts) { account in
                        accountCard(account)
                    }
                    addCard
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.top, 10)
                .padding(.bottom, 36)
            }
        }
        .navigationTitle("Accounts")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showAddAccount) {
            AddAccountView()
                .environmentObject(store)
        }
        .confirmationDialog(
            pendingRemoval.map { "Remove \($0.displayName)?" } ?? "Remove this account?",
            isPresented: $showRemoveConfirm,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let account = pendingRemoval {
                    store.removeAccount(account.id)
                }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) {
                pendingRemoval = nil
            }
        } message: {
            Text("Mail saved on this iPhone for this account is removed. Mail on the server stays as it is.")
        }
    }

    private var intro: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
            Text("Mail stays on this iPhone, so you can read it offline.")
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    private func accountCard(_ account: MailAccount) -> some View {
        let isActive = store.activeAccountID == account.id
        let status = store.syncStatus(for: account.id)

        return VStack(alignment: .leading, spacing: 12) {
            Button {
                store.setActiveAccount(account.id)
            } label: {
                HStack(spacing: 12) {
                    if account.isDemo {
                        AvatarView(person: SeedData.me, size: 40)
                    } else {
                        ZStack {
                            Circle()
                                .fill(Theme.accent.opacity(0.12))
                                .frame(width: 40, height: 40)
                            Image(systemName: account.provider.icon)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text(account.email)
                            .font(.footnote)
                            .foregroundStyle(Theme.inkSoft)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Theme.accent)
                            .accessibilityLabel("Current account")
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Text(accountNote(account, status: status))
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)

            if !account.isDemo {
                Divider()
                HStack(spacing: 16) {
                    Button {
                        if isActive {
                            Task { await store.syncActiveAccount() }
                        } else {
                            store.setActiveAccount(account.id)
                        }
                    } label: {
                        Label(status.isSyncing ? "Syncing" : "Sync now", systemImage: "arrow.clockwise")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(status.isSyncing)

                    Spacer()

                    Button {
                        pendingRemoval = account
                        showRemoveConfirm = true
                    } label: {
                        Label("Remove", systemImage: "trash")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.clay)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .settingsCard()
    }

    private func accountNote(_ account: MailAccount, status: AccountSyncStatus) -> String {
        if account.isDemo {
            return "Demo account. A sample mailbox on this iPhone."
        }
        if status.isSyncing {
            return "Syncing quietly…"
        }
        if let note = status.note, !note.isEmpty {
            return note
        }
        if let last = status.lastSyncedAt ?? account.lastSyncedAt {
            let ago = last.mailTimestamp
            switch ago {
            case "Now": return "Synced just now."
            case "Yesterday": return "Synced yesterday."
            default: return "Synced \(ago)."
            }
        }
        return "Not synced yet. Tap Sync now."
    }

    private var addCard: some View {
        Button {
            showAddAccount = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.accent.opacity(0.12))
                        .frame(width: 38, height: 38)
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add account")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Text("Gmail, iCloud, Outlook, or a custom IMAP server.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .settingsCard()
    }
}
