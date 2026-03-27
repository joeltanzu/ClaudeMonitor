//
//  ClaudeMonitorApp.swift
//  ClaudeMonitor
//

import SwiftUI

@main
struct ClaudeMonitorApp: App {
    @State private var service = UsageService()

    var body: some Scene {
        MenuBarExtra {
            UsageView()
                .environment(service)
        } label: {
            Image(systemName: "gauge.with.dots.needle.67percent")
        }
        .menuBarExtraStyle(.window)
    }
}
