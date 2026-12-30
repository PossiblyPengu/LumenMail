//
//  Theme.swift
//  LumenMail
//

import SwiftUI
import UIKit

enum Theme {
    // Brand constants taken from the Lumen Mail icon.
    static let forest = Color(red: 0.047, green: 0.231, blue: 0.176)
    static let forestDeep = Color(red: 0.031, green: 0.157, blue: 0.118)
    static let cream = Color(red: 0.973, green: 0.949, blue: 0.878)
    static let gold = Color(red: 0.925, green: 0.780, blue: 0.463)

    static let accent = Color("AccentColor")

    static let canvas = Color(
        light: UIColor.lumen(246, 243, 236),
        dark: UIColor.lumen(13, 18, 16)
    )

    static let card = Color(
        light: UIColor.lumen(255, 255, 255),
        dark: UIColor.lumen(23, 30, 27)
    )

    static let cardStroke = Color(
        light: UIColor.lumen(230, 224, 211),
        dark: UIColor.lumen(43, 55, 49)
    )

    static let aiSurface = Color(
        light: UIColor.lumen(234, 243, 237),
        dark: UIColor.lumen(21, 37, 31)
    )

    static let aiStroke = Color(
        light: UIColor.lumen(203, 222, 208),
        dark: UIColor.lumen(42, 68, 57)
    )

    static let clay = Color(
        light: UIColor.lumen(176, 77, 44),
        dark: UIColor.lumen(240, 150, 116)
    )

    static let goldInk = Color(
        light: UIColor.lumen(133, 96, 20),
        dark: UIColor.lumen(231, 197, 116)
    )

    static let divider = Color(
        light: UIColor.lumen(232, 226, 214),
        dark: UIColor.lumen(39, 49, 44)
    )

    private static let avatarPalette: [Color] = [
        Color(red: 0.15, green: 0.42, blue: 0.33),
        Color(red: 0.71, green: 0.45, blue: 0.14),
        Color(red: 0.21, green: 0.40, blue: 0.61),
        Color(red: 0.63, green: 0.28, blue: 0.34),
        Color(red: 0.41, green: 0.32, blue: 0.59),
        Color(red: 0.10, green: 0.47, blue: 0.51),
        Color(red: 0.48, green: 0.38, blue: 0.24)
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
