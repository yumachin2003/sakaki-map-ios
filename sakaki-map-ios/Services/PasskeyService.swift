//
//  PasskeyService.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/16.
//

import AuthenticationServices
import Foundation

/// === パスキー（WebAuthn）での新規登録・ログインを担当するサービス ===
/// ログインの流れ（第21回）:
/// 1. POST /api/accounts/passkey/login/options でチャレンジを受け取る
/// 2. 端末のパスキー（Face ID / Touch ID）でチャレンジに署名する
/// 3. POST /api/accounts/passkey/login/verify に署名を送り、アカウントを受け取る
///
/// 新規登録の前に、この端末に保存済みのパスキーがあるかを調べる（loginWithSavedPasskey）:
/// アプリから保存済みのパスキーを一覧で読むことはできないので、
/// 「端末にパスキーがあるときだけシートを出す」頼み方（preferImmediatelyAvailableCredentials）でログインを試す。
/// あればそのアカウントでログインのシートが出て、無ければシートを出さずにすぐ NoSavedPasskeyError で戻る
///
/// アカウント削除の流れ:
/// 1. POST /api/accounts/passkey/login/options に account_id を送り、そのアカウントのパスキーだけで署名するチャレンジを受け取る
/// 2. 端末のパスキー（Face ID / Touch ID）でチャレンジに署名する（本人確認）
/// 3. POST /api/accounts/delete に、アカウントの ID と署名を送る
/// 4. 削除できたら、使ったパスキーがもう使えないことを「パスワード」アプリに知らせ、端末からも消してもらう
///
/// 新規登録の流れ:
/// 1. POST /api/accounts/register でアカウントを作る（パスワードはランダムな文字列を自動で入れる）
/// 2. POST /api/accounts/passkey/register/options でチャレンジを受け取る
/// 3. 端末でパスキーを作る
/// 4. POST /api/accounts/passkey/register/verify で公開鍵をサーバーに保存する
enum PasskeyService {
    private static let baseURL = ServerConfig.apiBaseURL

    /// サーバーが WebAuthn の検証で使う Origin。
    /// サーバーは Origin ヘッダーから RP ID（ドメイン）と Origin を決めるので、
    /// iOS が clientDataJSON に入れる "https://<RP ID>" と一致するように明示して送る
    private static let origin = ServerConfig.origin

    // MARK: - サーバーとやり取りするデータ

    /// login/options のレスポンス（py_webauthn の options_to_json の形）
    private struct LoginOptions: Decodable {
        let challenge: String
        let rpId: String
        let allowCredentials: [CredentialDescriptor]?
        let userVerification: String?

        struct CredentialDescriptor: Decodable {
            let id: String
        }
    }

    /// login/verify に送るクレデンシャル（WebAuthn の PublicKeyCredential の JSON 形式）
    private struct AssertionCredential: Encodable {
        let id: String
        let rawId: String
        let type = "public-key"
        let response: Response
        let clientExtensionResults: [String: String] = [:]
        let authenticatorAttachment = "platform"

        struct Response: Encodable {
            let clientDataJSON: String
            let authenticatorData: String
            let signature: String
            let userHandle: String?
        }
    }

    /// login/verify の成功時のレスポンス { "message": ..., "account": {...} }
    private struct LoginVerifyResponse: Decodable {
        let account: Account
    }

    /// 失敗時のレスポンス { "error": ... }
    private struct ErrorResponse: Decodable {
        let error: String
    }

    // MARK: - ログイン

    /// この端末に、このアプリのパスキーが保存されていなかった（loginWithSavedPasskey でシートを出さずに終わった）
    struct NoSavedPasskeyError: Error {}

    /// 端末に保存されたパスキーでログインし、アカウントデータを返す。
    /// ユーザーがパスキーの選択をキャンセルしたときは CancellationError を投げる
    @MainActor
    static func login() async throws -> Account {
        try await login(onlyIfSaved: false)
    }

    /** この端末に保存されたパスキーがあるときだけ、ログインのシートを出してログインする（新規登録の前に呼ぶ）。
        保存されたパスキーが無いときは、シートを出さずに NoSavedPasskeyError を投げる。
        シートを出してキャンセルしたときは CancellationError を投げる。
        ※ パスキーが無いときに iOS が「キャンセル」と同じエラーで返すこともあるので、
          すぐに（シートを出す間もなく）キャンセルで戻ってきたときも、パスキーが無いとみなす */
    @MainActor
    static func loginWithSavedPasskey() async throws -> Account {
        // デバッグで「パスキーが無いことにする」にしているときは、はじめての人の端末と同じく見つからないことにする
        if PasskeyDebug.simulatesNoSavedPasskey { throw NoSavedPasskeyError() }
        let start = Date.now
        do {
            return try await login(onlyIfSaved: true)
        } catch is CancellationError {
            let elapsed = Date.now.timeIntervalSince(start)
            #if DEBUG
            print("[Passkey] 保存済みのパスキーの確認がキャンセルで戻りました（\(String(format: "%.2f", elapsed))秒）")
            #endif
            // 人がシートを見てキャンセルするには、少なくとも1秒はかかる
            if elapsed < 1 { throw NoSavedPasskeyError() }
            throw CancellationError()
        }
    }

    /// 端末のパスキーでログインする。
    /// onlyIfSaved が true のときは、この端末にパスキーが保存されているときだけシートを出す
    @MainActor
    private static func login(onlyIfSaved: Bool) async throws -> Account {
        // 1. チャレンジを受け取る（アカウントを指定しないので、端末にあるパスキーから選べる）
        let options: LoginOptions = try await post(
            "/accounts/passkey/login/options",
            body: [String: String]()
        )
        // 2. 端末のパスキーで署名する
        let credential = try await signAssertion(options, onlyIfSaved: onlyIfSaved)
        // 3. 署名をサーバーへ送って検証してもらう
        let result: LoginVerifyResponse = try await post(
            "/accounts/passkey/login/verify",
            body: credential
        )
        // 前に作ったパスキーの名前が自動のユーザー名（user_xxxx）のままのことがあるので、表示名にそろえておく。
        // あわせて、次に未ログインの画面で「パスキーで登録」を押したとき、このアカウントがあると聞けるよう覚えておく
        await updatePasskeyName(for: result.account)
        return result.account
    }

    // MARK: - アカウント削除

    /// /api/accounts/delete に、パスキーの署名で本人確認して送るデータ
    private struct DeleteWithPasskeyRequest: Encodable {
        let id: Int
        let credential: AssertionCredential
    }

    /// 端末のパスキーで本人確認してから、アカウントを削除する（投稿した思い出も、サーバーで一緒に消える）。
    /// 削除できたら、本人確認に使ったパスキーを端末からも消してもらう。
    /// ユーザーがパスキーの選択をキャンセルしたときは CancellationError を投げる
    @MainActor
    static func deleteAccount(id: Int) async throws {
        // 1. このアカウントのパスキーだけで署名するチャレンジを受け取る
        let options: LoginOptions = try await post(
            "/accounts/passkey/login/options",
            body: ["account_id": id]
        )
        // 2. 端末のパスキーで署名する
        let credential = try await signAssertion(options)
        // 3. 署名と一緒に削除を頼む
        let _: EmptyResponse = try await post(
            "/accounts/delete",
            body: DeleteWithPasskeyRequest(id: id, credential: credential)
        )
        // 消したアカウントは、覚えているアカウントからも外す
        KnownAccountStore.forget(id: id)
        // 4. サーバーから消えたパスキーを、端末からも消してもらう
        //    （削除に失敗したときはここまで来ないので、ログインできるパスキーを消してしまうことはない）
        await reportDeletedPasskey(relyingPartyIdentifier: options.rpId, credentialID: credential.rawId)
    }

    // MARK: - パスキーの名前

    /** この端末に保存されたパスキーの名前を、アカウントの表示名にそろえる。
        パスキーは新規登録の最初に、自動のユーザー名（user_xxxx）の名前で作られるので、
        そのままだとログインのシートや「パスワード」アプリで、どのアカウントか分かりにくい。
        表示名を決めた・変えた・ログインしたときに呼ぶ。表示名をまだ決めていないときは何もしない。
        名前を変えるかどうかは「パスワード」アプリが決め、結果は返ってこないので、失敗しても何もしない */
    @MainActor
    static func updatePasskeyName(for account: Account) async {
        // パスワードでログインする版（クロスチェック版）には、パスキーが無い
        guard !ServerConfig.usesPasswordLogin else { return }
        // 覚えているアカウントの表示名も新しくする（「このアカウントがあります」の確認に出す名前）
        KnownAccountStore.remember(account)
        guard let name = account.dispName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
              let relyingPartyIdentifier = URL(string: origin)?.host()
        else { return }
        // パスキーのユーザー ID は、サーバーがアカウントの ID を文字列にしたもの（register/options の user.id）
        let userHandle = Data(String(account.id).utf8)
        do {
            if #available(iOS 26.2, *) {
                try await ASCredentialDataManager().reportPublicKeyCredentialUpdate(
                    relyingPartyIdentifier: relyingPartyIdentifier,
                    userHandle: userHandle,
                    newName: name
                )
            } else {
                // iOS 26.0・26.1 は、26.2 で ASCredentialDataManager に置き換わる前の ASCredentialUpdater を使う
                try await ASCredentialUpdater().reportPublicKeyCredentialUpdate(
                    relyingPartyIdentifier: relyingPartyIdentifier,
                    userHandle: userHandle,
                    newName: name
                )
            }
        } catch {
            #if DEBUG
            print("[Passkey] パスキーの名前を変えられませんでした: \(error)")
            #endif
        }
    }

    /** サーバーから消えたパスキーを「もう使えない」と「パスワード」アプリ（パスキーを保存しているアプリ）に知らせる。
        知らされたアプリがパスキーを消すか隠す（iCloud キーチェーンで同期しているほかの端末からも消える）。
        消すかどうかはアプリが決め、結果は返ってこないので、失敗しても削除自体は成功として扱う */
    @MainActor
    private static func reportDeletedPasskey(relyingPartyIdentifier: String, credentialID: String) async {
        guard let credentialID = Data(base64URLEncoded: credentialID) else { return }
        do {
            if #available(iOS 26.2, *) {
                try await ASCredentialDataManager().reportUnknownPublicKeyCredential(
                    relyingPartyIdentifier: relyingPartyIdentifier,
                    credentialID: credentialID
                )
            } else {
                // iOS 26.0・26.1 は、26.2 で ASCredentialDataManager に置き換わる前の ASCredentialUpdater を使う
                try await ASCredentialUpdater().reportUnknownPublicKeyCredential(
                    relyingPartyIdentifier: relyingPartyIdentifier,
                    credentialID: credentialID
                )
            }
        } catch {
            #if DEBUG
            print("[Passkey] 削除したパスキーを知らせられませんでした: \(error)")
            #endif
        }
    }

    /// 受け取ったチャレンジに、端末のパスキーで署名する（ログイン・アカウント削除の本人確認で使う）。
    /// onlyIfSaved が true のときは、この端末にパスキーが保存されているときだけシートを出す
    @MainActor
    private static func signAssertion(
        _ options: LoginOptions,
        onlyIfSaved: Bool = false
    ) async throws -> AssertionCredential {
        guard let challenge = Data(base64URLEncoded: options.challenge) else {
            throw AuthError.invalidResponse
        }

        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(
            relyingPartyIdentifier: options.rpId
        )
        let request = provider.createCredentialAssertionRequest(challenge: challenge)
        request.userVerificationPreference = .init(rawValue: options.userVerification ?? "preferred")
        request.allowedCredentials = (options.allowCredentials ?? []).compactMap { descriptor in
            Data(base64URLEncoded: descriptor.id).map {
                ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0)
            }
        }

        let authorization = try await AuthorizationPerformer().perform(
            request,
            options: onlyIfSaved ? .preferImmediatelyAvailableCredentials : []
        )
        guard let assertion = authorization.credential
            as? ASAuthorizationPlatformPublicKeyCredentialAssertion
        else {
            throw AuthError.invalidResponse
        }

        let credentialID = assertion.credentialID.base64URLEncodedString()
        return AssertionCredential(
            id: credentialID,
            rawId: credentialID,
            response: .init(
                clientDataJSON: assertion.rawClientDataJSON.base64URLEncodedString(),
                authenticatorData: assertion.rawAuthenticatorData.base64URLEncodedString(),
                signature: assertion.signature.base64URLEncodedString(),
                userHandle: assertion.userID.isEmpty ? nil : assertion.userID.base64URLEncodedString()
            )
        )
    }

    // MARK: - 新規登録

    /// /api/accounts/register に送るデータ
    private struct RegisterRequest: Encodable {
        let username: String
        let password: String
    }

    /// /api/accounts/register の成功時のレスポンス { "message": ..., "account": {...} }
    private struct RegisterResponse: Decodable {
        let account: Account
    }

    /// /api/accounts/delete に送るデータ
    private struct DeleteRequest: Encodable {
        let id: Int
        let password: String
    }

    /// 中身を使わないレスポンス
    private struct EmptyResponse: Decodable {}

    /// register/options のレスポンス（py_webauthn の options_to_json の形）
    private struct RegistrationOptions: Decodable {
        let rp: RelyingParty
        let user: User
        let challenge: String
        let authenticatorSelection: AuthenticatorSelection?

        struct RelyingParty: Decodable {
            let id: String
        }

        struct User: Decodable {
            let id: String
            let name: String
            let displayName: String
        }

        struct AuthenticatorSelection: Decodable {
            let userVerification: String?
        }
    }

    /// register/verify に送るデータ（WebAuthn の PublicKeyCredential の JSON 形式）
    private struct RegistrationVerifyRequest: Encodable {
        let accountID: Int
        let credential: Credential

        enum CodingKeys: String, CodingKey {
            case accountID = "account_id"
            case credential
        }

        struct Credential: Encodable {
            let id: String
            let rawId: String
            let type = "public-key"
            let response: Response
            let clientExtensionResults: [String: String] = [:]
            let authenticatorAttachment = "platform"

            struct Response: Encodable {
                let clientDataJSON: String
                let attestationObject: String
                let transports = ["internal", "hybrid"]
            }
        }
    }

    /// アカウントを新規作成し、この端末のパスキーを登録してアカウントデータを返す。
    /// ユーザー名とパスワードはランダムな文字列を自動で入れる（パスワードはパスキーだけで使うので保存しない）。
    /// パスキーの作成をキャンセルしたときは CancellationError を投げる
    @MainActor
    static func register() async throws -> Account {
        let username = "user_" + randomString(length: 8, from: "abcdefghijklmnopqrstuvwxyz0123456789")
        let password = randomString(
            length: 32,
            from: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~"
        )

        // 1. アカウントを作る
        let created: RegisterResponse = try await post(
            "/accounts/register",
            body: RegisterRequest(username: username, password: password)
        )
        let account = created.account

        do {
            // 2〜4. パスキーを作ってサーバーに登録する
            try await registerPasskey(accountID: account.id)
            // 次に未ログインの画面で「パスキーで登録」を押したとき、このアカウントがあると聞けるよう覚えておく
            KnownAccountStore.remember(account)
            return account
        } catch {
            // パスキーを作れなかったときは、ログインできないアカウントが残らないよう削除する
            _ = try? await post(
                "/accounts/delete",
                body: DeleteRequest(id: account.id, password: password)
            ) as EmptyResponse
            throw error
        }
    }

    /// 既存のアカウントに、この端末のパスキーを登録する
    @MainActor
    private static func registerPasskey(accountID: Int) async throws {
        // 2. チャレンジを受け取る
        let options: RegistrationOptions = try await post(
            "/accounts/passkey/register/options",
            body: ["account_id": accountID]
        )
        guard let challenge = Data(base64URLEncoded: options.challenge),
              let userID = Data(base64URLEncoded: options.user.id)
        else {
            throw AuthError.invalidResponse
        }

        // 3. 端末でパスキーを作る
        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(
            relyingPartyIdentifier: options.rp.id
        )
        let request = provider.createCredentialRegistrationRequest(
            challenge: challenge,
            name: options.user.name,
            userID: userID
        )
        request.displayName = options.user.displayName
        request.userVerificationPreference = .init(
            rawValue: options.authenticatorSelection?.userVerification ?? "preferred"
        )

        let authorization = try await AuthorizationPerformer().perform(request)
        guard let registration = authorization.credential
            as? ASAuthorizationPlatformPublicKeyCredentialRegistration,
              let attestationObject = registration.rawAttestationObject
        else {
            throw AuthError.invalidResponse
        }

        // 4. 公開鍵をサーバーに保存する
        let credentialID = registration.credentialID.base64URLEncodedString()
        let _: EmptyResponse = try await post(
            "/accounts/passkey/register/verify",
            body: RegistrationVerifyRequest(
                accountID: accountID,
                credential: .init(
                    id: credentialID,
                    rawId: credentialID,
                    response: .init(
                        clientDataJSON: registration.rawClientDataJSON.base64URLEncodedString(),
                        attestationObject: attestationObject.base64URLEncodedString()
                    )
                )
            )
        )
    }

    /// 指定した文字の中からランダムに選んだ文字列を作る
    /// （randomElement() は Apple のプラットフォームでは暗号学的に安全な乱数を使う）
    private static func randomString(length: Int, from characters: String) -> String {
        String((0..<length).map { _ in characters.randomElement()! })
    }

    // MARK: - 通信

    /// JSON を POST して、成功時のレスポンスをデコードして返す。
    /// 失敗時はサーバーのエラーメッセージを AuthError.server にして投げる
    private static func post<Body: Encodable, Response: Decodable>(
        _ path: String,
        body: Body
    ) async throws -> Response {
        guard let url = URL(string: baseURL + path) else { throw AuthError.invalidResponse }
        // デバッグでオフラインにしているときは、ほかの通信と同じく、通信せずにオフラインのときと同じように失敗させる
        try NetworkMonitor.shared.throwIfSimulatingOffline()

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }

        #if DEBUG
        // どの段階で失敗したか分かるよう、通信ごとにステータスとレスポンスの中身を出す
        print("""
            [Passkey] POST \(path) → \(http.statusCode)
              \(String(data: data, encoding: .utf8) ?? "（文字列にできないデータ）")
            """)
        #endif

        guard (200..<300).contains(http.statusCode) else {
            if let body = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw AuthError.server(body.error)
            }
            throw AuthError.invalidResponse
        }

        return try JSONDecoder().decode(Response.self, from: data)
    }
}

// MARK: - ASAuthorizationController を async/await で使うための入れ物

/// ASAuthorizationController はデリゲートで結果を返すため、continuation で await できる形にする。
/// 処理中に解放されないよう、結果を返すまで自分自身を保持しておく
@MainActor
private final class AuthorizationPerformer: NSObject,
    ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding
{
    private var continuation: CheckedContinuation<ASAuthorization, Error>?
    private var retainedSelf: AuthorizationPerformer?

    /// options に .preferImmediatelyAvailableCredentials を渡すと、
    /// 端末にパスキーが保存されているときだけシートを出す（無いときは NoSavedPasskeyError を投げる）
    func perform(
        _ request: ASAuthorizationRequest,
        options: ASAuthorizationController.RequestOptions = []
    ) async throws -> ASAuthorization {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            self.retainedSelf = self

            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            if options.isEmpty {
                controller.performRequests()
            } else {
                controller.performRequests(options: options)
            }
        }
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        finish(.success(authorization))
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        #if DEBUG
        let nsError = error as NSError
        print("[Passkey] シートがエラーで終わりました: \(nsError.domain) / code: \(nsError.code)")
        #endif
        switch (error as? ASAuthorizationError)?.code {
        case .canceled:
            // ユーザーがキャンセルしたときは、エラーメッセージを出さないよう CancellationError にする
            finish(.failure(CancellationError()))
        case .notInteractive:
            // 「保存されているときだけ出す」で、端末にパスキーが無かった
            finish(.failure(PasskeyService.NoSavedPasskeyError()))
        default:
            finish(.failure(error))
        }
    }

    /// パスキーの画面を出すウインドウ
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }

    private func finish(_ result: Result<ASAuthorization, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        retainedSelf = nil
    }
}

// MARK: - Base64URL

/// WebAuthn のデータは Base64URL（+ → -、/ → _、末尾の = なし）でやり取りする
extension Data {
    init?(base64URLEncoded string: String) {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }

    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
