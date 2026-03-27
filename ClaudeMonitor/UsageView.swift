//
//  UsageView.swift
//  ClaudeMonitor
//

import SwiftUI

struct UsageView: View {
    @Environment(UsageService.self) var service
    @State private var refreshTimer: Timer?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .foregroundStyle(.purple)
                Text("Claude Usage")
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            if let error = service.error {
                // Error state
                VStack(alignment: .leading, spacing: 8) {
                    Label("Error", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            } else {
                // Usage sections
                VStack(alignment: .leading, spacing: 16) {
                    usageSection(
                        title: "5-Hour Window",
                        icon: "clock",
                        pct: service.fiveHourPct,
                        resetsAt: service.fiveHourResetsAt
                    )
                    usageSection(
                        title: "Weekly",
                        icon: "calendar",
                        pct: service.sevenDayPct,
                        resetsAt: service.sevenDayResetsAt
                    )
                }
                .padding(16)
            }

            Divider()

            // Footer
            HStack {
                if service.isLoading {
                    ProgressView()
                        .scaleEffect(0.6)
                        .frame(height: 14)
                } else if let updated = service.lastUpdated {
                    Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not loaded")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Refresh") {
                    Task { await service.refresh(force: true) }
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .disabled(service.isLoading)
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 280)
        .task {
            await service.refresh()
        }
        .onAppear {
            refreshTimer?.invalidate()
            refreshTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
                Task { await service.refresh() }
            }
        }
        .onDisappear {
            refreshTimer?.invalidate()
            refreshTimer = nil
        }
    }

    @ViewBuilder
    private func usageSection(title: String, icon: String, pct: Double, resetsAt: Date?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Spacer()
                Text("\(Int(pct.rounded()))%")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(tintColor(for: pct))
            }

            ProgressView(value: pct, total: 100)
                .tint(tintColor(for: pct))

            if let resetsAt = resetsAt {
                Text("Resets \(resetsAt, style: .relative)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func tintColor(for pct: Double) -> Color {
        if pct >= 90 { return .red }
        if pct >= 70 { return .orange }
        return .green
    }
}

#Preview {
    UsageView()
        .environment(UsageService())
}
