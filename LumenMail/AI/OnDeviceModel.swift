//
//  OnDeviceModel.swift
//  LumenMail
//
//  Apple's free on-device language model (Foundation Models, iOS 26+). Used
//  automatically when Apple Intelligence is available on the iPhone; every
//  caller falls back to the built-in rules if it is not.
//

import Foundation
import FoundationModels

enum OnDeviceModel {
    static var isAvailable: Bool {
        SystemLanguageModel.default.isAvailable
    }

    static func complete(system: String, user: String, maxTokens: Int) async throws -> String {
        guard isAvailable else {
            throw AIProviderError("Apple Intelligence is not available on this iPhone.")
        }
        let session = LanguageModelSession(instructions: system)
        let response = try await session.respond(
            to: user,
            options: GenerationOptions(temperature: 0.35, maximumResponseTokens: maxTokens)
        )
        let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw AIProviderError("Apple Intelligence returned an empty response.")
        }
        return text
    }
}
