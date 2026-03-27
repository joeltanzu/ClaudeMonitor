//
//  Models.swift
//  ClaudeMonitor
//

import Foundation

struct OAuthCredentials: Codable {
    let claudeAiOauth: ClaudeOAuth
}

struct ClaudeOAuth: Codable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Int64  // milliseconds since epoch
}

struct UsageWindow: Codable {
    let utilization: Double
    let resetsAt: String?

    enum CodingKeys: String, CodingKey {
        case utilization
        case resetsAt = "resets_at"
    }
}

struct UsageResponse: Codable {
    let fiveHour: UsageWindow
    let sevenDay: UsageWindow

    enum CodingKeys: String, CodingKey {
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
    }
}
