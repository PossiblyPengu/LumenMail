//
//  CalmDisplay.swift
//  LumenMail
//
//  One place for the display choices that make the whole app easier on the
//  eyes and head: text size, a softer palette, less motion, and fewer numbers.
//

import SwiftUI

enum CalmKeys {
    static let textSize = "calm.textSize"
    static let softPalette = "calm.softPalette"
    static let animations = "calm.animations"
    static let showCounts = "calm.showCounts"
    static let inboxBatch = "calm.inboxBatch"
}

enum CalmTextSize: String, CaseIterable, Identifiable {
    case small
    case standard
    case large
    case largest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "Small"
        case .standard: return "Default"
        case .large: return "Large"
        case .largest: return "Largest"
        }
    }

    var dynamicTypeSize: DynamicTypeSize {
        switch self {
        case .small: return .small
        case .standard: return .large
        case .large: return .xLarge
        case .largest: return .xxxLarge
        }
    }
}

enum CalmInboxBatch: Int, CaseIterable, Identifiable {
    case one = 1
    case three = 3
    case five = 5
    case ten = 10

    var id: Int { rawValue }
}

enum Calm {
    static var animationsEnabled: Bool {
        UserDefaults.standard.object(forKey: CalmKeys.animations) as? Bool ?? true
    }

    static func animate(_ body: @escaping () -> Void) {
        if animationsEnabled {
            withAnimation(.easeInOut(duration: 0.2)) { body() }
        } else {
            body()
        }
    }

    static func animateScroll(_ body: @escaping () -> Void) {
        if animationsEnabled {
            withAnimation(.easeOut(duration: 0.25)) { body() }
        } else {
            body()
        }
    }
}

private struct CalmDisplayModifier: ViewModifier {
    @AppStorage(CalmKeys.textSize) private var textSizeRaw = CalmTextSize.standard.rawValue
    @AppStorage(CalmKeys.softPalette) private var softPalette = false
    @AppStorage(CalmKeys.animations) private var animations = true

    func body(content: Content) -> some View {
        content
            .dynamicTypeSize(textSize.dynamicTypeSize)
            .saturation(softPalette ? 0.72 : 1)
            .contrast(softPalette ? 0.86 : 1)
            .transaction { transaction in
                if !animations {
                    transaction.disablesAnimations = true
                }
            }
    }

    private var textSize: CalmTextSize {
        CalmTextSize(rawValue: textSizeRaw) ?? .standard
    }
}

extension View {
    func calmDisplay() -> some View {
        modifier(CalmDisplayModifier())
    }
}
