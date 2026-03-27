//
//  UsageService.swift
//  ClaudeMonitor
//

import Foundation
import Observation

enum UsageError: LocalizedError {
    case keychainNotFound
    case tokenExpired
    case decodingFailed
    case apiError(Int)

    var errorDescription: String? {
        switch self {
        case .keychainNotFound:
            return "Claude Code credentials not found.\nPlease log in via Claude Code first."
        case .tokenExpired:
            return "Token expired — run any Claude Code\ncommand to refresh, then click Refresh."
        case .decodingFailed:
            return "Failed to parse credentials."
        case .apiError(let code):
            return "API error \(code).\nTry running a Claude Code command to refresh your token."
        }
    }
}

@MainActor
@Observable
class UsageService {
    var fiveHourPct: Double = 0
    var sevenDayPct: Double = 0
    var fiveHourResetsAt: Date?
    var sevenDayResetsAt: Date?
    var lastUpdated: Date?
    var isLoading: Bool = false
    var error: String?

    func refresh(force: Bool = false) async {
        guard !isLoading else { return }
        if !force, let last = lastUpdated, Date().timeIntervalSince(last) < 30 { return }

        isLoading = true
        defer { isLoading = false }

        do {
            let jsonData = try await Task.detached(priority: .userInitiated) { [self] in
                try self.readRawCredentialData()
            }.value
            let credentials = try JSONDecoder().decode(OAuthCredentials.self, from: jsonData)
            let oauth = credentials.claudeAiOauth
            let expiresAt = Date(timeIntervalSince1970: Double(oauth.expiresAt) / 1000.0)
            if expiresAt < Date() { throw UsageError.tokenExpired }
            let token = oauth.accessToken
            let usage = try await fetchUsage(token: token)

            self.fiveHourPct = usage.fiveHour.utilization
            self.sevenDayPct = usage.sevenDay.utilization
            self.fiveHourResetsAt = parseDate(usage.fiveHour.resetsAt)
            self.sevenDayResetsAt = parseDate(usage.sevenDay.resetsAt)
            self.lastUpdated = Date()
            self.error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    // nonisolated: runs the blocking subprocess off the main actor.
    // Returns raw JSON Data; decoding happens on the main actor in refresh().
    private nonisolated func readRawCredentialData() throws -> Data {
        // Use the `security` CLI to avoid Keychain ACL restrictions that block
        // direct SecItemCopyMatching calls from apps other than the claude binary.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()  // suppress stderr noise

        do {
            try process.run()
        } catch {
            throw UsageError.keychainNotFound
        }
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw UsageError.keychainNotFound
        }

        let rawData = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let jsonString = String(data: rawData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              let jsonData = jsonString.data(using: .utf8) else {
            throw UsageError.decodingFailed
        }
        return jsonData
    }

    private func fetchUsage(token: String) async throws -> UsageResponse {
        let url = URL(string: "https://api.anthropic.com/api/oauth/usage")!
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw UsageError.decodingFailed
        }

        guard httpResponse.statusCode == 200 else {
            throw UsageError.apiError(httpResponse.statusCode)
        }

        return try JSONDecoder().decode(UsageResponse.self, from: data)
    }

    private func parseDate(_ string: String?) -> Date? {
        guard let string = string else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }
}
