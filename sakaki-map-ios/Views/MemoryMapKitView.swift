//
//  MemoryMapKitView.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/20.
//

import SwiftUI
import MapKit

/** === 思い出の地図（MKMapView） ===
    SwiftUI の Map には重なったピンをまとめる機能がないので、MKMapView を使う。
    重なったピンは件数の付いたピンにまとまり、押すとそのピンたちが見えるところまでズームする
    （ズームしても分かれないほど近いときは、吹き出しに思い出の一覧を出す）。

    地図は画面の端まで（セーフエリアの外まで）描くが、カメラを合わせるときの計算は
    MemoryMapView のボタン類と同じく「セーフエリアの内側」を基準にする。 */
struct MemoryMapKitView: UIViewRepresentable {
    /// カメラを動かす窓口（MKMapView もここが持つ）
    let controller: MemoryMapController
    /// 地図に出す思い出
    var memories: [Memory]
    /// 選んでいる思い出（そのピンを選んだ状態で大きく出す）
    var selectedID: Memory.ID?
    /// 現在地から選んだ思い出までのルート
    var route: MKRoute?
    /// ピン（またはまとまりの一覧の中の思い出）が押された
    var onSelect: (Memory) -> Void
    /** まとまったピンが押された。そのピンたちの座標を渡し、ズームしたら true を返す。
        ズームしても分かれない（今より寄れない）ときは false を返し、吹き出しに一覧を出す */
    var onSelectCluster: ([CLLocationCoordinate2D]) -> Bool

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
        /// 一覧の吹き出しを出すために、まとまりを選び直している途中か（その間の選択解除では吹き出しを片付けない）
        private var isReselectingCluster = false

        private static let memoryReuseID = "memory"
        private static let clusterReuseID = "cluster"
        private static let clusteringID = "memories"

        init(parent: MemoryMapKitView) {
            self.parent = parent
        }

        // MARK: - SwiftUI の状態を地図へ反映する

        /// 思い出のピンを、渡された一覧に合わせて付け外しする
        func syncAnnotations(in mapView: MKMapView) {
            // シートを動かしている間は毎フレーム呼ばれるので、中身が変わっていなければ何もしない
            let keys = parent.memories.map { MemoryAnnotation.key($0) }
            guard keys != lastKeys else { return }
            lastKeys = keys

            let current = mapView.annotations.compactMap { $0 as? MemoryAnnotation }
            let newKeys = Set(keys)
            let currentKeys = Set(current.map(\.key))

            let removed = current.filter { !newKeys.contains($0.key) }
            let added = parent.memories
                .filter { !currentKeys.contains(MemoryAnnotation.key($0)) }
                .map(MemoryAnnotation.init)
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
            // ほかのピンを外した直後は、まだまとまりの中にいて選べないことがあるので、次の描画で選ぶ
            DispatchQueue.main.async { [weak self, weak mapView] in
                guard let self, let mapView, self.parent.selectedID == id,
                      let annotation = mapView.annotations
                        .compactMap({ $0 as? MemoryAnnotation })
                        .first(where: { $0.memory.id == id }),
                      !mapView.selectedAnnotations.contains(where: { $0 === annotation }) else { return }
                mapView.selectAnnotation(annotation, animated: true)
            }
        }

        // MARK: - ピンの見た目

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            switch annotation {
            case let cluster as MKClusterAnnotation:
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: Self.clusterReuseID) as? MKMarkerAnnotationView
                    ?? MKMarkerAnnotationView(annotation: cluster, reuseIdentifier: Self.clusterReuseID)
                view.annotation = cluster
                let members = cluster.memberAnnotations.compactMap { $0 as? MemoryAnnotation }
                view.glyphText = "\(cluster.memberAnnotations.count)"
                // 送信待ちだけのまとまりは灰色にする
                view.markerTintColor = !members.isEmpty && members.allSatisfy(\.memory.isPending) ? .systemGray : nil
                view.titleVisibility = .hidden
                view.subtitleVisibility = .hidden
                view.displayPriority = .defaultHigh
                view.canShowCallout = false
                view.detailCalloutAccessoryView = nil
                return view

            case let memoryAnnotation as MemoryAnnotation:
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: Self.memoryReuseID) as? MKMarkerAnnotationView
                    ?? MKMarkerAnnotationView(annotation: memoryAnnotation, reuseIdentifier: Self.memoryReuseID)
                view.annotation = memoryAnnotation
                view.clusteringIdentifier = Self.clusteringID
                // .required にすると重なっても隠れず、まとまらないことがあるので一段下げる
                view.displayPriority = .defaultHigh
                view.canShowCallout = false
                if memoryAnnotation.memory.isPending {
                    // オフラインで投稿して送信待ちの思い出は、灰色のピンにする
                    view.markerTintColor = .systemGray
                    view.glyphImage = UIImage(systemName: "icloud.and.arrow.up")
                } else {
                    view.markerTintColor = nil
                    view.glyphImage = nil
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
            // まとまりから外れたピンが出てきたときに、選んでいる思い出なら選び直す
            syncSelection(in: mapView)
        }

        // MARK: - ピンを押したとき

        func mapView(_ mapView: MKMapView, didSelect annotation: any MKAnnotation) {
            switch annotation {
            case let memoryAnnotation as MemoryAnnotation:
                // ピンを押したら、一覧から選んだときと同じようにその思い出へフォーカスして詳細シートを出す
                guard memoryAnnotation.memory.id != parent.selectedID else { return }
                parent.onSelect(memoryAnnotation.memory)

            case let cluster as MKClusterAnnotation:
                // 一覧の吹き出しを出しているところなら、そのままにする
                if let view = mapView.view(for: cluster), view.canShowCallout { return }
                let coordinates = cluster.memberAnnotations.map(\.coordinate)
                if parent.onSelectCluster(coordinates) {
                    // ズームしたので、まとまりの選択は外す
                    mapView.deselectAnnotation(cluster, animated: false)
                } else {
                    showList(of: cluster, in: mapView)
                }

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
                    mapView.selectAnnotation(memoryAnnotation, animated: false)
                }

            case let cluster as MKClusterAnnotation:
                // 吹き出しを閉じたら、次に押したときはまたズームを試す
                guard !isReselectingCluster, let view = mapView.view(for: cluster) else { return }
                view.canShowCallout = false
                view.detailCalloutAccessoryView = nil

            default:
                break
            }
        }

        /** ズームしても分かれないまとまりの、思い出の一覧を吹き出しに出す。
            吹き出しは選ばれたときにしか出ないので、吹き出しを出せるようにしてから選び直す */
        private func showList(of cluster: MKClusterAnnotation, in mapView: MKMapView) {
            guard let view = mapView.view(for: cluster) else { return }
            let members = cluster.memberAnnotations.compactMap { $0 as? MemoryAnnotation }

            let stack = UIStackView()
            stack.axis = .vertical
            stack.alignment = .leading
            stack.spacing = 2
            for member in members {
                var configuration = UIButton.Configuration.plain()
                configuration.title = member.memory.name
                configuration.image = member.memory.isPending ? UIImage(systemName: "icloud.and.arrow.up") : nil
                configuration.imagePadding = 6
                configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)
                let memory = member.memory
                let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
                    self?.parent.onSelect(memory)
                })
                stack.addArrangedSubview(button)
            }

            cluster.title = "\(members.count)件の思い出"
            view.detailCalloutAccessoryView = stack
            view.canShowCallout = true

            isReselectingCluster = true
            mapView.deselectAnnotation(cluster, animated: false)
            DispatchQueue.main.async { [weak self, weak mapView] in
                mapView?.selectAnnotation(cluster, animated: true)
                self?.isReselectingCluster = false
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

    init(_ memory: Memory) {
        self.memory = memory
        self.coordinate = memory.coordinate
        self.title = memory.name
    }

    /// ピンを付け直すかの判定に使う、思い出の中身
    var key: String { Self.key(memory) }

    static func key(_ memory: Memory) -> String {
        "\(memory.id)|\(memory.name)|\(memory.latitude)|\(memory.longitude)"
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

    /** region がセーフエリアの内側にちょうど収まるよう、北を上・真上から見るカメラにする。
        positionedByUser に true を渡すと、ユーザーの操作で動かしたものとして扱う（まとまったピンを押してズームしたときなど） */
    func setRegion(_ region: MKCoordinateRegion, animated: Bool, positionedByUser: Bool = false) {
        isPositionedByUser = positionedByUser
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

    /// region（セーフエリアの内側に収める範囲）にすると、今より寄ることになるか
    func zoomsIn(to region: MKCoordinateRegion) -> Bool {
        let mapView = mapView
        let safeHeight = safeBounds.height
        guard safeHeight > 0 else { return true }
        // 画面の端まで含めた縦の緯度幅に直して、今と比べる
        let targetSpan = region.span.latitudeDelta * mapView.bounds.height / safeHeight
        return targetSpan < mapView.region.span.latitudeDelta * 0.8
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
