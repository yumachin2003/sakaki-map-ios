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
    private static let loginEndpoint = ServerConfig.apiBaseURL + "/login"

    /// POST /api/login・/api/accounts/register に送るリクエストボディ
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
        let data = try await post(
            loginEndpoint,
            body: LoginRequest(username: username, password: password)
        )
        return try JSONDecoder().decode(LoginResponse.self, from: data).user
    }

    // MARK: - 新規登録（クロスチェック版）

    private static let registerEndpoint = ServerConfig.apiBaseURL + "/accounts/register"

    /// /api/accounts/register の成功時のレスポンス { "message": ..., "account": {...} }
    private struct RegisterResponse: Decodable {
        let account: Account
    }

    /// ユーザー名とパスワードでアカウントを新規登録し、作成されたアカウントを返す。
    /// クロスチェック版（ServerConfig.usesPasswordLogin）で使う。
    /// 本番はパスキーで登録する（PasskeyService.register()）
    static func register(username: String, password: String) async throws -> Account {
        let data = try await post(
            registerEndpoint,
            body: LoginRequest(username: username, password: password)
        )
        return try JSONDecoder().decode(RegisterResponse.self, from: data).account
    }

    // MARK: - プロフィールの更新

    private static let accountsEndpoint = ServerConfig.apiBaseURL + "/accounts"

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
        _ = try await post(
            accountsEndpoint,
            body: ProfileUpdateRequest(id: accountID, dispName: dispName, iconUrl: iconUrl)
        )
    }

    // MARK: - アカウント削除（クロスチェック版）

    private static let deleteEndpoint = ServerConfig.apiBaseURL + "/accounts/delete"

    /// POST /api/accounts/delete に、パスワードで本人確認して送るリクエストボディ
    private struct DeleteRequest: Encodable {
        let id: Int
        let password: String
    }

    /// パスワードで本人確認して、アカウントを削除する（投稿した思い出も、サーバーで一緒に消える）。
    /// クロスチェック版（ServerConfig.usesPasswordLogin）で使う。本番はパスキーで確認する（PasskeyService.deleteAccount）
    static func deleteAccount(id: Int, password: String) async throws {
        _ = try await post(deleteEndpoint, body: DeleteRequest(id: id, password: password))
    }

    // MARK: - 通信

    /// JSON を POST し、成功したらレスポンスの中身を返す。
    /// 失敗したとき（400 / 401 / 409 など）は、サーバーのエラーメッセージをそのまま投げる
    private static func post(_ endpoint: String, body: some Encodable) async throws -> Data {
        guard let url = URL(string: endpoint) else { throw AuthError.invalidResponse }
        // デバッグでオフラインにしているときは、通信せずにオフラインのときと同じように失敗させる
        try NetworkMonitor.shared.throwIfSimulatingOffline()

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if let error = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw AuthError.server(error.error)
            }
            throw AuthError.invalidResponse
        }
        return data
    }
}
