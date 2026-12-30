//
//  Theme.swift
//  LumenMail
//
//  A calm palette for a low-stimulation inbox: warm paper, soft sage, few strong
//  accents, and gentle contrast in both light and dark mode.
//

import SwiftUI
import UIKit

enum Theme {
    // Brand colors, muted for a calmer screen.
    static let forest = Color(red: 0.118, green: 0.302, blue: 0.247)
    static let forestDeep = Color(red: 0.086, green: 0.235, blue: 0.192)
    static let cream = Color(red: 0.976, green: 0.961, blue: 0.925)
    static let gold = Color(red: 0.878, green: 0.749, blue: 0.502)

    static let accent = Color("AccentColor")

    static let canvas = Color(
        light: UIColor.lumen(247, 245, 239),
        dark: UIColor.lumen(16, 21, 19)
    )

    static let card = Color(
        light: UIColor.lumen(255, 255, 255),
        dark: UIColor.lumen(24, 30, 27)
    )

    static let cardStroke = Color(
        light: UIColor.lumen(232, 227, 217),
        dark: UIColor.lumen(42, 53, 48)
    )

    static let aiSurface = Color(
        light: UIColor.lumen(238, 243, 239),
        dark: UIColor.lumen(24, 37, 31)
    )

    static let aiStroke = Color(
        light: UIColor.lumen(214, 226, 217),
        dark: UIColor.lumen(46, 70, 59)
    )

    static let clay = Color(
        light: UIColor.lumen(168, 102, 74),
        dark: UIColor.lumen(224, 161, 132)
    )

    static let goldInk = Color(
        light: UIColor.lumen(128, 101, 48),
        dark: UIColor.lumen(216, 192, 138)
    )

    static let divider = Color(
        light: UIColor.lumen(234, 229, 219),
        dark: UIColor.lumen(41, 51, 46)
    )

    private static let avatarPalette: [Color] = [
        Color(red: 0.24, green: 0.42, blue: 0.36),
        Color(red: 0.58, green: 0.43, blue: 0.25),
        Color(red: 0.29, green: 0.40, blue: 0.52),
        Color(red: 0.52, green: 0.33, blue: 0.37),
        Color(red: 0.42, green: 0.36, blue: 0.54),
        Color(red: 0.20, green: 0.45, blue: 0.46),
        Color(red: 0.45, green: 0.38, blue: 0.28)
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
