//
//  OAuthSignIn.swift
//  LumenMail
//
//  One-tap Google and Microsoft OAuth 2.0 sign-in for mail. Uses PKCE in the
//  system browser and keeps only keychain tokens on this iPhone.
//

import Foundation
import AuthenticationServices
import CryptoKit
import UIKit

struct OAuthTokenSet: Codable, Sendable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var email: String
    var displayName: String?
    var provider: String?
}

enum OAuthError: LocalizedError {
    case cancelled
    case notConfigured(String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return "Sign-in was cancelled."
        case .notConfigured(let text), .message(let text):
            return text
        }
    }
}

final class OAuthPresentationContext: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}

private final class OAuthSessionHolder {
    var session: ASWebAuthenticationSession?
}

enum OAuthSignInService {
    private static let googleClientIDKey = "GOOGLE_OAUTH_CLIENT_ID"
    private static let microsoftClientIDKey = "MICROSOFT_OAUTH_CLIENT_ID"
    private static let microsoftRedirectURI = "lumenmail://oauth"
    private static let googleAuthURL = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let googleTokenURL = "https://oauth2.googleapis.com/token"
    private static let googleUserInfoURL = "https://openidconnect.googleapis.com/v1/userinfo"
    private static let microsoftAuthURL = "https://login.microsoftonline.com/common/oauth2/v2.0/authorize"
    private static let microsoftTokenURL = "https://login.microsoftonline.com/common/oauth2/v2.0/token"
    private static let microsoftMeURL = "https://graph.microsoft.com/v1.0/me?$select=mail,userPrincipalName,displayName"
    private static let googleScopes = "openid email profile https://mail.google.com/"
    private static let microsoftScopes = "offline_access openid email profile https://outlook.office.com/IMAP.AccessAsUser.All https://outlook.office.com/SMTP.Send https://graph.microsoft.com/User.Read"
    private static let context = OAuthPresentationContext()

    static func clientID(for provider: MailProvider) throws -> String {
        let key: String
        switch provider {
        case .gmail:
            key = googleClientIDKey
        case .outlook:
            key = microsoftClientIDKey
        default:
            throw OAuthError.notConfigured("One-tap sign-in is available for Google and Outlook accounts.")
        }
        let value = ApiKeyManager.shared.get(key: key)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !value.isEmpty else {
            switch provider {
            case .gmail:
                throw OAuthError.notConfigured("Google sign-in is not set up yet. Add a Google OAuth client ID to use one-tap sign-in.")
            case .outlook:
                throw OAuthError.notConfigured("Microsoft sign-in is not set up yet. Add a Microsoft OAuth client ID to use one-tap sign-in.")
            default:
                throw OAuthError.notConfigured("One-tap sign-in is available for Google and Outlook accounts.")
            }
        }
        return value
    }

    @MainActor
    static func signIn(provider: MailProvider) async throws -> OAuthTokenSet {
        let clientID = try clientID(for: provider)
        let verifier = makeCodeVerifier()
        let challenge = makeCodeChallenge(from: verifier)
        let state = UUID().uuidString
        let redirectURI: String
        let callbackScheme: String

        switch provider {
        case .gmail:
            let reversed = reverseClientID(clientID)
            redirectURI = reversed + ":/oauth2redirect"
            callbackScheme = reversed
        case .outlook:
            redirectURI = microsoftRedirectURI
            callbackScheme = "lumenmail"
        default:
            throw OAuthError.notConfigured("One-tap sign-in is available for Google and Outlook accounts.")
        }

        let url = try authorizationURL(
            provider: provider,
            clientID: clientID,
            redirectURI: redirectURI,
            challenge: challenge,
            state: state
        )
        let callback = try await startWebSession(url: url, callbackScheme: callbackScheme)
        guard let components = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              let query = components.queryItems else {
            throw OAuthError.message("Sign-in did not return an answer.")
        }
        let values = Dictionary(uniqueKeysWithValues: query.compactMap { item -> (String, String)? in
            guard let value = item.value else { return nil }
            return (item.name, value)
        })
        if let error = values["error"] {
            let description = values["error_description"] ?? error
            if error == "access_denied" { throw OAuthError.cancelled }
            throw OAuthError.message(description)
        }
        guard values["state"] == state else {
            throw OAuthError.message("Sign-in did not match this request. Try again.")
        }
        guard let code = values["code"], !code.isEmpty else {
            throw OAuthError.message("Sign-in did not return a code.")
        }

        var params: [String: String] = [
            "client_id": clientID,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirectURI,
            "code_verifier": verifier
        ]
        if provider == .outlook {
            params["scope"] = microsoftScopes
        }
        let tokenData = try await tokenRequest(provider: provider, params: params)
        return try await tokenSet(from: tokenData, provider: provider, clientID: clientID, previous: nil)
    }

    static func validAccessToken(for account: MailAccount) async throws -> String {
        guard let tokens = AccountCredentials.oauthTokens(for: account.id) else {
            throw MailServiceError.auth("Sign-in expired. Add the account again.")
        }
        if tokens.expiresAt > Date().addingTimeInterval(60), !tokens.accessToken.isEmpty {
            return tokens.accessToken
        }
        guard let refresh = tokens.refreshToken, !refresh.isEmpty else {
            throw MailServiceError.auth("Sign-in expired. Add the account again.")
        }
        let provider = MailProvider(rawValue: tokens.provider ?? "") ?? account.provider
        let clientID = try clientID(for: provider)
        var params: [String: String] = [
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": refresh
        ]
        if provider == .outlook {
            params["scope"] = microsoftScopes
        }
        let tokenData = try await tokenRequest(provider: provider, params: params)
        guard let access = tokenData["access_token"] as? String, !access.isEmpty else {
            throw MailServiceError.auth("Sign-in expired. Add the account again.")
        }
        let expiresIn = seconds(from: tokenData["expires_in"])
        let updated = OAuthTokenSet(
            accessToken: access,
            refreshToken: (tokenData["refresh_token"] as? String) ?? refresh,
            expiresAt: Date().addingTimeInterval(expiresIn),
            email: tokens.email,
            displayName: tokens.displayName,
            provider: tokens.provider
        )
        try? AccountCredentials.saveOAuthTokens(updated, for: account.id)
        return access
    }

    // MARK: - Request building

    private static func authorizationURL(
        provider: MailProvider,
        clientID: String,
        redirectURI: String,
        challenge: String,
        state: String
    ) throws -> URL {
        let base = provider == .gmail ? googleAuthURL : microsoftAuthURL
        guard var components = URLComponents(string: base) else {
            throw OAuthError.message("Could not start sign-in.")
        }
        var items = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: provider == .gmail ? googleScopes : microsoftScopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        if provider == .gmail {
            items.append(URLQueryItem(name: "access_type", value: "offline"))
            items.append(URLQueryItem(name: "prompt", value: "consent"))
        } else {
            items.append(URLQueryItem(name: "response_mode", value: "query"))
            items.append(URLQueryItem(name: "prompt", value: "select_account"))
        }
        components.queryItems = items
        guard let url = components.url else {
            throw OAuthError.message("Could not start sign-in.")
        }
        return url
    }

    @MainActor
    private static func startWebSession(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let holder = OAuthSessionHolder()
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callbackURL, error in
                holder.session = nil
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: OAuthError.cancelled)
                    return
                }
                if let error {
                    continuation.resume(throwing: OAuthError.message(error.localizedDescription))
                    return
                }
                guard let callbackURL else {
                    continuation.resume(throwing: OAuthError.message("Sign-in did not finish."))
                    return
                }
                continuation.resume(returning: callbackURL)
            }
            holder.session = session
            session.presentationContextProvider = context
            session.prefersEphemeralWebBrowserSession = false
            if !session.start() {
                holder.session = nil
                continuation.resume(throwing: OAuthError.message("Could not open the sign-in page."))
            }
        }
    }

    private static func tokenRequest(provider: MailProvider, params: [String: String]) async throws -> [String: Any] {
        let endpoint = provider == .gmail ? googleTokenURL : microsoftTokenURL
        guard let url = URL(string: endpoint) else {
            throw OAuthError.message("Could not finish sign-in.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(formEncoded(params).utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw OAuthError.message("Could not reach \(provider.title) to finish sign-in. Check your connection and try again.")
        }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let detail = (json["error_description"] as? String) ?? (json["error"] as? String) ?? "Sign-in failed."
            if (json["error"] as? String) == "invalid_grant" {
                throw OAuthError.message("Sign-in expired. Try signing in again.")
            }
            throw OAuthError.message(detail)
        }
        return json
    }

    private static func tokenSet(
        from data: [String: Any],
        provider: MailProvider,
        clientID: String,
        previous: OAuthTokenSet?
    ) async throws -> OAuthTokenSet {
        guard let access = data["access_token"] as? String, !access.isEmpty else {
            throw OAuthError.message("\(provider.title) did not return a sign-in. Try again.")
        }
        let claims = decodeJWTClaims(data["id_token"] as? String)
        var email = (claims["email"] as? String) ?? (claims["preferred_username"] as? String) ?? previous?.email ?? ""
        var name = (claims["name"] as? String) ?? previous?.displayName
        if email.isEmpty {
            let profile = try await fetchProfile(provider: provider, accessToken: access)
            email = profile.email
            name = profile.name ?? name
        }
        guard !email.isEmpty else {
            throw OAuthError.message("Could not read the email address from \(provider.title).")
        }
        return OAuthTokenSet(
            accessToken: access,
            refreshToken: (data["refresh_token"] as? String) ?? previous?.refreshToken,
            expiresAt: Date().addingTimeInterval(seconds(from: data["expires_in"])),
            email: email,
            displayName: name,
            provider: provider.rawValue
        )
    }

    private static func fetchProfile(provider: MailProvider, accessToken: String) async throws -> (email: String, name: String?) {
        let endpoint = provider == .gmail ? googleUserInfoURL : microsoftMeURL
        guard let url = URL(string: endpoint) else {
            throw OAuthError.message("Could not read the email address from \(provider.title).")
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw OAuthError.message("Could not read the email address from \(provider.title).")
        }
        if provider == .gmail {
            return ((json["email"] as? String) ?? "", json["name"] as? String)
        }
        let email = (json["mail"] as? String) ?? (json["userPrincipalName"] as? String) ?? ""
        return (email, json["displayName"] as? String)
    }

    // MARK: - PKCE and encoding

    private static func makeCodeVerifier() -> String {
        let allowed = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        var generator = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in allowed[Int.random(in: 0..<allowed.count, using: &generator)] })
    }

    private static func makeCodeChallenge(from verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func reverseClientID(_ clientID: String) -> String {
        clientID.split(separator: ".").reversed().joined(separator: ".")
    }

    private static func decodeJWTClaims(_ token: String?) -> [String: Any] {
        guard let token else { return [:] }
        let parts = token.split(separator: ".")
        guard parts.count > 1 else { return [:] }
        var base64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return json
    }

    private static func seconds(from value: Any?) -> TimeInterval {
        if let number = value as? Double { return max(60, number) }
        if let number = value as? Int { return max(60, TimeInterval(number)) }
        if let text = value as? String, let number = Double(text) { return max(60, number) }
        return 3600
    }

    private static func formEncoded(_ params: [String: String]) -> String {
        params.map { key, value in
            "\(percentEncode(key))=\(percentEncode(value))"
        }.joined(separator: "&")
    }

    private static func percentEncode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=?/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
