//
//  APIService.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/10/19.
//

import Foundation
import MapKit

/// APIから取得する思い出データ（必要な項目のみ）
struct Memory: Decodable, Identifiable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// 思い出データの取得を担当するサービス
enum MemoryService {
    private static let endpoint = "https://www.sekilab.org/sakaki-map/api/memories"

    /// APIから思い出データを取得して返す
    static func fetchMemories() async throws -> [Memory] {
        guard let url = URL(string: endpoint) else { return [] }

        // 【一時回避】サーバーの証明書が期限切れのため、検証をバイパスするセッションを使用
        let (data, _) = try await URLSession.shared.data(from: url)

        return try JSONDecoder().decode([Memory].self, from: data)
    }

    /// POST /api/memories に送る思い出（サーバーは配列で受け取り、id が無い項目は保存しない）
    private struct NewMemoryRequest: Encodable {
        let id: Int
        let name: String
        let latitude: Double
        let longitude: Double
        let detail: String?
        let accountID: Int

        enum CodingKeys: String, CodingKey {
            case id, name, latitude, longitude, detail
            case accountID = "account_id"
        }
    }

    /// 失敗時のレスポンス { "error": ... }
    private struct ErrorResponse: Decodable {
        let error: String
    }

    /** 新しい思い出の ID を、Web 版（StuUpload.jsx の generateNextMemoryId）と同じ決まりで作る。
        アカウント ID で始まる ID のうち最大のものの次にし、桁が繰り上がってアカウント ID で始まらなくなったら
        桁を1つ増やす（例: アカウント 2 で 29 の次は 200）。まだ1件も無ければ「アカウント ID ＋ 1」 */
    static func nextMemoryID(accountID: Int, existing memories: [Memory]) -> Int {
        let prefix = String(accountID)
        let mine = memories.map(\.id).filter { String($0).hasPrefix(prefix) }
        guard let maxID = mine.max() else { return Int(prefix + "1")! }

        let next = maxID + 1
        if String(next).hasPrefix(prefix) { return next }
        let length = String(maxID).count + 1
        return Int(prefix + String(repeating: "0", count: length - prefix.count))!
    }

    /// 思い出を1件追加する
    static func addMemory(
        id: Int,
        name: String,
        coordinate: CLLocationCoordinate2D,
        detail: String?,
        accountID: Int
    ) async throws {
        guard let url = URL(string: endpoint) else { throw AuthError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode([
            NewMemoryRequest(
                id: id,
                name: name,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                detail: detail,
                accountID: accountID
            )
        ])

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

/* ============================================================================
// ⚠️ 一時回避コード：サーバーの証明書が期限切れのための暫定対応
// ----------------------------------------------------------------------------
// サーバー側の証明書が更新されたら、このブロックごと丸ごと削除し、
// fetchMemories() 内の `InsecureURLSession.shared` を `URLSession.shared` に戻す。
// （本番運用では証明書検証を無効化したままにしないこと）
// ----------------------------------------------------------------------------
enum InsecureURLSession {
    static let shared: URLSession = {
        URLSession(
            configuration: .default,
            delegate: InsecureSessionDelegate(),
            delegateQueue: nil
        )
    }()
}

private final class InsecureSessionDelegate: NSObject, URLSessionDelegate {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        // サーバー信頼評価のチャレンジを無条件に受け入れる（証明書検証を無効化）
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let serverTrust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: serverTrust))
    }
}
// ----------------------------------------------------------------------------
// ⚠️ 一時回避コードここまで
// ============================================================================
*/
