//
//  AddAccountView.swift
//  LumenMail
//
//  A short sign-in screen for Gmail, iCloud, Outlook, or a custom
//  IMAP/SMTP server. Credentials are checked before the account is saved.
//

import SwiftUI

struct AddAccountView: View {
    @EnvironmentObject private var store: MailStore
    @Environment(\.dismiss) private var dismiss

    @State private var provider: MailProvider = .gmail
    @State private var name = ""
    @State private var email = ""
    @State private var username = ""
    @State private var password = ""
    @State private var incomingHost = ""
    @State private var incomingPort = "993"
    @State private var incomingSecurity: MailSecurity = .tls
    @State private var outgoingHost = ""
    @State private var outgoingPort = "587"
    @State private var outgoingSecurity: MailSecurity = .startTLS
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var oauthWorking: MailProvider?

    private var isBusy: Bool { isWorking || oauthWorking != nil }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let errorMessage {
                            WarningBanner(text: errorMessage)
                        }

                        oauthCard
                        providerCard
                        signInCard
                        if provider == .custom {
                            serverCard
                        } else {
                            presetCard
                        }
                        connectButton
                    }
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.top, 10)
                    .padding(.bottom, 32)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Add account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isBusy)
                }
            }
            .interactiveDismissDisabled(isBusy)
            .onAppear(perform: applyPreset)
            .onChange(of: provider) { _, _ in
                errorMessage = nil
                applyPreset()
            }
        }
    }

    // MARK: - Cards

    private var oauthCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("One-tap sign in")
                .font(.headline)

            Text("Sign in with Google or Microsoft in the system browser. No app password needed.")
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)

            oauthButton(for: .gmail, title: "Continue with Google")
            oauthButton(for: .outlook, title: "Continue with Microsoft")

            Text("Or use an app password below.")
                .font(.caption)
                .foregroundStyle(Theme.inkSoft)
                .padding(.top, 2)
        }
        .settingsCard()
    }

    private func oauthButton(for option: MailProvider, title: String) -> some View {
        let working = oauthWorking == option
        return Button {
            connectWithOAuth(option)
        } label: {
            HStack(spacing: 10) {
                if working {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.accent)
                } else {
                    Image(systemName: option.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                Text(working ? "Opening \(option.title)…" : title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                if !working {
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.inkSoft)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
            )
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .opacity(isBusy && !working ? 0.6 : 1)
    }

    private var providerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Provider")
                .font(.headline)

            Picker("Provider", selection: $provider) {
                ForEach(MailProvider.connectable) { option in
                    Label(option.title, systemImage: option.icon).tag(option)
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.accent)
            .disabled(isBusy)

            Text("Lumen Mail uses your mail server directly. Nothing goes through another service.")
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .settingsCard()
    }

    private var signInCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sign in")
                .font(.headline)

            fieldLabel("YOUR NAME")
            TextField("Optional, shown on sent mail", text: $name)
                .textContentType(.name)
                .accountFieldStyle()
                .disabled(isBusy)

            fieldLabel("EMAIL ADDRESS")
            TextField("name@example.com", text: $email)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.emailAddress)
                .accountFieldStyle()
                .disabled(isBusy)

            if provider == .custom {
                fieldLabel("USERNAME")
                TextField("Usually your email address", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accountFieldStyle()
                    .disabled(isBusy)
            }

            fieldLabel("PASSWORD")
            SecureField("App password or mail password", text: $password)
                .textContentType(.password)
                .accountFieldStyle()
                .disabled(isBusy)

            Text(provider.passwordHint)
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)

            if let url = provider.passwordURL, let title = provider.passwordLinkTitle {
                Link(destination: url) {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .settingsCard()
    }

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Servers")
                .font(.headline)

            Text("Incoming mail (IMAP)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.inkSoft)
            TextField("imap.example.com", text: $incomingHost)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accountFieldStyle()
                .disabled(isBusy)
            HStack(spacing: 10) {
                TextField("993", text: $incomingPort)
                    .keyboardType(.numberPad)
                    .accountFieldStyle(width: 92)
                    .disabled(isBusy)
                Picker("Incoming security", selection: $incomingSecurity) {
                    ForEach(MailSecurity.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .tint(Theme.accent)
                .disabled(isBusy)
                Spacer(minLength: 0)
            }

            Divider()

            Text("Outgoing mail (SMTP)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.inkSoft)
            TextField("smtp.example.com", text: $outgoingHost)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accountFieldStyle()
                .disabled(isBusy)
            HStack(spacing: 10) {
                TextField("587", text: $outgoingPort)
                    .keyboardType(.numberPad)
                    .accountFieldStyle(width: 92)
                    .disabled(isBusy)
                Picker("Outgoing security", selection: $outgoingSecurity) {
                    ForEach(MailSecurity.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .tint(Theme.accent)
                .disabled(isBusy)
                Spacer(minLength: 0)
            }
        }
        .settingsCard()
    }

    private var presetCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Servers")
                .font(.headline)
            if let incoming = provider.incomingPreset, let outgoing = provider.outgoingPreset {
                Text("Incoming: \(incoming.host) · \(incoming.security.title)")
                    .font(.footnote.monospaced())
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Outgoing: \(outgoing.host) · \(outgoing.security.title)")
                    .font(.footnote.monospaced())
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .settingsCard()
    }

    private var connectButton: some View {
        Button {
            connect()
        } label: {
            HStack(spacing: 8) {
                if isWorking {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.cream)
                    Text("Checking the server…")
                        .font(.subheadline.weight(.semibold))
                } else {
                    Text("Connect")
                        .font(.subheadline.weight(.semibold))
                }
                Spacer(minLength: 0)
                if !isWorking {
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.semibold))
                }
            }
            .foregroundStyle(Theme.cream)
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .background(Theme.forest, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .opacity(isBusy ? 0.85 : 1)
    }

    // MARK: - Helpers

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(0.6)
            .foregroundStyle(Theme.inkSoft)
    }

    private func applyPreset() {
        if let incoming = provider.incomingPreset {
            incomingHost = incoming.host
            incomingPort = String(incoming.port)
            incomingSecurity = incoming.security
        } else if provider == .custom {
            incomingHost = ""
            incomingPort = "993"
            incomingSecurity = .tls
        }
        if let outgoing = provider.outgoingPreset {
            outgoingHost = outgoing.host
            outgoingPort = String(outgoing.port)
            outgoingSecurity = outgoing.security
        } else if provider == .custom {
            outgoingHost = ""
            outgoingPort = "587"
            outgoingSecurity = .startTLS
        }
    }

    private func connect() {
        guard !isBusy else { return }
        errorMessage = nil
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPassword = password
        guard cleanEmail.contains("@"), cleanEmail.contains(".") else {
            errorMessage = "Enter your email address."
            return
        }
        guard !cleanPassword.isEmpty else {
            errorMessage = "Enter your password or app password."
            return
        }

        let incoming: MailServerSettings
        let outgoing: MailServerSettings
        if provider == .custom {
            guard let inPort = Int(incomingPort), inPort > 0, inPort <= 65535,
                  let outPort = Int(outgoingPort), outPort > 0, outPort <= 65535 else {
                errorMessage = "Check the server ports. They are numbers between 1 and 65535."
                return
            }
            let inHost = incomingHost.trimmingCharacters(in: .whitespacesAndNewlines)
            let outHost = outgoingHost.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !inHost.isEmpty, !outHost.isEmpty else {
                errorMessage = "Enter both the incoming and outgoing server addresses."
                return
            }
            incoming = MailServerSettings(host: inHost, port: inPort, security: incomingSecurity)
            outgoing = MailServerSettings(host: outHost, port: outPort, security: outgoingSecurity)
        } else {
            guard let presetIn = provider.incomingPreset, let presetOut = provider.outgoingPreset else { return }
            incoming = presetIn
            outgoing = presetOut
        }

        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        isWorking = true
        Task { @MainActor in
            do {
                _ = try await store.connectAccount(
                    provider: provider,
                    name: cleanName,
                    email: cleanEmail,
                    username: cleanUsername.isEmpty ? cleanEmail : cleanUsername,
                    password: cleanPassword,
                    incoming: incoming,
                    outgoing: outgoing
                )
                isWorking = false
                dismiss()
            } catch {
                isWorking = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private func connectWithOAuth(_ option: MailProvider) {
        guard !isBusy else { return }
        guard let incoming = option.incomingPreset, let outgoing = option.outgoingPreset else { return }
        errorMessage = nil
        oauthWorking = option
        Task { @MainActor in
            do {
                let tokens = try await OAuthSignInService.signIn(provider: option)
                _ = try await store.connectAccount(
                    provider: option,
                    name: tokens.displayName ?? "",
                    email: tokens.email,
                    username: tokens.email,
                    password: "",
                    incoming: incoming,
                    outgoing: outgoing,
                    oauthTokens: tokens
                )
                oauthWorking = nil
                dismiss()
            } catch let error as OAuthError {
                oauthWorking = nil
                if case .cancelled = error { return }
                errorMessage = error.localizedDescription
            } catch {
                oauthWorking = nil
                errorMessage = error.localizedDescription
            }
        }
    }
}

private extension View {
    func accountFieldStyle(width: CGFloat? = nil) -> some View {
        self
            .font(.footnote)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(width: width, alignment: .leading)
            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
            )
    }
}
