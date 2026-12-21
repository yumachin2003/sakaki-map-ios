//
//  MemoryMapView.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/10/08.
//

import SwiftUI
import MapKit

extension CLLocationCoordinate2D {
    static let nagano_univ = CLLocationCoordinate2D(
        latitude: 36.36915007647547,
        longitude: 138.22364515597747
    )
}

/// === 地図ビューの定義 ===
struct MemoryMapView: View {
    /// フォーカスボタンの表示状態。押すたびに現在地とピン→ピン全体→現在地と循環する。
    private enum FocusMode: CaseIterable {
        case locationAndPins  // 現在地とピン
        case pinsOnly         // ピン全体
        case locationOnly     // 現在地

        /// 循環順で次の状態
        var next: FocusMode {
            let all = FocusMode.allCases
            let index = all.firstIndex(of: self)!
            return all[(index + 1) % all.count]
        }

        /// この状態でフォーカスするためのアイコン
        var iconName: String {
            switch self {
            case .locationAndPins: "plus.viewfinder"
            case .pinsOnly: "mappin.and.ellipse"
            case .locationOnly: "location.fill"
            }
        }

        /// 長押しメニューに表示する名前
        var title: String {
            switch self {
            case .locationAndPins: "現在地とピン"
            case .pinsOnly: "ピン全体"
            case .locationOnly: "現在地"
            }
        }
    }

    /// リストで選んだ思い出へのフォーカス
    private struct MemoryFocus {
        let memory: Memory
        /// 現在地も一緒に収めるか（false なら高度2000mから思い出だけを見る）
        let includesUserLocation: Bool
    }

    @StateObject private var locationManager = LocationManager()
    /// サーバーから取得した思い出（取得するまでは、前回取得して端末に保存しておいたもの）
    @State private var memories: [Memory] = []
    /// ログイン中のアカウント（JSON）。送信待ちの思い出のうち、このアカウントのものだけを出す
    @AppStorage(Account.storageKey) private var accountData: Data?
    /// 地図と一覧に、自分が投稿した思い出だけを出すか（アプリを閉じても覚えておく）
    @AppStorage("showsOnlyMyMemories") private var showsOnlyMyMemories = false
    /// 地図を航空写真で出すか（false なら標準の地図。アプリを閉じても覚えておく）
    @AppStorage("showsSatelliteMap") private var showsSatelliteMap = false
    /// 現在マップに適用しているフォーカス状態（ボタンのアイコン表示とシート追従時の再計算に使う）
    @State private var focusMode: FocusMode = .locationAndPins
    /// 地図（MKMapView）のカメラを動かす窓口（初期値は長野大学。データ取得後に全ピン＋現在地が収まる位置へ更新）
    @State private var mapController = MemoryMapController()
    /// 現在地を含めて初期カメラを合わせたら true にして、以降の自動追従を止める
    @State private var hasCenteredWithLocation = false
    /** 起動して最初のサーバーからの取得が終わったか（取得できなかったときも true）。
        端末に保存しておいた一覧には、そのあと消されたピンが残っていることがあるので、
        最初のカメラは取得が終わってから合わせる */
    @State private var hasFinishedInitialLoad = false
    @State private var searchText = ""
    @State private var isListPresented = true
    /// 計測した検索バー（ピル）の高さ
    @State private var searchBarHeight: CGFloat = Self.initialSearchBarHeight
    /// 計測した現在のシート高さ
    @State private var sheetHeight: CGFloat = 0
    /// 画面に実際に描画されているシート上端のY座標（グローバル座標）
    @State private var sheetTopY: CGFloat?
    /// ボタンを置く領域の下端のY座標（グローバル座標）
    @State private var controlsAreaMaxY: CGFloat = 0
    /// マップビュー全体の高さ（シートで隠れる領域を差し引くための基準）
    @State private var mapHeight: CGFloat = 0
    /// マップビュー全体の幅（右のボタン列で隠れる領域を差し引くための基準）
    @State private var mapWidth: CGFloat = 0
    /// 右のボタン列（フォーカス・方位磁針）の幅
    @State private var controlsWidth: CGFloat = 0
    /// 右のボタン列の右側の余白
    private static let controlsTrailingPadding: CGFloat = 16
    /// リストで選んだ思い出へのフォーカス（選んでいる間はシートを動かしてもこの地点へ合わせ直す）
    @State private var memoryFocus: MemoryFocus?
    /// 今選ばれているシートのディテント（変わったら止まる先の高さでフォーカスを合わせ直す）
    @State private var sheetDetent: PresentationDetent = .height(Self.initialSearchBarHeight + MemoryListSheet.collapsedMargins)
    /// 「シートで隠れている高さ（マップ下端とシート上端の差）」と「シートの高さ」のずれ。
    /// シート下の余白などのぶんで、高さが変わっても一定なので、止まる先の高さに足せば隠れる高さになる
    @State private var hiddenHeightOffset: CGFloat = 0
    /// 詳細シートで今選ばれているディテント
    @State private var detailDetent: PresentationDetent = .height(Self.midHeight)
    /// 思い出を選ぶ前の一覧シートのディテント（詳細シートを閉じたらこの高さへ戻す）
    @State private var detentBeforeDetail: PresentationDetent?
    /// 思い出を選ぶ前の地図のカメラ（詳細シートを閉じたら、この位置と縮尺へ戻す）
    @State private var cameraBeforeDetail: MemoryMapController.CameraSnapshot?
    /// 詳細シート上端のY座標（グローバル座標。詳細シートが出ていないときは nil）
    @State private var detailSheetTopY: CGFloat?
    /// 計測した詳細シートの高さ（詳細シートが出ていないときは 0）
    @State private var detailSheetHeight: CGFloat = 0
    /** 一覧シートと詳細シートが入れ替わっている途中か。
        入れ替わりの間は、下がる一覧シートと上がる詳細シートの上端が交差するので、
        毎フレーム追いかけるとボタンが一度下がってから戻り、ちらついて見える。その間はボタンを止まる先の位置に留める */
    @State private var isSwitchingSheets = false
    /// 入れ替わりを続けて行ったときに、古い入れ替わりの終了で解除しないための番号
    @State private var sheetSwitchID = 0
    /// シートの入れ替わりにかかる時間（詳細シートを選び直すと一度閉じてから出し直すので、少し長めに取る）
    private static let sheetSwitchDuration: Duration = .seconds(0.8)
    /** 一覧シートが中くらいで止まっているときの、マップのボタンの下側の余白（実際の表示から測った値）。
        入れ替わり中はこの位置にボタンを留める。シートの高さから計算すると、入れ替わり中のシートの動きで
        計算に使う値がずれることがあるので、止まっているときの実際の位置を覚えておいて使う */
    @State private var midRestingControlsPadding: CGFloat?
    /// 現在地から選んだ思い出までのルート（現在地と一緒に表示しているときだけ取得する）
    @State private var route: MKRoute?

    /// 中くらいのディテントの高さ
    static let midHeight: CGFloat = 320
    /// 検索バーを実測するまでの仮の高さ（最初の最小ディテントの算出に使う）
    private static let initialSearchBarHeight: CGFloat = 46

    /// 検索バーだけがシート中央に収まる最小ディテントの高さ。
    /// 検索バーの実測高さ＋上下マージンで求めるので、リスト領域が0になり上下マージンが均一になる。
    private var collapsedHeight: CGFloat {
        searchBarHeight + MemoryListSheet.collapsedMargins
    }

    /// 中ディテント未満ならマップコントロールを表示（320以上でフェードアウト）。
    /// 詳細シートも、一覧シートと同じく中ディテントより大きく広げたら隠す。
    /// （ディテントの選択は詳細シートを最大にしても変わらないことがあったので、計測した高さで判定する）
    private var areControlsVisible: Bool {
        sheetHeight < Self.midHeight + 1 && (memoryFocus == nil || detailSheetHeight < Self.midHeight + 1)
    }

    /// 画面で一番上に来ているシートの上端（詳細シートが出ていればそちらも含める）
    private var topmostSheetY: CGFloat? {
        [sheetTopY, detailSheetTopY].compactMap { $0 }.min()
    }

    /// シート上端からボタンまでの距離を保つための下側の余白
    private var controlsBottomPadding: CGFloat {
        // シートの入れ替わり中は、選んだときも閉じたときも、詳細シートの初期値（中くらい）でのボタンの位置に留める
        if isSwitchingSheets {
            // 一覧シートが中くらいで止まっていたときに測った位置があれば、それを使う
            if let midRestingControlsPadding {
                return midRestingControlsPadding
            }
            // まだ測れていなければ、シートの高さから計算する
            return max(Self.midHeight + hiddenHeightOffset, 0) + 16
        }
        guard let topmostSheetY else { return collapsedHeight + 16 }
        return max(controlsAreaMaxY - topmostSheetY, 0) + 16
    }

    /// ログイン中のアカウントの ID（ログインしていなければ nil）
    private var accountID: Int? {
        accountData.flatMap { try? JSONDecoder().decode(Account.self, from: $0) }?.id
    }

    /** すべての思い出。サーバーから取得したものに、
        オフラインで投稿して送信待ちのもの（仮の ID は負の数）と、送れたけれどまだ取り直していないものを加える */
    private var allMemories: [Memory] {
        let queue = OfflinePostQueue.shared
        let accountID = self.accountID
        let fetchedIDs = Set(memories.map(\.id))
        let sent = queue.sentMemories.filter { !fetchedIDs.contains($0.id) }
        let pending = accountID.map { queue.pending(for: $0).map(\.memory) } ?? []
        return memories + sent + pending
    }

    /** 地図と一覧に出す思い出（「自分の思い出だけ」にしているときは、自分が投稿したものだけ）。
        送信待ちの思い出は、ログイン中のアカウントのものだけを入れているので、自分のものとして残す */
    private var shownMemories: [Memory] {
        guard showsOnlyMyMemories else { return allMemories }
        let accountID = self.accountID
        return allMemories.filter { $0.isPending || (accountID != nil && $0.accountID == accountID) }
    }

    /** 送信待ちのまま選んだ思い出が送れていたら、サーバーでの思い出に読み替える（それ以外はそのまま）。
        選んでいる思い出（memoryFocus）そのものを入れ替えると、詳細シートが一度閉じて出し直されるので、
        選択はそのままにして、表示するときにだけ読み替える */
    private func resolved(_ memory: Memory) -> Memory {
        guard memory.isPending, let serverID = OfflinePostQueue.shared.sentIDs[memory.id] else { return memory }
        return allMemories.first { $0.id == serverID }
            ?? Memory(id: serverID, name: memory.name, latitude: memory.latitude, longitude: memory.longitude, detail: memory.detail, accountID: memory.accountID)
    }

    /// 選んでいる思い出（送れていたらサーバーでの思い出。選んでいないときは nil）
    private var focusedMemory: Memory? {
        memoryFocus.map { resolved($0.memory) }
    }

    /// マップに表示するピン（思い出を選んでいる間はその思い出だけ）
    private var visibleMemories: [Memory] {
        if let focusedMemory { return [focusedMemory] }
        return shownMemories
    }

    /// 詳細シートの表示状態（閉じられたら思い出の選択を解除する）
    private var selectedMemory: Binding<Memory?> {
        Binding(
            get: { memoryFocus?.memory },
            set: { newMemory in
                if newMemory == nil { memoryFocus = nil }
            }
        )
    }

    /// 全てのピンと現在地が画面に収まるよう初期カメラ位置を更新する。
    /// 現在地を含めて一度合わせたら以降は更新せず、ユーザーの操作を妨げない。
    private func updateInitialCamera() {
        guard !hasCenteredWithLocation else { return }
        // 最新のピンを読み込み終わるまでは合わせない（保存しておいた古い一覧の、消されたピンで合わせないように）
        guard hasFinishedInitialLoad else { return }
        // 思い出を選んでフォーカスしている間は、遅れて届いた現在地で上書きしない
        guard memoryFocus == nil else { return }
        guard !shownMemories.isEmpty else { return }

        // 無効な座標（範囲外や(0,0)）は除外する。
        // Canvas（プレビュー）では現在地が(0,0)で返り、範囲が地球規模に広がってしまうため。
        var coordinates = shownMemories.map(\.coordinate).filter(Self.isUsable)
        if let userCoordinate = locationManager.userCoordinate, Self.isUsable(userCoordinate) {
            coordinates.append(userCoordinate)
            // 現在地まで含めて収められたので、これ以上の自動追従は止める
            hasCenteredWithLocation = true
        }

        guard let region = Self.region(enclosing: coordinates) else { return }
        mapController.setRegion(adjustedForSheet(region, sheetHeight: sheetHeight), animated: true)
    }

    /// フォーカスボタンのモードから外れているか
    /// （ユーザーがマップを動かしたとき、またはリストで選んだ思い出へフォーカスしているとき）
    private var isUnfocused: Bool {
        mapController.isPositionedByUser || memoryFocus != nil
    }

    /// フォーカスボタンが押されたとき、次の状態へ進めてから適用する（アイコンは現在の状態を表示）。
    /// フォーカスから外れているときは状態を進めず、外れる前と同じフォーカスに戻す。
    private func cycleFocus() {
        if !isUnfocused {
            focusMode = focusMode.next
        }
        memoryFocus = nil
        applyFocus(focusMode)
    }

    /** リストで選んだ思い出へフォーカスする。
        「現在地」「現在地とピン」でフォーカス中なら現在地と思い出が収まるように、
        「ピン全体」やマップを動かしてフォーカスから外れているときは高度2000mから思い出を見る。 */
    private func selectMemory(_ memory: Memory) {
        // 一覧シートを最大にしていてボタンが隠れていたかを、シートを動かす前に覚えておく
        let wereControlsVisible = areControlsVisible
        let includesUserLocation = !mapController.isPositionedByUser && focusMode != .pinsOnly
        let focus = MemoryFocus(memory: memory, includesUserLocation: includesUserLocation)
        // 閉じたときに戻せるよう、選ぶ前の地図の見え方を覚えておく（詳細を出したまま選び直したときは最初のものを保つ）
        if memoryFocus == nil {
            cameraBeforeDetail = mapController.snapshot()
        }
        memoryFocus = focus
        // 詳細シートを中くらいで出し、一覧シートは最小にしてマップが見えるようにする。
        // 閉じたときに戻せるよう、最小にする前の高さを覚えておく（詳細を出したまま選び直したときは最初の高さを保つ）
        if detentBeforeDetail == nil {
            detentBeforeDetail = sheetDetent
        }
        detailDetent = .height(Self.midHeight)
        sheetDetent = .height(collapsedHeight)
        startSheetSwitch(wereControlsVisible: wereControlsVisible)
        applyMemoryFocus(focus, sheetHeightOverride: focusSheetHeight)
    }

    /** 一覧シートと詳細シートの入れ替わりを始める（終わるまでマップのボタンを止まる先の位置に留める）。
        詳細シートは必ず中くらい（320）で出てくるので、一覧シートが中くらいから選んだときはボタンはその場から動かない。
        ボタンが隠れていたとき（一覧シートが最大だったときなど）は、見えないうちに止まる先の位置へ移してからフェードインさせる。 */
    private func startSheetSwitch(wereControlsVisible: Bool) {
        sheetSwitchID += 1
        let id = sheetSwitchID
        if wereControlsVisible {
            // 見えている間は、今の位置から止まる先の位置へシートの動きに合わせて滑らかに移す
            withAnimation(.smooth(duration: 0.35)) {
                isSwitchingSheets = true
            }
        } else {
            // 隠れている間は、滑らせずにその場で止まる先の位置へ移す（フェードインは areControlsVisible 側のアニメーションで行う）
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                isSwitchingSheets = true
            }
        }
        Task {
            try? await Task.sleep(for: Self.sheetSwitchDuration)
            // 途中で次の入れ替わりが始まっていたら、そちらに任せる
            guard id == sheetSwitchID else { return }
            // 詳細シートは一覧シートより少し低い位置で止まることがあるので、追従に戻すときも滑らかに移す
            withAnimation(.smooth(duration: 0.3)) {
                isSwitchingSheets = false
            }
        }
    }

    /// 思い出へのフォーカスを適用する（現在地が取れないときは思い出だけを見る）
    private func applyMemoryFocus(_ focus: MemoryFocus, animated: Bool = true, sheetHeightOverride: CGFloat? = nil) {
        if focus.includesUserLocation,
           let user = locationManager.userCoordinate, Self.isUsable(user),
           let region = Self.region(enclosing: [focus.memory.coordinate, user]) {
            mapController.setRegion(adjustedForSheet(region, sheetHeight: sheetHeightOverride ?? sheetHeight), animated: animated)
        } else {
            let camera = cameraCenteredInVisibleArea(on: focus.memory.coordinate, distance: 2000, sheetHeight: sheetHeightOverride ?? sheetHeight)
            mapController.setCamera(camera, animated: animated)
        }
    }

    /** 指定した状態でカメラを合わせる。
        sheetHeightOverride にシートが止まる先の高さを渡すと、止まった後の見える範囲で中央を計算する。 */
    private func applyFocus(_ mode: FocusMode, animated: Bool = true, sheetHeightOverride: CGFloat? = nil) {
        switch mode {
        case .locationAndPins:
            focusCamera(includeUserLocation: true, animated: animated, sheetHeightOverride: sheetHeightOverride)
        case .pinsOnly:
            focusCamera(includeUserLocation: false, animated: animated, sheetHeightOverride: sheetHeightOverride)
        case .locationOnly:
            focusOnUserLocation(animated: animated, sheetHeightOverride: sheetHeightOverride)
        }
    }

    /// ピン（任意で現在地も）が中央に収まるようカメラを合わせる
    private func focusCamera(includeUserLocation: Bool, animated: Bool = true, sheetHeightOverride: CGFloat? = nil) {
        var coordinates = shownMemories.map(\.coordinate).filter(Self.isUsable)
        if includeUserLocation, let user = locationManager.userCoordinate, Self.isUsable(user) {
            coordinates.append(user)
        }
        guard let region = Self.region(enclosing: coordinates) else { return }
        mapController.setRegion(adjustedForSheet(region, sheetHeight: sheetHeightOverride ?? sheetHeight), animated: animated)
    }

    /// 現在地をシートで隠れていない部分の中央にしてフォーカスする
    private func focusOnUserLocation(animated: Bool = true, sheetHeightOverride: CGFloat? = nil) {
        guard let user = locationManager.userCoordinate, Self.isUsable(user) else { return }
        let camera = cameraCenteredInVisibleArea(on: user, distance: 20000, sheetHeight: sheetHeightOverride ?? sheetHeight)
        mapController.setCamera(camera, animated: animated)
    }

    /** 下のシートと右のボタン列で隠れる領域を除いた「見える範囲」の中央に、内容が収まるよう region を補正する。
        シートが中ディテント(320)以下のとき（＝右のボタン列も表示されているとき）だけ補正する。
        sheetHeight にシートが止まる先の高さを渡せば、止まった後の見える範囲で計算できる。

        下からはシートで隠れる高さを、右からはボタン列の幅の半分を除く
        （ボタン列は右下にしかないので、幅をすべて除くと内容が左に寄りすぎるため。
        内容の周りには region(enclosing:) で余白を取っているので、これでもボタンには重ならない）。

        1pt あたりの緯度幅を「内容が見える範囲の縦・横どちらにも収まる」ように決め、
        その縮尺でマップ全体の範囲を作り直す。中心は、除いた高さ・幅の半分ずつ南・東へずらす
        （そうすると内容は見える範囲の中央に来る）。経度は緯度に cos(緯度) をかけて同じ長さとして扱う。*/
    private func adjustedForSheet(_ region: MKCoordinateRegion, sheetHeight: CGFloat) -> MKCoordinateRegion {
        guard let hiddenHeight = hiddenHeight(forSheetHeight: sheetHeight), mapWidth > 0 else { return region }
        // ボタン列を計測する前は 0 なので、シートぶんだけを除く
        let hiddenWidth = controlsWidth / 2
        let visibleHeight = mapHeight - hiddenHeight
        let visibleWidth = mapWidth - hiddenWidth
        guard visibleHeight > 0, visibleWidth > 0 else { return region }

        let cosLatitude = max(cos(region.center.latitude * .pi / 180), 0.01)
        // 内容が見える範囲の縦・横どちらにも収まる、1pt あたりの緯度幅
        let latitudePerPoint = max(
            region.span.latitudeDelta / visibleHeight,
            region.span.longitudeDelta * cosLatitude / visibleWidth
        )

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                // 除いた高さの半分だけ南へ（内容は見える範囲の縦の中央へ）
                latitude: region.center.latitude - latitudePerPoint * hiddenHeight / 2,
                // 除いた幅の半分だけ東へ（内容は見える範囲の横の中央へ）
                longitude: region.center.longitude + latitudePerPoint * hiddenWidth / 2 / cosLatitude
            ),
            span: MKCoordinateSpan(
                latitudeDelta: latitudePerPoint * mapHeight,
                longitudeDelta: latitudePerPoint * mapWidth / cosLatitude
            )
        )
    }

    /** 高度 distance から見たとき、coordinate がシートで隠れていない部分の中央に来るカメラを返す。
        隠れた高さの半分ぶんだけカメラの中心を南へずらす（ずらす緯度は実測した latitudeDeltaPerMeter から求める）。
        1点だけなら横の中央にあっても右のボタン列には重ならないので、横にはずらさない。 */
    private func cameraCenteredInVisibleArea(on coordinate: CLLocationCoordinate2D, distance: CLLocationDistance, sheetHeight: CGFloat) -> MapCamera {
        guard let hiddenHeight = hiddenHeight(forSheetHeight: sheetHeight), let latitudeDeltaPerMeter = mapController.latitudeDeltaPerMeter else {
            return MapCamera(centerCoordinate: coordinate, distance: distance)
        }
        // この高度でマップの縦全体に映る緯度幅のうち、隠れた高さの半分にあたるぶん
        let shift = latitudeDeltaPerMeter * distance * hiddenHeight / (2 * mapHeight)
        return MapCamera(
            centerCoordinate: CLLocationCoordinate2D(
                latitude: coordinate.latitude - shift,
                longitude: coordinate.longitude
            ),
            distance: distance
        )
    }

    /// シートの高さが height のときに、シートで隠れるマップの高さ。
    /// 中ディテント(320)より大きいとき・未計測のときは nil（補正しない）
    private func hiddenHeight(forSheetHeight height: CGFloat) -> CGFloat? {
        guard height <= Self.midHeight, mapHeight > 0 else { return nil }
        return max(height + hiddenHeightOffset, 0)
    }

    /// ディテントで止まったときのシートの高さ（最大は補正しないので無限大として扱う）
    private func height(of detent: PresentationDetent) -> CGFloat {
        if detent == .large { return .infinity }
        if detent == .height(Self.midHeight) { return Self.midHeight }
        return collapsedHeight
    }

    /// フォーカスの計算に使う、シートが止まる先の高さ（詳細シートが出ている間は高い方のシート）
    private var focusSheetHeight: CGFloat {
        let listHeight = height(of: sheetDetent)
        guard memoryFocus != nil else { return listHeight }
        return max(listHeight, height(of: detailDetent))
    }

    /** シートが止まる先の高さで、今のフォーカスを合わせ直す。
        ユーザーがマップを動かして別の場所を見ている間は、勝手にフォーカスへ戻さない
        （フォーカスボタンを押すとカメラがコードから設定され、合わせ直しが再開する）。 */
    private func refocus() {
        guard !mapController.isPositionedByUser else { return }
        // 思い出を選んでいる間は、モードではなくその思い出へ合わせ直す
        if let memoryFocus {
            applyMemoryFocus(memoryFocus, sheetHeightOverride: focusSheetHeight)
        } else {
            applyFocus(focusMode, sheetHeightOverride: focusSheetHeight)
        }
    }

    /** 現在地から選んだ思い出までの車のルートを取得する。
        現在地と一緒に表示しているときだけ取得し、それ以外や取得できなかったときは nil にする。 */
    private func loadRoute() async {
        route = nil
        guard let memoryFocus, memoryFocus.includesUserLocation,
              let user = locationManager.userCoordinate, Self.isUsable(user) else { return }

        let request = MKDirections.Request()
        request.source = MKMapItem(location: CLLocation(latitude: user.latitude, longitude: user.longitude), address: nil)
        request.destination = MKMapItem(
            location: CLLocation(latitude: memoryFocus.memory.latitude, longitude: memoryFocus.memory.longitude),
            address: nil
        )
        request.transportType = .automobile

        do {
            let response = try await MKDirections(request: request).calculate()
            // 取得中に別の思い出を選んだり閉じたりしていたら反映しない
            guard !Task.isCancelled else { return }
            route = response.routes.first
        } catch {
            print("ルートの取得に失敗しました: \(error)")
        }
    }

    /// サーバーから思い出を取得する（取得できたら、オフラインでも出せるよう端末に保存する）
    private func loadMemories() async {
        do {
            memories = try await MemoryService.fetchMemories()
            MemoryCache.save(memories)
            // 送信待ちから送れて仮に出していた思い出は、取り直した一覧に入ったので片付ける
            OfflinePostQueue.shared.forgetSentMemories(includedIn: memories)
            print("サーバーデータ取得完了")
        } catch {
            print("データの取得に失敗しました: \(error)")
        }
    }

    /// フィット計算に使える座標か（範囲内で、かつ(0,0)でない）
    private nonisolated static func isUsable(_ coordinate: CLLocationCoordinate2D) -> Bool {
        guard CLLocationCoordinate2DIsValid(coordinate) else { return false }
        return !(coordinate.latitude == 0 && coordinate.longitude == 0)
    }

    /// 与えられた座標群をすべて含む、余白付きの領域を求める
    private static func region(enclosing coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion? {
        guard let first = coordinates.first else { return nil }

        var minLat = first.latitude, maxLat = first.latitude
        var minLon = first.longitude, maxLon = first.longitude
        for coordinate in coordinates {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
        }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        // 1.4倍の余白を取り、1点しかない場合でも最低限の広さを確保する
        let span = MKCoordinateSpan(
            latitudeDelta: (maxLat - minLat) * 1.4 + 0.01,
            longitudeDelta: (maxLon - minLon) * 1.4 + 0.01
        )
        return MKCoordinateRegion(center: center, span: span)
    }

    var body: some View {
        // ボタン類と計測はセーフエリアの内側で行い、地図だけを画面の端まで敷く
        Color.clear
        .background {
            // 思い出は吹き出しで出す（重なってもまとめない）。
            // 思い出を選んでいる間はその思い出だけを出し、現在地からのルートを引く
            MemoryMapKitView(
                controller: mapController,
                memories: visibleMemories,
                myAccountID: accountID,
                selectedID: focusedMemory?.id,
                route: route,
                showsSatellite: showsSatelliteMap,
                onSelect: { memory in
                    // ピンを押したら、一覧から選んだときと同じようにその思い出へフォーカスして詳細シートを出す。
                    // 選んでいる間はそのピンが大きく表示される（ピン以外を押しても外れない。閉じるのは詳細シートの方で行う）
                    guard memory.id != focusedMemory?.id else { return }
                    selectMemory(memory)
                }
            )
            .ignoresSafeArea()
        }
        .overlay(alignment: .bottomTrailing) {
            ZStack(alignment: .bottomTrailing) {
                // ボタンを置ける領域の下端を計測する（余白の基準）
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .global).maxY
                    } action: { newMaxY in
                        controlsAreaMaxY = newMaxY
                    }
                    // マップ全体の高さと幅を計測（シートや右のボタン列で隠れる領域を除くための基準）
                    .onGeometryChange(for: CGSize.self) { proxy in
                        proxy.size
                    } action: { newSize in
                        mapHeight = newSize.height
                        mapWidth = newSize.width
                    }

                VStack(spacing: 12) {
                    // 地図と一覧に出す思い出を、すべてか自分のものだけかで切り替える。
                    // 押すたびに切り替わり、長押しするとメニューから直接選べる。自分のものだけのときは、自分の吹き出しと同じ緑にする
                    Menu {
                        Picker("表示する思い出", selection: $showsOnlyMyMemories) {
                            Label("すべての思い出", systemImage: "person.2.fill")
                                .tag(false)
                            Label("自分の思い出", systemImage: "person.fill")
                                .tag(true)
                        }
                    } label: {
                        Image(systemName: showsOnlyMyMemories ? "person.fill" : "person.2.fill")
                            .font(.system(size: 18, weight: .medium))
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 44, height: 44)
                    } primaryAction: {
                        showsOnlyMyMemories.toggle()
                    }
                    .tint(showsOnlyMyMemories ? .green : .primary)
                    .buttonBorderShape(.circle)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .accessibilityLabel(showsOnlyMyMemories ? "自分の思い出だけを表示中" : "すべての思い出を表示中")
                    // 地図の表示方式のボタンと、その下のフォーカスのボタンは、くっつけて1つの縦長のグラスにする
                    VStack(spacing: 0) {
                        // 地図の表示方式を、標準の地図か航空写真かで切り替える。
                        // 押すたびに切り替わり、長押しするとメニューから直接選べる（アイコンは今の表示方式）
                        Menu {
                            Picker("地図の表示", selection: $showsSatelliteMap) {
                                Label("標準", systemImage: "map")
                                    .tag(false)
                                Label("航空写真", systemImage: "globe.asia.australia")
                                    .tag(true)
                            }
                        } label: {
                            Image(systemName: showsSatelliteMap ? "globe.asia.australia.fill" : "map.fill")
                                .font(.system(size: 18, weight: .medium))
                                .contentTransition(.symbolEffect(.replace))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        } primaryAction: {
                            showsSatelliteMap.toggle()
                        }
                        .tint(.primary)
                        .accessibilityLabel(showsSatelliteMap ? "航空写真を表示中" : "標準の地図を表示中")

                        // 2つのボタンの間の細い線（グラスの端までは伸ばさない）
                        Divider()
                            .frame(width: 26)

                        // 押すたびに「現在地とピン→ピン全体→現在地」と循環してフォーカスする。
                        // 長押しするとメニューからモードを直接選べる
                        Menu {
                            Picker("フォーカス", selection: Binding(
                                get: { focusMode },
                                set: { newMode in
                                    focusMode = newMode
                                    memoryFocus = nil
                                    applyFocus(newMode)
                                }
                            )) {
                                ForEach(FocusMode.allCases, id: \.self) { mode in
                                    Label(mode.title, systemImage: mode.iconName)
                                        .tag(mode)
                                }
                            }
                        } label: {
                            Image(systemName: focusMode.iconName)
                                .font(.system(size: 20, weight: .medium))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        } primaryAction: {
                            cycleFocus()
                        }
                        // フォーカスから外れている間はグレーにする
                        .tint(isUnfocused ? .gray : nil)
                    }
                    .glassEffect(.regular.interactive(), in: Capsule())
                    MemoryMapCompass(controller: mapController)
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                // ボタン列の幅を計測（中央を計算するとき、この幅の半分を右側から除く）
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { newWidth in
                    controlsWidth = newWidth
                }
                .padding(.trailing, Self.controlsTrailingPadding)
                // シート上端に毎フレーム追従させ、ボタンがシートに隠れないようにする
                .padding(.bottom, controlsBottomPadding)
                // 中ディテント（320）以上に開いたらフェードアウトして非表示
                .opacity(areControlsVisible ? 1 : 0)
                .animation(.easeInOut(duration: 0.2), value: areControlsVisible)
            }
        }
        // オフラインのとき（とオンラインに戻って送信待ちを送っている間）は、地図の上部に通信状態を出す
        .overlay(alignment: .top) {
            NetworkStatusBadge(pendingCount: allMemories.filter(\.isPending).count)
                .padding(.top, 8)
        }
        // キーボードが出ても地図とボタンの大きさ・位置は変えない。
        // 地図は全画面の下に敷いているだけなので、キーボードを避けると地図が縮んで描き直され、重くなる
        // （カードやシートの検索欄にキーボードが出るたびに、隠れている地図の中心が動いていた）
        .ignoresSafeArea(.keyboard)
        .task {
            // オフラインでもすぐピンを出せるよう、まず前回の一覧を出してから最新を取りに行く
            if memories.isEmpty {
                memories = MemoryCache.load()
            }
            await loadMemories()
            // 読み込み終わったら（オフラインで取得できなかったときは保存しておいた一覧で）カメラを合わせる。
            // ピンの数が前と同じだと下の onChange が呼ばれないので、ここで合わせる
            hasFinishedInitialLoad = true
            updateInitialCamera()
        }
        // ピンの取得・現在地の更新に合わせて初期カメラを「全ピン＋現在地が収まる」位置へ合わせる
        .onChange(of: allMemories.count) { _, _ in
            updateInitialCamera()
        }
        // 出す思い出を切り替えたら、フォーカスのモードで見ているときは、出ている思い出に合わせ直す
        .onChange(of: showsOnlyMyMemories) { _, _ in
            refocus()
        }
        // 送信待ちの思い出を送れたら、サーバーでの ID の付いた一覧を取り直す
        .onChange(of: OfflinePostQueue.shared.sentMemories.count) { oldCount, newCount in
            if newCount > oldCount { Task { await loadMemories() } }
        }
        // 選んでいた送信待ちの思い出が、送れずに下書きへ移された（サーバーに断られた）ときは、詳細シートを閉じる
        .onChange(of: OfflinePostQueue.shared.items.count) { _, _ in
            let queue = OfflinePostQueue.shared
            guard let memory = memoryFocus?.memory, memory.isPending,
                  queue.sentIDs[memory.id] == nil,
                  !queue.items.contains(where: { $0.placeholderID == memory.id }) else { return }
            memoryFocus = nil
        }
        .onChange(of: locationManager.userCoordinate?.latitude) { _, _ in
            updateInitialCamera()
        }
        // シートから指を離して止まる先のディテントが決まったら、その高さで中央を計算してカメラを動かす
        // （シートの吸着アニメーションと同時にマップも動く）
        .onChange(of: sheetDetent) { _, _ in
            refocus()
        }
        .onChange(of: detailDetent) { _, _ in
            refocus()
        }
        // 詳細シートが閉じられたら（選択解除）、一覧シートを選ぶ前の高さへ戻し、元のモードのフォーカスへ戻す
        .onChange(of: memoryFocus?.memory.id) { _, newID in
            if newID == nil {
                // 詳細シートを最大にしていてボタンが隠れていたかを、高さを戻す前に覚えておく
                let wereControlsVisible = sheetHeight < Self.midHeight + 1 && detailSheetHeight < Self.midHeight + 1
                detailSheetTopY = nil
                detailSheetHeight = 0
                if let detentBeforeDetail {
                    sheetDetent = detentBeforeDetail
                    self.detentBeforeDetail = nil
                }
                // 詳細シートが下がり、一覧シートが元の高さへ戻る間もボタンを留める
                startSheetSwitch(wereControlsVisible: wereControlsVisible)
                if let cameraBeforeDetail, cameraBeforeDetail.isPositionedByUser {
                    // 選ぶ前に自分で地図を動かしていたときは、その位置と縮尺へそのまま戻す
                    mapController.restore(cameraBeforeDetail, animated: true)
                } else {
                    // フォーカスボタンのモードで見ていたときは、戻った一覧シートの高さでそのモードに合わせ直す
                    refocus()
                }
                cameraBeforeDetail = nil
            }
        }
        // 選んだ思い出が変わるたびにルートを取り直す（前の取得は自動でキャンセルされる）
        .task(id: memoryFocus.map { "\($0.memory.id)-\($0.includesUserLocation)" }) {
            await loadRoute()
        }
        // 検索バーの実測で最小ディテントの高さが変わったら、最小で止まっている選択も新しい高さへ合わせる
        .onChange(of: collapsedHeight) { oldHeight, newHeight in
            if sheetDetent == .height(oldHeight) {
                sheetDetent = .height(newHeight)
            }
        }
        // 下から出てくる一覧シート（検索バー付き）
        .sheet(isPresented: $isListPresented) {
            MemoryListSheet(memories: shownMemories, searchText: $searchText, searchBarHeight: $searchBarHeight, sheetHeight: $sheetHeight, onSelectMemory: selectMemory, onMemoryAdded: {
                // 追加した思い出をピンと一覧に出すため、取り直す
                Task { await loadMemories() }
            })
                // 画面上のシート上端の位置をフレームごとに求め、ボタン側へ伝える
                .background {
                    SheetTopReader(onChange: { _ in }, onChangeWithAnimating: { newTopY, isAnimating in
                        // シートの動きはフレームごとに計算済みなので、こちらでアニメーションは付けない
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            sheetTopY = newTopY
                            // 補正に使う範囲（中ディテント以下）にいる間だけ、隠れる高さとシートの高さのずれを測っておく。
                            // 吸着アニメーション中は、上端は表示中の位置なのに sheetHeight は止まる先の値へ飛んでいて
                            // ずれを正しく測れないので、アニメーションしていないときだけ測る
                            if sheetHeight <= Self.midHeight && !isAnimating {
                                hiddenHeightOffset = controlsAreaMaxY - newTopY - sheetHeight
                            }
                            // 一覧シートだけが出ていて中くらいで止まっているときの、ボタンの実際の位置を覚えておく
                            if !isAnimating && !isSwitchingSheets && memoryFocus == nil
                                && sheetDetent == .height(Self.midHeight) && abs(sheetHeight - Self.midHeight) < 10 {
                                midRestingControlsPadding = max(controlsAreaMaxY - newTopY, 0) + 16
                            }
                        }
                    })
                    .ignoresSafeArea()
                }
                .presentationDetents([.height(collapsedHeight), .height(Self.midHeight), .large], selection: $sheetDetent)
                .presentationBackgroundInteraction(.enabled(upThrough: .height(Self.midHeight)))
                .presentationDragIndicator(.visible)
                .interactiveDismissDisabled()
                // 選んだ思い出の詳細シート（一覧シートの上に重ねて出す。下へスワイプでも閉じられる）
                .sheet(item: selectedMemory) { memory in
                    // 送信待ちのまま開いていて送れたときは、送信待ちの表示を消すため、サーバーでの思い出に読み替えて出す
                    MemoryDetailSheet(memory: resolved(memory), route: route) {
                        memoryFocus = nil
                    }
                    // 詳細シートの上端も追いかけ、マップのボタンが隠れないようにする
                    .background {
                        SheetTopReader { newTopY in
                            var transaction = Transaction()
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                detailSheetTopY = newTopY
                            }
                        }
                        .ignoresSafeArea()
                    }
                    // 詳細シートの高さを計測し、マップのボタンを隠すかの判定に使う
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { newHeight in
                        detailSheetHeight = newHeight
                    }
                    .presentationDetents([.height(Self.midHeight), .large], selection: $detailDetent)
                    .presentationBackgroundInteraction(.enabled(upThrough: .height(Self.midHeight)))
                    .presentationDragIndicator(.visible)
                }
        }
    }
}

#Preview {
    MemoryMapView()
}
