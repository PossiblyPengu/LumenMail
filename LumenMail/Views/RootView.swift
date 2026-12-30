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
    @State private var selectedTab: AppTab = .inbox

    var body: some View {
        TabView(selection: $selectedTab) {
            InboxView()
                .tabItem { Label("Inbox", systemImage: "tray.fill") }

            AssistantView()
                .tabItem { Label("Ask", systemImage: "sparkles") }

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
        .tint(Theme.accent)
        .calmDisplay()
    }
}
