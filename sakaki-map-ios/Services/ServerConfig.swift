//
//  ServerConfig.swift
//  sakaki-map-ios
//

/// 接続先のサーバーの設定。
/// 接続先を変えるときは、このファイルの `origin` と `basePath` だけを書き換える。
///
/// 「sakaki-map-ios CrossCheck」のスキーム（ビルド設定 CrossCheck）でビルドすると、
/// `CROSSCHECK` が定義され、クロスチェック用のサーバーに接続して、IDとパスワードでログインする版になる
enum ServerConfig {
    /// サーバーのオリジン（スキーム＋ドメイン）。
    /// パスキーの検証で使う Origin（"https://<RP ID>"）としても送る
    static let origin = "https://www.sekilab.org"

    #if CROSSCHECK
    /// アプリを配置しているパス（クロスチェック用のサーバー）
    static let basePath = "/sakaki-map-xc"

    /// パスキーの代わりに、ユーザー名とパスワードで新規登録・ログインするか
    static let usesPasswordLogin = true
    #else
    /// アプリを配置しているパス
    static let basePath = "/sakaki-map"

    /// パスキーの代わりに、ユーザー名とパスワードで新規登録・ログインするか
    static let usesPasswordLogin = false
    #endif

    /// API の URL（例: https://www.sekilab.org/sakaki-map/api）
    static let apiBaseURL = origin + basePath + "/api"
}
