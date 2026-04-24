//
//  UsageService.swift
//  ClaudeMonitor
//

import Foundation
import Observation

enum UsageError: LocalizedError {
    case keychainNotFound
    case tokenExpired
    case refreshTokenExpired
    case decodingFailed
    case apiError(Int)

    var errorDescription: String? {
        switch self {
        case .keychainNotFound:
            return "Claude Code credentials not found.\nPlease log in via Claude Code first."
        case .tokenExpired:
            return "Token expired — refreshing automatically."
        case .refreshTokenExpired:
            return "Session fully expired. Run any Claude Code command to reconnect — we'll detect it automatically."
        case .decodingFailed:
            return "Failed to parse credentials."
        case .apiError(let code):
            if code == 401 {
                return "Auth error (\(code)). Click Re-authenticate\nto refresh your token silently."
            }
            return "API error \(code). Try again in a moment."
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
    var isReauthenticating: Bool = false
    var error: String?
    var isAuthError: Bool = false
    var hasLoaded: Bool = false

    var needsExternalReauth: Bool = false      // true when refresh_token itself is expired

    private var hasAttemptedReauth: Bool = false
    private var lastFailedAccessToken: String? // tracks which token caused the failure, for Keychain change-detection
    private var pendingPoll: DispatchWorkItem?
    private var lastAttempted: Date?
    private var retryAfter: Date?
    private var consecutive429s: Int = 0
    private let base429Backoff: TimeInterval = 300    // 5 min
    private let max429Backoff: TimeInterval  = 1800   // 30 min

    // In-memory token cache — survives Keychain write failures.
    // Refresh tokens are single-use (rotating); caching ensures we always
    // use the latest refresh token even if Keychain write fails.
    private var cachedAccessToken: String?
    private var cachedRefreshToken: String?
    private var cachedTokenExpiry: Date?

    init() {
        Task { await self.refresh() }
        // refresh() defers scheduleNextPoll() — chain is self-sustaining
    }

    private func basePollingInterval() -> TimeInterval {
        let pct = max(fiveHourPct, sevenDayPct)
        switch pct {
        case 80...: return 120    // near limit — 2 min
        case 50..<80: return 300  // mid — 5 min
        default:     return 600   // low — 10 min
        }
    }

    private func withJitter(_ interval: TimeInterval) -> TimeInterval {
        interval + interval * 0.10 * Double.random(in: -1...1)
    }

    private func scheduleNextPoll() {
        pendingPoll?.cancel()
        pendingPoll = nil

        let interval: TimeInterval
        if let ra = retryAfter, ra > Date() {
            interval = withJitter(ra.timeIntervalSinceNow.magnitude)
        } else if needsExternalReauth {
            interval = 60    // fast-poll Keychain waiting for user to run a claude command
        } else {
            interval = withJitter(basePollingInterval())
        }

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            Task { @MainActor in await self.refresh() }
        }
        pendingPoll = item
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: item)
    }

    func refresh(force: Bool = false) async {
        guard !isLoading else { return }
        if !force {
            if let ra = retryAfter, Date() < ra { return }
            if let last = lastAttempted, Date().timeIntervalSince(last) < 30 { return }
        }
        lastAttempted = Date()

        isLoading = true
        defer { isLoading = false }
        defer { scheduleNextPoll() }   // LIFO: fires after isLoading = false and all state is committed

        do {
            try await attemptFetchCycle()
            consecutive429s = 0        // reset backoff on success
        } catch {
            let errorIsAuth: Bool
            let errorNeedsExternal: Bool
            switch error {
            case UsageError.refreshTokenExpired:
                errorIsAuth = true; errorNeedsExternal = true
            case UsageError.tokenExpired, UsageError.apiError(401):
                errorIsAuth = true; errorNeedsExternal = false
            default:
                errorIsAuth = false; errorNeedsExternal = false
            }

            // If we're already in the needsExternalReauth state and nothing has changed
            // in Keychain yet, silently continue polling without updating error text (avoids flicker).
            if needsExternalReauth && errorNeedsExternal {
                return
            }

            if errorIsAuth && !hasAttemptedReauth {
                hasAttemptedReauth = true
                isReauthenticating = true
                defer { isReauthenticating = false }
                do {
                    // Read current credentials to get the refresh token
                    let jsonData = try await Task.detached(priority: .userInitiated) { [self] in
                        try self.readRawCredentialData()
                    }.value
                    let creds = try JSONDecoder().decode(OAuthCredentials.self, from: jsonData)
                    // Prefer in-memory cached refresh token — it's the most up-to-date
                    // (Keychain may still hold the old one if a prior write failed)
                    let refreshTokenToUse = cachedRefreshToken ?? creds.claudeAiOauth.refreshToken
                    // Directly call the OAuth token endpoint — no browser, no subprocess
                    let (newAccess, newRefresh, newExpiry) = try await refreshTokenDirectly(
                        refreshToken: refreshTokenToUse
                    )
                    let finalRefresh = newRefresh ?? refreshTokenToUse
                    // Cache in memory immediately — this is the source of truth going forward.
                    // Keychain write is best-effort; in-memory cache ensures subsequent cycles
                    // use the new (rotated) refresh token even if Keychain write fails.
                    self.cachedAccessToken = newAccess
                    self.cachedRefreshToken = finalRefresh
                    self.cachedTokenExpiry = newExpiry
                    // Persist new token to Keychain (best-effort)
                    try? await Task.detached(priority: .userInitiated) { [self] in
                        try self.updateKeychainCredentials(
                            accessToken: newAccess, refreshToken: finalRefresh, expiresAt: newExpiry
                        )
                    }.value
                    // Use the new token directly
                    let usage = try await fetchUsage(token: newAccess)
                    self.fiveHourPct = usage.fiveHour.utilization
                    self.sevenDayPct = usage.sevenDay.utilization
                    self.fiveHourResetsAt = parseDate(usage.fiveHour.resetsAt)
                    self.sevenDayResetsAt = parseDate(usage.sevenDay.resetsAt)
                    self.lastUpdated = Date()
                    self.retryAfter = nil
                    self.consecutive429s = 0
                    self.error = nil
                    self.isAuthError = false
                    self.needsExternalReauth = false
                    self.hasLoaded = true
                    self.hasAttemptedReauth = false
                } catch {
                    self.error = error.localizedDescription
                    self.isAuthError = true
                    if case UsageError.refreshTokenExpired = error {
                        self.needsExternalReauth = true
                        // Record the token that failed so polling can detect a Keychain change
                        self.lastFailedAccessToken = self.cachedAccessToken
                    }
                }
            } else {
                self.isAuthError = errorIsAuth
                self.needsExternalReauth = errorNeedsExternal
                if case UsageError.apiError(429) = error, let ra = retryAfter {
                    self.error = "Rate limited. Auto-retrying at \(ra.formatted(date: .omitted, time: .shortened))."
                } else {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    func reauthAndRefresh() async {
        guard !needsExternalReauth else { return }  // nothing we can do without user running claude
        hasAttemptedReauth = false
        await refresh(force: true)
    }

    private func attemptFetchCycle() async throws {
        // If we're waiting for the user to re-authenticate externally, check if Keychain
        // now has fresh credentials (i.e., the user ran a claude command that refreshed tokens).
        if needsExternalReauth {
            let jsonData = try await Task.detached(priority: .userInitiated) { [self] in
                try self.readRawCredentialData()
            }.value
            let creds = try JSONDecoder().decode(OAuthCredentials.self, from: jsonData)
            let oauth = creds.claudeAiOauth
            let expiry = Date(timeIntervalSince1970: Double(oauth.expiresAt) / 1000.0)

            guard oauth.accessToken != lastFailedAccessToken,
                  expiry > Date().addingTimeInterval(600) else {
                // Keychain unchanged — keep waiting
                throw UsageError.refreshTokenExpired
            }
            // Fresh credentials detected — update cache and proceed to fetch
            cachedAccessToken = oauth.accessToken
            cachedRefreshToken = oauth.refreshToken
            cachedTokenExpiry = expiry
            needsExternalReauth = false
            lastFailedAccessToken = nil
            hasAttemptedReauth = false
            isAuthError = false
            error = nil
        }

        // Use in-memory cached token if still valid (avoids re-reading stale Keychain entry
        // after a successful refresh where the Keychain write may have failed).
        let token: String
        if let cached = cachedAccessToken, let expiry = cachedTokenExpiry, expiry > Date().addingTimeInterval(600) {
            token = cached
        } else {
            let jsonData = try await Task.detached(priority: .userInitiated) { [self] in
                try self.readRawCredentialData()
            }.value
            let credentials = try JSONDecoder().decode(OAuthCredentials.self, from: jsonData)
            let oauth = credentials.claudeAiOauth
            let expiresAt = Date(timeIntervalSince1970: Double(oauth.expiresAt) / 1000.0)
            // Treat tokens expiring within 10 min as expired to avoid mid-use 401s
            if expiresAt < Date().addingTimeInterval(600) { throw UsageError.tokenExpired }
            token = oauth.accessToken
        }
        let usage = try await fetchUsage(token: token)

        self.fiveHourPct = usage.fiveHour.utilization
        self.sevenDayPct = usage.sevenDay.utilization
        self.fiveHourResetsAt = parseDate(usage.fiveHour.resetsAt)
        self.sevenDayResetsAt = parseDate(usage.sevenDay.resetsAt)
        self.lastUpdated = Date()
        self.retryAfter = nil
        self.error = nil
        self.isAuthError = false
        self.needsExternalReauth = false
        self.hasLoaded = true
        self.hasAttemptedReauth = false
    }

    private func refreshTokenDirectly(refreshToken: String) async throws -> (accessToken: String, refreshToken: String?, expiresAt: Date) {
        let url = URL(string: "https://api.anthropic.com/v1/oauth/token")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let clientId = "https://claude.ai/oauth/claude-code-client-metadata"
        guard
            let encodedToken = refreshToken.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
            let encodedClient = clientId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        else { throw UsageError.tokenExpired }
        let body = "grant_type=refresh_token&refresh_token=\(encodedToken)&client_id=\(encodedClient)"
        request.httpBody = body.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            // 400/401 from the OAuth endpoint means refresh_token is revoked/expired
            // — user must run a claude command to get new credentials.
            // 5xx or 0 = transient server error; fall back to regular tokenExpired so retry logic applies.
            if status == 400 || status == 401 {
                throw UsageError.refreshTokenExpired
            }
            throw UsageError.tokenExpired
        }
        let result = try JSONDecoder().decode(OAuthRefreshResponse.self, from: data)
        let expiresAt = Date().addingTimeInterval(Double(result.expiresIn ?? 54000))  // default 15h
        return (result.accessToken, result.refreshToken, expiresAt)
    }

    private nonisolated func updateKeychainCredentials(accessToken: String, refreshToken: String, expiresAt: Date) throws {
        // Find the account name attached to the existing Keychain item
        let infoProcess = Process()
        infoProcess.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        infoProcess.arguments = ["find-generic-password", "-s", "Claude Code-credentials"]
        let infoPipe = Pipe()
        infoProcess.standardOutput = infoPipe
        infoProcess.standardError = infoPipe
        try? infoProcess.run()
        infoProcess.waitUntilExit()
        let output = String(data: infoPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        // Output contains a line like:  "acct"<blob>="some_account"
        let acct: String
        if let range = output.range(of: #""acct"<blob>="([^"]*)"#, options: .regularExpression),
           let inner = output[range].split(separator: "=").last {
            acct = String(inner).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        } else {
            acct = ""
        }

        let expiresAtMs = Int(expiresAt.timeIntervalSince1970 * 1000)
        let json = "{\"claudeAiOauth\":{\"accessToken\":\"\(accessToken)\",\"refreshToken\":\"\(refreshToken)\",\"expiresAt\":\(expiresAtMs)}}"

        let writeProcess = Process()
        writeProcess.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        writeProcess.arguments = ["add-generic-password", "-s", "Claude Code-credentials", "-a", acct, "-w", json, "-U"]
        writeProcess.standardOutput = Pipe()
        writeProcess.standardError = Pipe()
        try? writeProcess.run()
        writeProcess.waitUntilExit()
        // Non-fatal if write fails — in-memory token still works for this session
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
            if httpResponse.statusCode == 429 {
                consecutive429s += 1
                let headerSecs = httpResponse.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                let backoffSecs: TimeInterval
                if let h = headerSecs {
                    backoffSecs = h
                } else {
                    let exp = pow(2.0, Double(consecutive429s - 1))
                    backoffSecs = min(base429Backoff * exp, max429Backoff)  // 5→10→20→30min
                }
                self.retryAfter = Date().addingTimeInterval(backoffSecs)
            }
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
