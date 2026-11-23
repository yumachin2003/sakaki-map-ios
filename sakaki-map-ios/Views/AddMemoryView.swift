//
//  AddMemoryView.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/23.
//

import SwiftUI
import MapKit

/// === 思い出を追加するガラスのカード ===
/// 追加ボタンから広がるカード（アカウントのカードと同じ GlassCardModal）。
/// 名前と説明を入れ、地図を動かして中央のピンで場所を決めてサーバーへ送る
struct AddMemoryView: View {
    /// 追加するアカウント（思い出の account_id と ID の先頭に使う）
    let account: Account
    /// 変形の起点になる追加ボタンの位置（画面座標）
    var sourceFrame: CGRect = .zero
    /// 追加できたときの処理（親で一覧を取り直す）
    var onAdded: () -> Void = {}
    /// 閉じる動きの終わり際に呼ばれる（親はボタンのアイコンを表示に戻す）
    var onCollapse: () -> Void = {}
    /// 閉じる動きが始まるときに呼ばれる（親はボタンを GlassCard.collapsedScale にしておく）
    var onCloseStart: () -> Void = {}

    @State private var detent: GlassCard.Detent = .medium
    @State private var name = ""
    @State private var detail = ""
    /// 入力欄のどちらにフォーカスがあるか
    @FocusState private var focusedField: Field?
    /// 地図の中央（＝ピンの位置）。地図を動かすたびに更新する
    @State private var coordinate: CLLocationCoordinate2D?
    /// 最初は現在地を表示し、取れなければ長野大学を表示する
    @State private var cameraPosition: MapCameraPosition = .userLocation(
        fallback: .camera(MapCamera(centerCoordinate: .nagano_univ, distance: 3000))
    )
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private enum Field { case name, detail }

    /// 入力欄の背景色（アカウントのカードの設定の行と同じ）
    private static let rowBackground = Color(.secondarySystemBackground)
    /// 入力欄・地図の角丸（アカウントのカードの設定の行と同じ）
    private static let rowCornerRadius: CGFloat = 28
    /// 名前の最大文字数（サーバーの name 列の長さ）
    private static let maxNameLength = 100
    /// 説明の最大文字数（サーバーの detail 列の長さ）
    private static let maxDetailLength = 500

    /// 前後の空白を除いた名前
    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSubmit: Bool {
        !trimmedName.isEmpty && coordinate != nil && !isSubmitting
    }

    var body: some View {
        GlassCardModal(
            sourceFrame: sourceFrame,
            title: "思い出を追加",
            detent: $detent,
            // 地図をドラッグで動かせるよう、中の高さでも中身のドラッグはカードの高さに使わない
            dragsContentInMedium: false,
            isDismissDisabled: isSubmitting,
            onCollapse: onCollapse,
            onCloseStart: onCloseStart
        ) { close in
            submitButton(close: close)
        } content: { _ in
            VStack(spacing: 28) {
                section("名前") {
                    TextField("例: 坂城駅", text: $name)
                        .focused($focusedField, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .detail }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                }

                section("説明") {
                    TextField("どんな思い出？", text: $detail, axis: .vertical)
                        .focused($focusedField, equals: .detail)
                        .lineLimit(3...8)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                }

                section("場所", footer: "地図を動かして、ピンを思い出の場所に合わせてください") {
                    locationPicker
                }

                // 追加に失敗したときのメッセージ
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                }
            }
            .padding(.top, 8)
            .disabled(isSubmitting)
            .animation(.default, value: errorMessage)
        }
        // キーボードで入力欄が隠れないよう、入力中はカードを大きくする
        .onChange(of: focusedField) { _, field in
            if field != nil {
                withAnimation(.smooth(duration: 0.35)) { detent = .large }
            }
        }
    }

    /// ヘッダー右の追加ボタン
    private func submitButton(close: GlassCardCloser) -> some View {
        Button {
            submit(close: close)
        } label: {
            Group {
                if isSubmitting {
                    ProgressView()
                } else {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                }
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(canSubmit ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
        .glassEffect(
            canSubmit ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
            in: Circle()
        )
        .disabled(!canSubmit)
        .accessibilityLabel("追加")
    }

    /// 地図の中央にピンを重ねた場所選び
    private var locationPicker: some View {
        Map(position: $cameraPosition) {
            UserAnnotation()
        }
        // 地図の中央にピンを重ねる（ピンの先端が中央に来るよう、高さの半分だけ上げる）
        .overlay {
            Image(systemName: "mappin")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.red)
                .shadow(radius: 2)
                .offset(y: -17)
                .allowsHitTesting(false)
        }
        .onMapCameraChange(frequency: .continuous) { context in
            coordinate = context.region.center
        }
        .frame(height: 280)
    }

    /// 見出し付きのまとまり（アカウントのカードの設定のまとまりと同じ見た目）
    private func section<Content: View>(
        _ title: String,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 20)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Self.rowBackground)
                .clipShape(RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous))
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
            }
        }
    }

    /// 思い出をサーバーへ送り、できたらカードを閉じる
    private func submit(close: GlassCardCloser) {
        guard let coordinate, canSubmit else { return }
        let name = trimmedName
        let detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count <= Self.maxNameLength else {
            errorMessage = "名前は\(Self.maxNameLength)文字以内にしてください"
            return
        }
        guard detail.count <= Self.maxDetailLength else {
            errorMessage = "説明は\(Self.maxDetailLength)文字以内にしてください"
            return
        }

        focusedField = nil
        errorMessage = nil
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                // 既存の ID と重なると上書きされてしまうので、送る直前に最新の一覧から ID を決める
                let memories = try await MemoryService.fetchMemories()
                let id = MemoryService.nextMemoryID(accountID: account.id, existing: memories)
                try await MemoryService.addMemory(
                    id: id,
                    name: name,
                    coordinate: coordinate,
                    detail: detail.isEmpty ? nil : detail,
                    accountID: account.id
                )
                onAdded()
                close()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview {
    ZStack {
        // ガラスの見え方を確認するため、後ろに色を敷く
        LinearGradient(colors: [.teal, .green], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        AddMemoryView(
            account: Account(
                id: 2, dispName: "テスト", username: "test", email: nil, iconUrl: nil,
                pinColor: "red", textSize: 15, fontFamily: "sans-serif"
            ),
            sourceFrame: CGRect(x: 280, y: 760, width: 50, height: 50)
        )
    }
}
