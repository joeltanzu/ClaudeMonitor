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

struct OAuthRefreshResponse: Codable {
    let accessToken: String
    let tokenType: String
    let expiresIn: Int?
    let refreshToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
    }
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
