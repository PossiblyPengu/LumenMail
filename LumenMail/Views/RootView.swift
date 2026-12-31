//
//  RootView.swift
//  LumenMail
//

import SwiftUI

enum AppTab: Hashable {
    case inbox
    case assistant
    case settings
}

struct RootView: View {
    @EnvironmentObject private var store: MailStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: AppTab = .inbox

    var body: some View {
        Group {
            if store.accounts.isEmpty {
                WelcomeView()
            } else {
                TabView(selection: $selectedTab) {
                    InboxView()
                        .tabItem { Label("Inbox", systemImage: "tray.fill") }

                    AssistantView()
                        .tabItem { Label("Ask", systemImage: "sparkles") }

                    SettingsView()
                        .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                }
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    await store.quietSyncLoop()
                }
            }
        }
        .tint(Theme.accent)
        .calmDisplay()
    }
}
