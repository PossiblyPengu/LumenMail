//
//  Components.swift
//  LumenMail
//
//  Shared pieces of the editorial language: one screen heading, one eyebrow
//  label, one card surface, and quiet empty states.
//

import SwiftUI

struct AvatarView: View {
    let person: Person
    var size: CGFloat = 40

    var body: some View {
        let seed = person.email.isEmpty ? person.name : person.email
        Text(person.initials)
            .font(.system(size: size * 0.34, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.avatarColor(for: seed), in: Circle())
            .overlay(
                Circle()
                    .stroke(Color.black.opacity(0.06), lineWidth: Theme.hairline)
            )
            .accessibilityHidden(true)
    }
}

struct MarkdownText: View {
    let text: String

    var body: some View {
        if let attributed = try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attributed)
        } else {
            Text(text)
        }
    }
}

struct WarningBanner: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(Theme.clay)
            Text(text)
                .font(.caption)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.clay.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.clay.opacity(0.20), lineWidth: Theme.hairline)
        )
    }
}

struct EmptyFolderView: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
                    .background(Circle().fill(Theme.aiSurface))
                    .frame(width: 68, height: 68)
                Image(systemName: icon)
                    .font(.system(size: 25, weight: .regular))
                    .foregroundStyle(Theme.accent)
            }
            VStack(spacing: 6) {
                Text(title)
                    .font(Theme.serif(.title2, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.ink)
                Text(message)
                    .font(.subheadline)
                    .lineSpacing(3)
                    .foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .padding(.horizontal, 28)
    }
}

struct SectionLabel: View {
    @AppStorage(CalmKeys.showCounts) private var showCounts = true

    let text: String
    var count: Int? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text(text.uppercased())
                .font(.system(.caption2, weight: .semibold))
                .tracking(1.4)
                .foregroundStyle(Theme.inkSoft)
            if let count, showCounts {
                Text("\(count)")
                    .font(.system(.caption2, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .overlay(
                        Capsule().stroke(Theme.cardStroke, lineWidth: Theme.hairline)
                    )
            }
        }
    }
}

/// One large serif heading with a small uppercase eyebrow above it.
struct ScreenHeader: View {
    let eyebrow: String?
    let title: String
    var subtitle: String? = nil

    init(eyebrow: String? = nil, title: String, subtitle: String? = nil) {
        self.eyebrow = eyebrow
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let eyebrow, !eyebrow.isEmpty {
                Text(eyebrow.uppercased())
                    .font(.system(.caption2, weight: .semibold))
                    .tracking(1.6)
                    .foregroundStyle(Theme.accent)
            }
            Text(title)
                .font(Theme.display(.largeTitle, weight: .semibold))
                .tracking(-0.6)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .lineSpacing(3)
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// A rounded card on the page: white surface, one hairline, a hint of depth.
    func cardSurface(cornerRadius: CGFloat = Theme.cardRadius) -> some View {
        self
            .background(Theme.card, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: Theme.hairline)
            )
            .shadow(color: Theme.cardShadow, radius: 12, x: 0, y: 2)
    }

    func settingsCard() -> some View {
        self
            .padding(Theme.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(cornerRadius: Theme.cardRadius)
    }
}
