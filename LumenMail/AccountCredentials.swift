//
//  AccountCredentials.swift
//  LumenMail
//
//  Account passwords and OAuth tokens live in the keychain on this device
//  and nowhere else.
//

import Foundation
import Security

enum AccountCredentials {
    private static let service = "io.github.possiblypengu.lumenmail.account"
    private static let oauthService = "io.github.possiblypengu.lumenmail.account.oauth"

    static func save(_ password: String, for accountID: String) throws {
        try saveData(Data(password.utf8), service: service, accountID: accountID, failure: "Could not save the password on this iPhone.")
    }

    static func password(for accountID: String) -> String? {
        guard let data = readData(service: service, accountID: accountID) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func saveOAuthTokens(_ tokens: OAuthTokenSet, for accountID: String) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(tokens)
        try saveData(data, service: oauthService, accountID: accountID, failure: "Could not save the sign-in on this iPhone.")
    }

    static func oauthTokens(for accountID: String) -> OAuthTokenSet? {
        guard let data = readData(service: oauthService, accountID: accountID) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(OAuthTokenSet.self, from: data)
    }

    static func delete(for accountID: String) {
        deleteData(service: service, accountID: accountID)
        deleteData(service: oauthService, accountID: accountID)
    }

    private static func saveData(_ data: Data, service: String, accountID: String, failure: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID
        ]
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw MailServiceError.message(failure)
        }
    }

    private static func readData(service: String, accountID: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func deleteData(service: String, accountID: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID
        ]
        SecItemDelete(query as CFDictionary)
    }
}
