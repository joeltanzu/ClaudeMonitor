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
            Group {
                if service.hasLoaded && service.error == nil {
                    Text("\(Int(service.fiveHourPct))%")
                        .monospacedDigit()
                        .foregroundStyle(menuBarColor)
                } else {
                    Text("–")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarColor: Color {
        guard service.hasLoaded else { return .secondary }
        guard service.error == nil else { return .secondary }
        if service.fiveHourPct >= 90 { return .red }
        if service.fiveHourPct >= 70 { return .orange }
        return .green
    }
}
