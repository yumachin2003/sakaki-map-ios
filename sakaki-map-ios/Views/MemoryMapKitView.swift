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
    MemoryMapView のボタン類と同じく「セーフエリアの内側」を基準にする。 */
struct MemoryMapKitView: UIViewRepresentable {
    /// カメラを動かす窓口（MKMapView もここが持つ）
    let controller: MemoryMapController
    /// 地図に出す思い出
    var memories: [Memory]
    /// ログイン中のアカウントの ID（自分が投稿した思い出の吹き出しを緑にする）
    var myAccountID: Int?
    /// 選んでいる思い出（そのピンを選んだ状態で大きく出す）
    var selectedID: Memory.ID?
    /// 現在地から選んだ思い出までのルート
    var route: MKRoute?
    /// ピンが押された
    var onSelect: (Memory) -> Void

    func makeUIView(context: Context) -> MKMapView {
        let mapView = controller.mapView
        mapView.delegate = context.coordinator
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.syncAnnotations(in: mapView)
        coordinator.syncRoute(in: mapView)
        coordinator.syncSelection(in: mapView)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: MemoryMapKitView
        /// 前回地図に載せた思い出の中身（変わっていなければピンを付け直さない）
        private var lastKeys: [String] = []
        /// 今地図に載せているルートの線
        private var currentPolyline: MKPolyline?
        /** こちらから選ぼうとしている吹き出し（押した吹き出し・選んでいる思い出）。
            地図は自分でも押された場所の吹き出しを選ぶが、重なっているときは押したものと違う吹き出しを選ぶことがあり、
            しかもダブルタップを待ってから遅れて選ぶので、こちらで選んだ思い出が別の思い出に置き換わってしまう。
            そのため、ここに入れたもの以外が選ばれたときは取り消す */
        private weak var requestedSelection: MemoryAnnotation?

        init(parent: MemoryMapKitView) {
            self.parent = parent
        }

        // MARK: - SwiftUI の状態を地図へ反映する

        /// 思い出のピンを、渡された一覧に合わせて付け外しする
        func syncAnnotations(in mapView: MKMapView) {
            // シートを動かしている間は毎フレーム呼ばれるので、中身が変わっていなければ何もしない
            let myAccountID = parent.myAccountID
            let keys = parent.memories.map { MemoryAnnotation.key($0, myAccountID: myAccountID) }
            guard keys != lastKeys else { return }
            lastKeys = keys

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
        func syncRoute(in mapView: MKMapView) {
            let polyline = parent.route?.polyline
            guard polyline !== currentPolyline else { return }
            if let currentPolyline {
                mapView.removeOverlay(currentPolyline)
            }
            if let polyline {
                mapView.addOverlay(polyline, level: .aboveRoads)
            }
            currentPolyline = polyline
        }

        /// 選んでいる思い出のピンを選んだ状態にする（選んでいなければ外す）
        func syncSelection(in mapView: MKMapView) {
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
            requestedSelection = annotation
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
                guard memoryAnnotation === requestedSelection else {
                    mapView.deselectAnnotation(memoryAnnotation, animated: false)
                    return
                }
                requestedSelection = nil
                // ピンを押したら、一覧から選んだときと同じようにその思い出へフォーカスして詳細シートを出す
                guard memoryAnnotation.memory.id != parent.selectedID else { return }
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

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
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

    /// カメラ距離1mあたりに、地図（画面の端まで）の縦全体へ映る緯度幅
    @ObservationIgnored private var fullLatitudeDeltaPerMeter: Double?
    @ObservationIgnored private var storedMapView: LayoutReportingMapView?

    /// 地図。初めて使うときに作る（MemoryMapView が作り直されるたびに作らないように）
    var mapView: MKMapView {
        if let storedMapView { return storedMapView }
        let mapView = LayoutReportingMapView()
        // ボタン類は MemoryMapView 側で出すので、地図の標準のものは出さない
        mapView.showsCompass = false
        mapView.showsScale = false
        mapView.showsUserLocation = true
        // 最初は長野大学を見る（データを取得したら全ピン＋現在地が収まる位置へ合わせる）
        mapView.camera = MKMapCamera(lookingAtCenter: .nagano_univ, fromDistance: 60000, pitch: 0, heading: 0)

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

        storedMapView = mapView
        return mapView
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

/// 地図の方位磁針（北を向いていても常に出す。渡された枠の中央に置く）
struct MemoryMapCompass: UIViewRepresentable {
    let controller: MemoryMapController

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        let button = MKCompassButton(mapView: controller.mapView)
        button.compassVisibility = .visible
        button.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            button.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {}
}
