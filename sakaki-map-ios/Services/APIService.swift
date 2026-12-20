//
//  APIService.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/10/19.
//

import Foundation
import MapKit

/// APIから取得する思い出データ（必要な項目のみ。オフラインでも出せるよう端末にも保存する）
struct Memory: Codable, Identifiable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double
    /// 説明（無いときは nil）
    var detail: String? = nil
    /** 画像のパス（サーバーの "imageUrl"。例: "static/images/xxx.jpg"）。
        前回の一覧の保存（MemoryCache）や送信待ちの思い出には無いので、省略できるようにしている */
    var imageUrl: [String]? = nil
    /** 投稿したアカウントの ID（サーバーの "account_id"）。
        前に保存した一覧（MemoryCache）には無いことがあるので、省略できるようにしている */
    var accountID: Int? = nil

    private enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, detail, imageUrl
        case accountID = "account_id"
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /** 画像の URL。サーバーは Web 版のページからの相対パスで返すので、Web 版と同じ場所（basePath の下）を指す URL にする。
        http から始まるときは、そのまま使う */
    var imageURLs: [URL] {
        (imageUrl ?? []).compactMap { path in
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            // http から始まるもの・送信待ちの思い出の端末の画像（file://）は、そのまま使う
            if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("file://") {
                return URL(string: trimmed)
            }
            let relative = trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed
            return URL(string: ServerConfig.origin + ServerConfig.basePath + "/")?
                .appending(path: relative)
        }
    }

    /// 説明があるか（空白だけのときは無い扱い）
    var trimmedDetail: String? {
        guard let detail = detail?.trimmingCharacters(in: .whitespacesAndNewlines), !detail.isEmpty else { return nil }
        return detail
    }
}

/// === 最後に取得した思い出の一覧の保存先 ===
/// オフラインで起動したときも前回の一覧を地図に出せるよう、取得できるたびに端末に保存しておく。
/// アプリのデータ（Application Support）に JSON のファイルで保存する
enum MemoryCache {
    /// 保存するファイル
    private static var fileURL: URL {
        URL.applicationSupportDirectory.appending(path: "memories.json")
    }

    /// 保存してある一覧（まだ無い・読めないときは空）
    static func load() -> [Memory] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([Memory].self, from: data)) ?? []
    }

    /// 一覧を保存する（前回のものは置き換える）
    static func save(_ memories: [Memory]) {
        do {
            try FileManager.default.createDirectory(
                at: URL.applicationSupportDirectory,
                withIntermediateDirectories: true
            )
            try JSONEncoder().encode(memories).write(to: fileURL, options: .atomic)
        } catch {
            print("思い出の一覧を保存できませんでした: \(error)")
        }
    }
}

/// 思い出データの取得を担当するサービス
enum MemoryService {
    private static let endpoint = ServerConfig.apiBaseURL + "/memories"

    /// APIから思い出データを取得して返す
    static func fetchMemories() async throws -> [Memory] {
        guard let url = URL(string: endpoint) else { return [] }
        // デバッグでオフラインにしているときは、通信せずにオフラインのときと同じように失敗させる
        try NetworkMonitor.shared.throwIfSimulatingOffline()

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
        /// 画像のパス（POST /api/memories/images が返したもの。無いときは送らない）
        let imageUrl: [String]?

        enum CodingKeys: String, CodingKey {
            case id, name, latitude, longitude, detail, imageUrl
            case accountID = "account_id"
        }
    }

    /// POST /api/memories/images の成功時のレスポンス
    private struct ImageUploadResponse: Decodable {
        let imageUrl: String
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
        accountID: Int,
        imageUrls: [String] = []
    ) async throws {
        guard let url = URL(string: endpoint) else { throw AuthError.invalidResponse }
        // デバッグでオフラインにしているときは、通信せずにオフラインのときと同じように失敗させる
        try NetworkMonitor.shared.throwIfSimulatingOffline()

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
                accountID: accountID,
                imageUrl: imageUrls.isEmpty ? nil : imageUrls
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

    /// 端末に保存した画像（MemoryImageStore のファイル名）を順にアップロードし、サーバーでのパスを返す（端末から消えていた画像は飛ばす）
    static func uploadImages(named names: [String]) async throws -> [String] {
        var paths: [String] = []
        for name in names {
            guard let data = MemoryImageStore.data(for: name) else { continue }
            paths.append(try await uploadImage(data))
        }
        return paths
    }

    /// 画像（JPEG）を1枚アップロードし、サーバーでのパス（POST /api/memories の imageUrl に入れるもの）を返す
    static func uploadImage(_ jpeg: Data) async throws -> String {
        guard let url = URL(string: endpoint + "/images") else { throw AuthError.invalidResponse }
        // デバッグでオフラインにしているときは、通信せずにオフラインのときと同じように失敗させる
        try NetworkMonitor.shared.throwIfSimulatingOffline()

        // multipart/form-data の「image」に入れて送る
        let boundary = "Boundary-" + UUID().uuidString
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"image\"; filename=\"image.jpg\"\r\n".utf8))
        body.append(Data("Content-Type: image/jpeg\r\n\r\n".utf8))
        body.append(jpeg)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await URLSession.shared.upload(for: request, from: body)

        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if let body = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw AuthError.server(body.error)
            }
            // サーバーの前の nginx に断られたとき（HTML が返る）
            if http.statusCode == 413 { throw AuthError.server("画像が大きすぎて送れませんでした") }
            throw AuthError.invalidResponse
        }
        return try JSONDecoder().decode(ImageUploadResponse.self, from: data).imageUrl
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
