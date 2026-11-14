//
//  AuthService.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/14.
//

import Foundation

/// APIから返ってくるアカウントデータ（サーバーの Account.to_dict() に対応）
struct Account: Decodable, Identifiable {
    let id: Int
    let dispName: String?
    let username: String
    let email: String?
    let iconUrl: String?
    let pinColor: String
    let textSize: Double
    let fontFamily: String

    enum CodingKeys: String, CodingKey {
        case id
        case dispName = "disp_name"
        case username, email, iconUrl, pinColor, textSize, fontFamily
    }
}

/// ログイン処理でのエラー
enum AuthError: LocalizedError {
    /// サーバーが返したエラーメッセージ（「パスワードが間違っています」など）
    case server(String)
    /// 想定外のレスポンス
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .server(let message): message
        case .invalidResponse: "サーバーから正しい応答がありませんでした"
        }
    }
}

/// アカウントの認証を担当するサービス
enum AuthService {
    private static let loginEndpoint = "https://www.sekilab.org/sakaki-map/api/login"

    /// POST /api/login に送るリクエストボディ
    private struct LoginRequest: Encodable {
        let username: String
        let password: String
    }

    /// 成功時のレスポンス { "message": ..., "user": {...} }
    private struct LoginResponse: Decodable {
        let user: Account
    }

    /// 失敗時のレスポンス { "error": ... }
    private struct ErrorResponse: Decodable {
        let error: String
    }

    /// ユーザー名とパスワードでログインし、アカウントデータを返す
    static func login(username: String, password: String) async throws -> Account {
        guard let url = URL(string: loginEndpoint) else { throw AuthError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            LoginRequest(username: username, password: password)
        )

        // 【一時回避】サーバーの証明書が期限切れのため、検証をバイパスするセッションを使用
        let (data, response) = try await InsecureURLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }

        guard (200..<300).contains(http.statusCode) else {
            // 400 / 401 のときはサーバーのメッセージをそのまま見せる
            if let body = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw AuthError.server(body.error)
            }
            throw AuthError.invalidResponse
        }

        return try JSONDecoder().decode(LoginResponse.self, from: data).user
    }
}
