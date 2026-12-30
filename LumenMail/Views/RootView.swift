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
    @State private var selectedTab: AppTab = .inbox

    var body: some View {
        TabView(selection: $selectedTab) {
            InboxView(selectedTab: $selectedTab)
                .tabItem { Label("Inbox", systemImage: "tray.fill") }
                .badge(store.inboxUnreadCount)

            AssistantView()
                .tabItem { Label("Lumen", systemImage: "sparkles") }

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
        .tint(Theme.accent)
    }
}
