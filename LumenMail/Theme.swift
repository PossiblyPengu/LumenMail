//
//  Theme.swift
//  LumenMail
//
//  The shared design language: a crisp editorial page of near-white canvas and
//  deep charcoal ink, one muted moss accent, a warm clay highlight, precise
//  hairlines, large serif headings over clean sans body text, and rounded cards
//  with only a hint of depth. Still calm: few strong colors, gentle contrast.
//

import SwiftUI
import UIKit

enum Theme {
    // MARK: - Palette

    /// Primary fill for buttons and marks: deep charcoal in light mode, near-white in dark.
    static let forest = Color(
        light: UIColor.lumen(30, 32, 27),
        dark: UIColor.lumen(238, 236, 228)
    )

    static let forestDeep = Color(
        light: UIColor.lumen(19, 21, 17),
        dark: UIColor.lumen(248, 246, 240)
    )

    /// Label color for anything drawn on `forest`.
    static let cream = Color(
        light: UIColor.lumen(250, 248, 243),
        dark: UIColor.lumen(22, 24, 19)
    )

    /// The warm clay highlight, used sparingly for marks and warnings.
    static let gold = Color(
        light: UIColor.lumen(204, 132, 94),
        dark: UIColor.lumen(190, 114, 76)
    )

    /// One muted moss, the only chromatic accent in the app.
    static let accent = Color("AccentColor")

    /// Deep charcoal ink for headings and body text.
    static let ink = Color(
        light: UIColor.lumen(27, 29, 25),
        dark: UIColor.lumen(240, 238, 231)
    )

    /// Quiet ink for secondary lines.
    static let inkSoft = Color(
        light: UIColor.lumen(112, 116, 105),
        dark: UIColor.lumen(154, 158, 146)
    )

    static let canvas = Color(
        light: UIColor.lumen(251, 250, 247),
        dark: UIColor.lumen(17, 18, 15)
    )

    static let card = Color(
        light: UIColor.lumen(255, 255, 255),
        dark: UIColor.lumen(24, 26, 22)
    )

    static let cardStroke = Color(
        light: UIColor.lumen(231, 229, 222),
        dark: UIColor.lumen(45, 48, 42)
    )

    static let aiSurface = Color(
        light: UIColor.lumen(244, 245, 239),
        dark: UIColor.lumen(22, 26, 21)
    )

    static let aiStroke = Color(
        light: UIColor.lumen(223, 227, 215),
        dark: UIColor.lumen(46, 53, 44)
    )

    static let clay = Color(
        light: UIColor.lumen(178, 100, 60),
        dark: UIColor.lumen(219, 155, 120)
    )

    static let goldInk = Color(
        light: UIColor.lumen(158, 88, 52),
        dark: UIColor.lumen(226, 167, 137)
    )

    static let divider = Color(
        light: UIColor.lumen(237, 236, 230),
        dark: UIColor.lumen(40, 43, 37)
    )

    // MARK: - Metrics

    /// Hairline borders stay a single precise line everywhere.
    static let hairline: CGFloat = 1
    static let cardRadius: CGFloat = 20
    static let panelRadius: CGFloat = 24
    static let cardPadding: CGFloat = 18
    static let screenPadding: CGFloat = 20

    static let cardShadow = Color.black.opacity(0.045)

    // MARK: - Type

    /// Large serif display headings, paired with clean sans body text.
    static func display(_ style: Font.TextStyle = .largeTitle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif, weight: weight)
    }

    static func serif(_ style: Font.TextStyle = .title2, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif, weight: weight)
    }

    static func sans(_ style: Font.TextStyle = .body, weight: Font.Weight = .regular) -> Font {
        .system(style, weight: weight)
    }

    // MARK: - Avatars

    private static let avatarPalette: [Color] = [
        Color(red: 0.33, green: 0.40, blue: 0.31),
        Color(red: 0.68, green: 0.45, blue: 0.31),
        Color(red: 0.32, green: 0.37, blue: 0.42),
        Color(red: 0.45, green: 0.37, blue: 0.29),
        Color(red: 0.42, green: 0.43, blue: 0.34),
        Color(red: 0.53, green: 0.36, blue: 0.34),
        Color(red: 0.30, green: 0.41, blue: 0.39)
    ]

    static func avatarColor(for seed: String) -> Color {
        var hash: UInt64 = 5381
        for scalar in seed.lowercased().unicodeScalars {
            hash = (hash &* 33) &+ UInt64(scalar.value)
        }
        return avatarPalette[Int(hash % UInt64(avatarPalette.count))]
    }

    static var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }
}

private extension UIColor {
    static func lumen(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: alpha)
    }
}

extension Color {
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

extension Date {
    var mailTimestamp: String {
        let calendar = Calendar.current
        let now = Date()
        if calendar.isDateInToday(self) {
            let seconds = max(0, now.timeIntervalSince(self))
            if seconds < 60 { return "Now" }
            if seconds < 3600 { return "\(Int(seconds / 60))m" }
            return "\(Int(seconds / 3600))h"
        }
        if calendar.isDateInYesterday(self) { return "Yesterday" }
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: self),
            to: calendar.startOfDay(for: now)
        ).day ?? 0
        if days >= 0 && days < 7 {
            return formatted(.dateTime.weekday(.abbreviated))
        }
        return formatted(.dateTime.month(.abbreviated).day())
    }

    var fullMailTimestamp: String {
        formatted(date: .abbreviated, time: .shortened)
    }
}
