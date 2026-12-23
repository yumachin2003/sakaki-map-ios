//
//  MemoryMapKitView.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/20.
//

import SwiftUI
import MapKit

/** === 思い出の地図（MKMapView） ===
    思い出をリキッドグラスの吹き出しで出すため、MKMapView を使う。
    ピンや吹き出しは、重なってもまとめず、隠さずにすべて出す。

    地図は画面の端まで（セーフエリアの外まで）描くが、カメラを合わせるときの計算は
    MemoryMapView のボタン類と同じく「セーフエリアの内側」を基準にする。

    標準の地図と航空写真を待たずに切り替えられるよう、低電力モードでないときは、
    今の地図の上に、もう一方の表示方式の地図（予備の地図）をほぼ透明にして重ねて描いておく（MemoryMapController）。
    吹き出し・ルート・選択は、どちらの地図にも同じように載せておき、切り替えるときは予備の地図をはっきり出すだけにする。 */
struct MemoryMapKitView: UIViewRepresentable {
    /// カメラを動かす窓口（MKMapView もここが持つ）
    let controller: MemoryMapController
    /// 地図に出す思い出
    var memories: [Memory]
    /// ログイン中のアカウントの ID（自分が投稿した思い出の吹き出しを青にする）
    var myAccountID: Int?
    /// 選んでいる思い出（そのピンを選んだ状態で大きく出す）
    var selectedID: Memory.ID?
    /// 現在地から選んだ思い出までのルート
    var route: MKRoute?
    /// 航空写真で出すか（false なら標準の地図）
    var showsSatellite = false
    /// ピンが押された
    var onSelect: (Memory) -> Void

    func makeUIView(context: Context) -> UIView {
        let coordinator = context.coordinator
        controller.delegate = coordinator
        // 予備の地図を作ったときは、吹き出しなどを載せる
        controller.onMapsChanged = { [weak coordinator] in coordinator?.syncContents() }
        return controller.containerView
    }

    func updateUIView(_ container: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.syncMapStyle()
        coordinator.syncContents()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: MemoryMapKitView
        /// 地図ごとの、前回載せた思い出の中身（変わっていなければピンを付け直さない）
        private var lastKeys: [ObjectIdentifier: [String]] = [:]
        /// 前回合わせた表示方式（航空写真か。まだ合わせていなければ nil）
        private var lastShowsSatellite: Bool?
        /** 低電力モードで表示方式を切り替えている間、上に重ねておく切り替え前の地図の画像。
            予備の地図が無いときは、今の地図の表示方式を付け替えるので、地図を一から描き直す。
            描き終わるまでこれで隠し、描き終わったらフェードで消す */
        private var crossfadeSnapshot: UIView?
        /// 切り替えたあと、新しい表示方式で描き始めたか（描き始める前の「描き終わった」の知らせで消さないように）
        private var hasStartedRenderingAfterSwitch = false
        /** こちらから選ぼうとしている吹き出し（押した吹き出し・選んでいる思い出）。
            地図は自分でも押された場所の吹き出しを選ぶが、重なっているときは押したものと違う吹き出しを選ぶことがあり、
            しかもダブルタップを待ってから遅れて選ぶので、こちらで選んだ思い出が別の思い出に置き換わってしまう。
            そのため、ここに入れたもの以外が選ばれたときは取り消す（2枚の地図で続けて選ぶので、複数入れられるようにする） */
        private let requestedSelections = NSHashTable<MemoryAnnotation>.weakObjects()

        init(parent: MemoryMapKitView) {
            self.parent = parent
        }

        // MARK: - SwiftUI の状態を地図へ反映する

        /// 地図の表示方式（標準の地図・航空写真）を合わせる（変わったときだけ切り替える）
        func syncMapStyle() {
            let showsSatellite = parent.showsSatellite
            guard showsSatellite != lastShowsSatellite else { return }
            let controller = parent.controller
            // 最初に合わせるとき（地図を作ったとき）は、動きを付けずにそのまま切り替える。
            // 予備の地図が無いとき（低電力モード）は、今の地図を描き直すので、描き終わるまで切り替え前の地図を重ねておく
            let isFirst = lastShowsSatellite == nil
            if !isFirst && !controller.hasStandbyMap {
                coverWithSnapshot(controller.mapView)
            }
            lastShowsSatellite = showsSatellite
            controller.setShowsSatellite(showsSatellite, animated: !isFirst)
        }

        /// 今の地図を画像にして上に重ねる（新しい表示方式を描き終わるまで、描きかけの地図を見せないように）
        private func coverWithSnapshot(_ mapView: MKMapView) {
            // 続けて切り替えたときは、前に重ねた画像を外してから撮り直す
            crossfadeSnapshot?.removeFromSuperview()
            guard let snapshot = mapView.snapshotView(afterScreenUpdates: false) else { return }
            snapshot.frame = mapView.bounds
            snapshot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            // 重ねている間も、下の地図を触れるようにする
            snapshot.isUserInteractionEnabled = false
            mapView.addSubview(snapshot)
            crossfadeSnapshot = snapshot
            hasStartedRenderingAfterSwitch = false

            // 描き終わりの知らせが来ないときも、いつまでも重ねたままにしない
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self, weak snapshot] in
                guard let self, let snapshot, snapshot === self.crossfadeSnapshot else { return }
                self.fadeOutSnapshot()
            }
        }

        /// 重ねていた切り替え前の地図を、フェードで消す
        private func fadeOutSnapshot() {
            guard let snapshot = crossfadeSnapshot else { return }
            crossfadeSnapshot = nil
            UIView.animate(withDuration: 0.35, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                snapshot.alpha = 0
            } completion: { _ in
                snapshot.removeFromSuperview()
            }
        }

        /// 吹き出し・ルート・選択を、すべての地図（今の地図と予備の地図）へ反映する
        func syncContents() {
            let mapViews = parent.controller.allMapViews
            // 外した地図のぶんは忘れる
            let ids = Set(mapViews.map(ObjectIdentifier.init))
            lastKeys = lastKeys.filter { ids.contains($0.key) }
            for mapView in mapViews {
                syncAnnotations(in: mapView)
                syncRoute(in: mapView)
                syncSelection(in: mapView)
            }
        }

        /// 思い出のピンを、渡された一覧に合わせて付け外しする
        private func syncAnnotations(in mapView: MKMapView) {
            // シートを動かしている間は毎フレーム呼ばれるので、中身が変わっていなければ何もしない
            let myAccountID = parent.myAccountID
            let keys = parent.memories.map { MemoryAnnotation.key($0, myAccountID: myAccountID) }
            let id = ObjectIdentifier(mapView)
            guard keys != lastKeys[id] else { return }
            lastKeys[id] = keys

            let current = mapView.annotations.compactMap { $0 as? MemoryAnnotation }
            let newKeys = Set(keys)
            let currentKeys = Set(current.map(\.key))

            let removed = current.filter { !newKeys.contains($0.key) }
            let added = parent.memories
                .filter { !currentKeys.contains(MemoryAnnotation.key($0, myAccountID: myAccountID)) }
                .map { MemoryAnnotation($0, isMine: MemoryAnnotation.isMine($0, myAccountID: myAccountID)) }
            mapView.removeAnnotations(removed)
            mapView.addAnnotations(added)
        }

        /// ルートの線を付け替える
        private func syncRoute(in mapView: MKMapView) {
            let polyline = parent.route?.polyline
            let current = mapView.overlays.compactMap { $0 as? MKPolyline }
            let stale = current.filter { $0 !== polyline }
            if !stale.isEmpty {
                mapView.removeOverlays(stale)
            }
            if let polyline, !current.contains(where: { $0 === polyline }) {
                mapView.addOverlay(polyline, level: .aboveRoads)
            }
        }

        /// 選んでいる思い出のピンを選んだ状態にする（選んでいなければ外す）
        private func syncSelection(in mapView: MKMapView) {
            let selectedMemories = mapView.selectedAnnotations.compactMap { $0 as? MemoryAnnotation }
            guard let id = parent.selectedID else {
                for annotation in selectedMemories {
                    mapView.deselectAnnotation(annotation, animated: true)
                }
                return
            }
            guard !selectedMemories.contains(where: { $0.memory.id == id }) else { return }
            // ほかのピンを外した直後は、まだ地図に出ていなくて選べないことがあるので、次の描画で選ぶ
            DispatchQueue.main.async { [weak self, weak mapView] in
                guard let self, let mapView, self.parent.selectedID == id,
                      let annotation = mapView.annotations
                        .compactMap({ $0 as? MemoryAnnotation })
                        .first(where: { $0.memory.id == id }),
                      !mapView.selectedAnnotations.contains(where: { $0 === annotation }) else { return }
                self.select(annotation, in: mapView, animated: true)
            }
        }

        /// 吹き出しを選ぶ（地図が自分で選んだものと区別できるよう、こちらから選んだ印を付けてから選ぶ）
        private func select(_ annotation: MemoryAnnotation, in mapView: MKMapView, animated: Bool) {
            requestedSelections.add(annotation)
            mapView.selectAnnotation(annotation, animated: animated)
        }

        // MARK: - ピンの見た目

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            switch annotation {
            case let memoryAnnotation as MemoryAnnotation:
                // 思い出は、リキッドグラスの吹き出しで出す（写真や詳細がなければ名前だけ）
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: MemoryBubbleAnnotationView.reuseID) as? MemoryBubbleAnnotationView
                    ?? MemoryBubbleAnnotationView(annotation: memoryAnnotation, reuseIdentifier: MemoryBubbleAnnotationView.reuseID)
                view.annotation = memoryAnnotation
                // 重なっても隠さずに出す
                view.displayPriority = .required
                view.canShowCallout = false
                view.configure(with: memoryAnnotation.memory, isMine: memoryAnnotation.isMine)
                // 押したらすぐ選ぶ（選ばれると didSelect から、その思い出へフォーカスして詳細シートを出す）
                view.onTap = { [weak self, weak mapView, weak memoryAnnotation] in
                    guard let self, let mapView, let memoryAnnotation,
                          !mapView.selectedAnnotations.contains(where: { $0 === memoryAnnotation }) else { return }
                    self.select(memoryAnnotation, in: mapView, animated: true)
                }
                return view

            default:
                // 現在地は標準の青い点のまま
                return nil
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let polyline = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: polyline)
            renderer.strokeColor = .systemBlue
            renderer.lineWidth = 6
            return renderer
        }

        func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
            // 選んでいる思い出のピンがあとから出てきたときに、選び直す
            syncSelection(in: mapView)
        }

        // MARK: - ピンを押したとき

        func mapView(_ mapView: MKMapView, didSelect annotation: any MKAnnotation) {
            switch annotation {
            case let memoryAnnotation as MemoryAnnotation:
                // 地図が自分で選んだもの（重なった吹き出しで、押したものと違うもの）は取り消す。
                // 選んでいた思い出は didDeselect から選び直される
                guard requestedSelections.contains(memoryAnnotation) else {
                    mapView.deselectAnnotation(memoryAnnotation, animated: false)
                    return
                }
                requestedSelections.remove(memoryAnnotation)
                // ピンを押したら、一覧から選んだときと同じようにその思い出へフォーカスして詳細シートを出す
                // （予備の地図は、今の地図に合わせて選んでいるだけなので何もしない）
                guard mapView === parent.controller.mapView,
                      memoryAnnotation.memory.id != parent.selectedID else { return }
                parent.onSelect(memoryAnnotation.memory)

            default:
                // 現在地は選んでも何もしない
                mapView.deselectAnnotation(annotation, animated: false)
            }
        }

        func mapView(_ mapView: MKMapView, didDeselect annotation: any MKAnnotation) {
            switch annotation {
            case let memoryAnnotation as MemoryAnnotation:
                // 選んでいる間はピンを大きく出したままにする（地図の空いたところを押しても外さない。閉じるのは詳細シートで行う）
                let id = memoryAnnotation.memory.id
                guard parent.selectedID == id else { return }
                DispatchQueue.main.async { [weak self, weak mapView] in
                    guard let self, let mapView, self.parent.selectedID == id,
                          mapView.annotations.contains(where: { $0 === memoryAnnotation }) else { return }
                    self.select(memoryAnnotation, in: mapView, animated: false)
                }

            default:
                break
            }
        }

        // MARK: - カメラ

        func mapViewWillStartRenderingMap(_ mapView: MKMapView) {
            if crossfadeSnapshot != nil, mapView === parent.controller.mapView {
                hasStartedRenderingAfterSwitch = true
            }
        }

        /// 表示方式を切り替えたあと、新しい表示方式で描き終わったら、重ねていた切り替え前の地図をフェードで消す
        func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
            guard mapView === parent.controller.mapView else { return }
            // 今の地図を初めて描き終えたら、予備の地図を作る
            parent.controller.currentMapDidFinishRendering()
            guard crossfadeSnapshot != nil, hasStartedRenderingAfterSwitch else { return }
            fadeOutSnapshot()
        }

        /// 地図が動いている間（回している間も）、方位磁針の向きを合わせる
        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            guard mapView === parent.controller.mapView else { return }
            parent.controller.updateHeading()
        }

        /// 今の地図のカメラが止まったら、予備の地図のカメラも合わせる（切り替えたときに同じ場所が見えているように）。
        /// 動いている間も毎回合わせると、2枚の地図を同時に描き続けて落ちることがあったので、止まったときだけにする
        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            guard mapView === parent.controller.mapView else { return }
            parent.controller.updateHeading()
            parent.controller.syncStandbyCamera()
            parent.controller.measureScale()
        }
    }
}

/// 思い出1件のピン
final class MemoryAnnotation: NSObject, MKAnnotation {
    let memory: Memory
    let coordinate: CLLocationCoordinate2D
    let title: String?
    /// 自分が投稿した思い出か
    let isMine: Bool

    init(_ memory: Memory, isMine: Bool) {
        self.memory = memory
        self.coordinate = memory.coordinate
        self.title = memory.name
        self.isMine = isMine
    }

    /// 自分が投稿した思い出か（送信待ちの思い出は、ログイン中のアカウントのものだけを出しているので自分のもの）
    static func isMine(_ memory: Memory, myAccountID: Int?) -> Bool {
        memory.isPending || (myAccountID != nil && memory.accountID == myAccountID)
    }

    /// ピンを付け直すかの判定に使う、思い出の中身
    var key: String { Self.key(memory, isMine: isMine) }

    static func key(_ memory: Memory, myAccountID: Int?) -> String {
        key(memory, isMine: isMine(memory, myAccountID: myAccountID))
    }

    private static func key(_ memory: Memory, isMine: Bool) -> String {
        "\(memory.id)|\(memory.name)|\(memory.latitude)|\(memory.longitude)|\(memory.detail ?? "")|\(memory.imageUrl?.first ?? "")|\(isMine)"
    }
}

/** === 地図のカメラを動かす窓口 ===
    MKMapView を持ち、MemoryMapView から「セーフエリアの内側に、この範囲を収める」といった形でカメラを動かす。
    ユーザーが指で地図を動かしたかも見ておく（SwiftUI の Map の positionedByUser の代わり）。 */
@Observable
final class MemoryMapController: NSObject, UIGestureRecognizerDelegate {
    /// ユーザーが指で地図を動かしたか（コードからカメラを合わせると false に戻る）
    private(set) var isPositionedByUser = false
    /** カメラ距離1mあたりに、セーフエリアの内側の縦全体へ映る緯度幅（真上から見ているときに実測する）。
        高度を指定してフォーカスするときに、見える範囲の中央へ合わせるのに使う */
    private(set) var latitudeDeltaPerMeter: Double?

    /// 今の地図の向き（北から時計回りの角度）。方位磁針を回すのに使う
    private(set) var heading: CLLocationDirection = 0

    /// カメラ距離1mあたりに、地図（画面の端まで）の縦全体へ映る緯度幅
    @ObservationIgnored private var fullLatitudeDeltaPerMeter: Double?
    /// 今の地図（前に出していて、触れる地図）
    @ObservationIgnored private var storedMapView: LayoutReportingMapView?
    /** 予備の地図（今の地図の上に、ほぼ透明にして重ね、もう一方の表示方式を描いておく。触れない）。
        今の地図の後ろに完全に隠すと、iOS が描く先（drawable）を渡さなくなり、MapKit が描けずに落ちることがあったので、
        前に重ねて、見えないくらい薄く（standbyAlpha）だけ画面に出しておく。
        低電力モードになって外すときは、先にここから外してから、少し待って画面から外す。
        前後を入れ替えるだけで表示方式を切り替えられるが、地図を2枚描くぶん電池を使うので、低電力モードでは持たない */
    @ObservationIgnored private var standbyMapView: LayoutReportingMapView?
    /// 予備の地図の不透明度（見えないくらい薄く、でも画面には出ている扱いになるように）
    private static let standbyAlpha: CGFloat = 0.02
    /// 今の地図を一度でも描き終えたか（描き終えるまでは予備の地図を作らない）
    @ObservationIgnored private var hasRenderedCurrentMap = false
    /// 2枚の地図を重ねて入れる入れ物
    @ObservationIgnored private var storedContainerView: UIView?
    /// 地図を作ったときの標準の地図の設定（標準の地図の見え方を変えないよう、これを写して使う）
    @ObservationIgnored private var standardConfiguration: MKMapConfiguration?
    /// 今の地図が航空写真か
    @ObservationIgnored private var showsSatellite = false
    /// 地図の知らせを受け取るもの（予備の地図にも同じものを付ける。地図の表示が作り直されたら付け替える）
    @ObservationIgnored weak var delegate: (any MKMapViewDelegate)? {
        didSet {
            storedMapView?.delegate = delegate
            standbyMapView?.delegate = delegate
        }
    }
    /// 予備の地図を作ったときに呼ばれる（吹き出しなどを載せる）
    @ObservationIgnored var onMapsChanged: (() -> Void)?

    /// 今の地図。初めて使うときに作る（MemoryMapView が作り直されるたびに作らないように）
    var mapView: MKMapView {
        if let storedMapView { return storedMapView }
        let mapView = makeMapView(showsSatellite: false)
        // 最初は長野大学を見る（データを取得したら全ピン＋現在地が収まる位置へ合わせる）
        mapView.camera = MKMapCamera(lookingAtCenter: .nagano_univ, fromDistance: 60000, pitch: 0, heading: 0)
        storedMapView = mapView
        return mapView
    }

    /// 今の地図と予備の地図（予備の地図は無いこともある）
    var allMapViews: [MKMapView] {
        [mapView] + (standbyMapView.map { [$0] } ?? [])
    }

    /// 予備の地図を持っているか（持っていれば、表示方式を待たずに切り替えられる）
    var hasStandbyMap: Bool { standbyMapView != nil }

    /// 地図を入れる入れ物。初めて使うときに作り、低電力モードでなければ予備の地図も作る
    var containerView: UIView {
        if let storedContainerView { return storedContainerView }
        let container = UIView()
        let mapView = mapView
        mapView.delegate = delegate
        mapView.frame = container.bounds
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(mapView)
        storedContainerView = container

        // 低電力モードを切り替えたら（デバッグで切り替えたときも）、予備の地図を作る・外す
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(powerStateDidChange),
            name: PowerMonitor.didChangeNotification,
            object: nil
        )
        // 予備の地図は、今の地図を初めて描き終えてから作る（currentMapDidFinishRendering）
        return container
    }

    /** 今の地図を描き終えたときに呼ぶ。まだ予備の地図が無ければ作る。
        起動したばかりで地図の大きさがまだ決まらないうちに2枚とも描こうとすると、
        描く先（drawable）を受け取れずに MapKit が落ちることがあったので、今の地図が落ち着いてから作る */
    func currentMapDidFinishRendering() {
        hasRenderedCurrentMap = true
        // まだ作れていなければ作る（大きさが決まっていなかったときは、次に描き終えたときにもう一度試す）
        if standbyMapView == nil {
            updateStandbyMap()
        }
    }

    /// 表示方式を切り替える。予備の地図があれば前後を入れ替え（animated なら新しい地図をフェードで出す）、
    /// 無ければ今の地図の表示方式を付け替える（描き直すので少し時間がかかる）
    func setShowsSatellite(_ newValue: Bool, animated: Bool) {
        guard newValue != showsSatellite else { return }
        showsSatellite = newValue
        guard let standby = standbyMapView, let container = storedContainerView,
              let current = storedMapView else {
            mapView.preferredConfiguration = configuration(showsSatellite: newValue)
            return
        }

        // 予備の地図をはっきり出して触れるようにし、今までの地図を予備に回す
        syncStandbyCamera()
        standby.isUserInteractionEnabled = true
        current.isUserInteractionEnabled = false
        standby.pendingLayoutAction = current.pendingLayoutAction
        current.pendingLayoutAction = nil
        storedMapView = standby
        standbyMapView = current
        updateHeading()

        // 予備の地図は前に重ねているので、薄いところから濃くすると、そのままクロスフェードになる
        container.bringSubviewToFront(standby)
        let makeStandby = { [weak self, weak container, weak current] in
            // 古い地図を、薄くして前に重ね、予備にする（続けて切り替えて、もう予備でなくなっていたら何もしない）
            guard let self, let container, let current, self.standbyMapView === current else { return }
            container.bringSubviewToFront(current)
            current.alpha = Self.standbyAlpha
        }
        if animated {
            UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                standby.alpha = 1
            } completion: { _ in
                makeStandby()
            }
        } else {
            standby.alpha = 1
            makeStandby()
        }
    }

    /// 方位磁針に出す向きを、今の地図の向きに合わせる（変わっていなければ何もしない）
    func updateHeading() {
        let newHeading = mapView.camera.heading
        if abs(newHeading - heading) > 0.1 {
            heading = newHeading
        }
    }

    /// 地図を回して北を上にする（方位磁針を押したとき）
    func rotateToNorth() {
        let camera = mapView.camera.copy() as! MKMapCamera
        guard camera.heading != 0 else { return }
        camera.heading = 0
        mapView.setCamera(camera, animated: true)
    }

    /// 予備の地図のカメラを、今の地図に合わせる
    func syncStandbyCamera() {
        guard let standby = standbyMapView, let current = storedMapView else { return }
        standby.camera = current.camera.copy() as! MKMapCamera
    }

    /// 低電力モードが切り替わった（PowerMonitor がメインスレッドで送る）
    @objc private func powerStateDidChange() {
        updateStandbyMap()
    }

    /// 低電力モードでなければ予備の地図を作り、低電力モードなら外す（電池を使いすぎないように）
    private func updateStandbyMap() {
        guard hasRenderedCurrentMap, let container = storedContainerView, let current = storedMapView,
              container.bounds.width > 0, container.bounds.height > 0 else { return }
        let wantsStandby = !PowerMonitor.shared.isLowPowerModeEnabled
        if wantsStandby, standbyMapView == nil {
            // もう一方の表示方式の地図を、今の地図の上にほぼ透明にして作る
            let standby = makeMapView(showsSatellite: !showsSatellite, frame: container.bounds)
            standby.isUserInteractionEnabled = false
            standby.delegate = delegate
            standby.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            standby.camera = current.camera.copy() as! MKMapCamera
            standby.alpha = Self.standbyAlpha
            container.addSubview(standby)
            standbyMapView = standby
            onMapsChanged?()
        } else if !wantsStandby, let standby = standbyMapView {
            standbyMapView = nil
            onMapsChanged?()
            // 描いている途中で画面から外すと、描く先が無いまま描こうとしてしまうので、
            // まず隠して吹き出しなどを片付け、描くのが止まってから外す
            standby.isHidden = true
            standby.delegate = nil
            standby.removeAnnotations(standby.annotations)
            standby.removeOverlays(standby.overlays)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                standby.removeFromSuperview()
            }
        }
    }

    /// 地図を1枚作る（標準のボタン類は出さず、現在地を出し、ユーザーが動かしたことが分かるようにする）
    private func makeMapView(showsSatellite: Bool, frame: CGRect = .zero) -> LayoutReportingMapView {
        // 入れ物の大きさが決まっていれば、最初からその大きさで作る（大きさ0の地図を描こうとしないように）
        let mapView = LayoutReportingMapView(frame: frame)
        // ボタン類は MemoryMapView 側で出すので、地図の標準のものは出さない
        mapView.showsCompass = false
        mapView.showsScale = false
        mapView.showsUserLocation = true
        // 最初に作った地図の標準の設定を覚えておき、標準の地図はいつもそれで出す
        if standardConfiguration == nil {
            standardConfiguration = mapView.preferredConfiguration
        }
        mapView.preferredConfiguration = configuration(showsSatellite: showsSatellite)

        // ユーザーが地図を動かし始めたことを知るための認識（地図の標準の操作と同時に認識させる）
        let recognizers: [UIGestureRecognizer] = [
            UIPanGestureRecognizer(target: self, action: #selector(userDidMoveMap(_:))),
            UIPinchGestureRecognizer(target: self, action: #selector(userDidMoveMap(_:))),
            UIRotationGestureRecognizer(target: self, action: #selector(userDidMoveMap(_:))),
            {
                let doubleTap = UITapGestureRecognizer(target: self, action: #selector(userDidMoveMap(_:)))
                doubleTap.numberOfTapsRequired = 2
                return doubleTap
            }(),
        ]
        for recognizer in recognizers {
            recognizer.delegate = self
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesEnded = false
            mapView.addGestureRecognizer(recognizer)
        }
        return mapView
    }

    /** 表示方式の設定。航空写真は、地名や道路の名前も重ねたもの（マップ App の「航空写真」と同じ）。
        航空写真は平らに描く（立体的な地形にすると描くのが重く、2枚の地図を同時に描いたときに
        描く先（drawable）の受け取りが間に合わず MapKit が落ちることがあったので、負荷を下げる）。
        標準の地図は、最初に作った地図の設定を写したもの（1つの設定を2枚の地図で使い回さないように） */
    private func configuration(showsSatellite: Bool) -> MKMapConfiguration {
        if showsSatellite {
            return MKHybridMapConfiguration(elevationStyle: .flat)
        }
        return (standardConfiguration?.copy() as? MKMapConfiguration) ?? MKStandardMapConfiguration()
    }

    @objc private func userDidMoveMap(_ recognizer: UIGestureRecognizer) {
        switch recognizer.state {
        case .began, .ended where recognizer is UITapGestureRecognizer:
            isPositionedByUser = true
        default:
            break
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    /// 地図のセーフエリアの内側の大きさ
    private var safeBounds: CGRect {
        mapView.bounds.inset(by: mapView.safeAreaInsets)
    }

    /// カメラが止まるたびに、距離あたりの緯度幅を測る
    func measureScale() {
        let mapView = mapView
        let distance = mapView.camera.centerCoordinateDistance
        guard mapView.camera.pitch < 1, distance > 0, mapView.bounds.height > 0 else { return }
        let full = mapView.region.span.latitudeDelta / distance
        fullLatitudeDeltaPerMeter = full
        latitudeDeltaPerMeter = full * safeBounds.height / mapView.bounds.height
    }

    /// region がセーフエリアの内側にちょうど収まるよう、北を上・真上から見るカメラにする
    func setRegion(_ region: MKCoordinateRegion, animated: Bool) {
        isPositionedByUser = false
        let rect = Self.mapRect(for: region)
        whenLaidOut { mapView in
            let padding = mapView.safeAreaInsets
            let camera = mapView.camera
            if camera.heading == 0 && camera.pitch == 0 {
                mapView.setVisibleMapRect(rect, edgePadding: padding, animated: animated)
            } else {
                // 回したり傾けたりしているときは、北を上・真上からに戻してから範囲を合わせる
                let apply = {
                    let flat = mapView.camera.copy() as! MKMapCamera
                    flat.heading = 0
                    flat.pitch = 0
                    mapView.camera = flat
                    mapView.setVisibleMapRect(rect, edgePadding: padding, animated: false)
                }
                if animated {
                    UIView.animate(withDuration: 0.5, animations: apply)
                } else {
                    apply()
                }
            }
        }
    }

    /// camera の中心がセーフエリアの内側の中央に来るよう、北を上・真上から見るカメラにする
    /// 今のカメラと、ユーザーが地図を動かしていたか（あとで同じ見え方へ戻すのに使う）
    struct CameraSnapshot {
        let camera: MKMapCamera
        let isPositionedByUser: Bool
    }

    /// 今のカメラを覚える
    func snapshot() -> CameraSnapshot {
        CameraSnapshot(camera: mapView.camera.copy() as! MKMapCamera, isPositionedByUser: isPositionedByUser)
    }

    /// 覚えておいたカメラ（位置・縮尺・向き）へ戻す。ユーザーが地図を動かしていたかも戻す
    func restore(_ snapshot: CameraSnapshot, animated: Bool) {
        isPositionedByUser = snapshot.isPositionedByUser
        mapView.setCamera(snapshot.camera, animated: animated)
    }

    func setCamera(_ camera: MapCamera, animated: Bool) {
        isPositionedByUser = false
        whenLaidOut { [self] mapView in
            var center = camera.centerCoordinate
            // 地図の中心（画面の端まで含めた中央）と、セーフエリアの内側の中央のずれのぶん、カメラの中心を動かす
            if let fullLatitudeDeltaPerMeter {
                let insets = mapView.safeAreaInsets
                let latitudePerPoint = fullLatitudeDeltaPerMeter * camera.distance / mapView.bounds.height
                center.latitude += latitudePerPoint * (insets.top - insets.bottom) / 2
            }
            let mapCamera = MKMapCamera(lookingAtCenter: center, fromDistance: camera.distance, pitch: 0, heading: 0)
            mapView.setCamera(mapCamera, animated: animated)
        }
    }

    /// 地図の大きさが決まってから action を行う（大きさが決まる前に範囲を合わせると、正しく収まらない）
    private func whenLaidOut(_ action: @escaping (MKMapView) -> Void) {
        let mapView = mapView
        if mapView.bounds.width > 0 && mapView.bounds.height > 0 {
            action(mapView)
        } else {
            storedMapView?.pendingLayoutAction = action
        }
    }

    /// 緯度経度の範囲を、地図上の矩形に直す
    private static func mapRect(for region: MKCoordinateRegion) -> MKMapRect {
        let topLeft = MKMapPoint(CLLocationCoordinate2D(
            latitude: region.center.latitude + region.span.latitudeDelta / 2,
            longitude: region.center.longitude - region.span.longitudeDelta / 2
        ))
        let bottomRight = MKMapPoint(CLLocationCoordinate2D(
            latitude: region.center.latitude - region.span.latitudeDelta / 2,
            longitude: region.center.longitude + region.span.longitudeDelta / 2
        ))
        return MKMapRect(
            x: min(topLeft.x, bottomRight.x),
            y: min(topLeft.y, bottomRight.y),
            width: abs(bottomRight.x - topLeft.x),
            height: abs(bottomRight.y - topLeft.y)
        )
    }
}

/// 大きさが決まったときに、待たせていたカメラの操作を行う地図
private final class LayoutReportingMapView: MKMapView {
    var pendingLayoutAction: ((MKMapView) -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, let action = pendingLayoutAction else { return }
        pendingLayoutAction = nil
        action(self)
    }
}

/** 地図の方位磁針（北を向いていても常に出す）。
    目盛りと「北」と赤い三角を、地図の向きと逆に回して、赤い三角が北を指すようにする。押すと地図を回して北を上にする。
    MapKit の MKCompassButton は、地図を2本指で回しても向きが変わらなかったので、地図の向きから自分で描く */
struct MemoryMapCompass: View {
    let controller: MemoryMapController

    var body: some View {
        Button {
            controller.rotateToNorth()
        } label: {
            ZStack {
                // 30度ごとの目盛り（東西南北は長く）
                ForEach(0..<12, id: \.self) { index in
                    Capsule()
                        .fill(.secondary)
                        .frame(width: 1.5, height: index.isMultiple(of: 3) ? 5 : 3)
                        .offset(y: -17)
                        .rotationEffect(.degrees(Double(index) * 30))
                }
                // 北を指す赤い三角
                CompassNeedleShape()
                    .fill(.red)
                    .frame(width: 7, height: 5)
                    .offset(y: -13)
                Text("北")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .rotationEffect(.degrees(-controller.heading))
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("方位磁針")
        .accessibilityHint("地図を回して北を上にします")
    }
}

/// 方位磁針の、北を指す赤い三角（上向き）
private struct CompassNeedleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
