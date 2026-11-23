//
//  AuthService.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/14.
//

import Foundation

/// APIから返ってくるアカウントデータ（サーバーの Account.to_dict() に対応）。
/// ログイン状態を端末に残すため、保存できるよう Codable にしている
struct Account: Codable, Identifiable {
    /// ログイン中のアカウントを UserDefaults（@AppStorage）に保存するときのキー
    static let storageKey = "loggedInAccount"

    let id: Int
    /// 表示名（アカウントの画面で変更できる）
    var dispName: String?
    let username: String
    let email: String?
    /// アイコン画像の URL（アカウントの画面で変更できる。アプリからは data: URL で保存する）
    var iconUrl: String?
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

        let (data, response) = try await URLSession.shared.data(for: request)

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

    // MARK: - プロフィールの更新

    private static let accountsEndpoint = "https://www.sekilab.org/sakaki-map/api/accounts"

    /// POST /api/accounts に送るリクエストボディ。nil の項目は送らない（サーバー側で変更しない）
    private struct ProfileUpdateRequest: Encodable {
        let id: Int
        let dispName: String?
        let iconUrl: String?

        enum CodingKeys: String, CodingKey {
            case id
            case dispName = "disp_name"
            case iconUrl
        }
    }

    /// 表示名・アイコンを変更する（渡した項目だけを更新する）。
    /// サーバーは更新後のアカウントを返さないので、呼び出し側で手元のアカウントも書き換える
    static func updateProfile(
        accountID: Int,
        dispName: String? = nil,
        iconUrl: String? = nil
    ) async throws {
        guard let url = URL(string: accountsEndpoint) else { throw AuthError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            ProfileUpdateRequest(id: accountID, dispName: dispName, iconUrl: iconUrl)
        )

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if let body = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw AuthError.server(body.error)
            }
            throw AuthError.invalidResponse
        }
    }
}
