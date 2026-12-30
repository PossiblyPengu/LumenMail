//
//  CalmDisplayView.swift
//  LumenMail
//
//  A few plain choices for how Lumen Mail looks and moves. Every choice
//  applies across the whole app and is remembered between launches.
//

import SwiftUI

struct CalmDisplayView: View {
    @AppStorage(CalmKeys.textSize) private var textSizeRaw = CalmTextSize.standard.rawValue
    @AppStorage(CalmKeys.softPalette) private var softPalette = false
    @AppStorage(CalmKeys.animations) private var animations = true
    @AppStorage(CalmKeys.showCounts) private var showCounts = true
    @AppStorage(CalmKeys.inboxBatch) private var inboxBatch = 3

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    textSizeCard
                    colorCard
                    motionCard
                    inboxCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
        }
        .navigationTitle("Calm display")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Text size

    private var textSizeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader(icon: "textformat.size", title: "Text size")

            Text("Changes text across the whole app.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                ForEach(CalmTextSize.allCases) { option in
                    textSizeRow(option)
                }
            }

            Text("This is how your email will look.")
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.canvas.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.cardStroke, lineWidth: 1)
                )
        }
        .settingsCard()
    }

    private func textSizeRow(_ option: CalmTextSize) -> some View {
        let selected = textSizeRaw == option.rawValue
        return Button {
            textSizeRaw = option.rawValue
        } label: {
            HStack {
                Text(option.title)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.canvas.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? Theme.accent.opacity(0.45) : Theme.cardStroke, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    // MARK: - Colors

    private var colorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader(icon: "circle.lefthalf.filled", title: "Colors")

            Toggle(isOn: $softPalette) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Softer colors")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("A lower-contrast palette, easier on the eyes.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.accent)
        }
        .settingsCard()
    }

    // MARK: - Motion and counts

    private var motionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader(icon: "waveform.path", title: "Motion and counts")

            Toggle(isOn: $animations) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Animations")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Turn off slides and fades.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.accent)

            Divider()

            Toggle(isOn: $showCounts) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show counts")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Hide how many emails need a reply or can wait.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.accent)
        }
        .settingsCard()
    }

    // MARK: - Inbox length

    private var inboxCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader(icon: "tray", title: "Inbox length")

            Text("Emails shown before Show more.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Emails shown before Show more", selection: $inboxBatch) {
                ForEach(CalmInboxBatch.allCases) { batch in
                    Text("\(batch.rawValue)").tag(batch.rawValue)
                }
            }
            .pickerStyle(.segmented)

            Text("The rest stay folded below.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .settingsCard()
    }

    // MARK: - Helpers

    private func cardHeader(icon: String, title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
            Text(title)
                .font(.headline)
            Spacer()
        }
    }
}
