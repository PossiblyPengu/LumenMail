//
//  LumenMailApp.swift
//  LumenMail
//

import SwiftUI

@main
struct LumenMailApp: App {
    @StateObject private var store = MailStore()

    init() {
        ReminderCenter.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
    }
}
