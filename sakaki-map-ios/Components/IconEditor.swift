//
//  IconEditor.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/22.
//

import PhotosUI
import SwiftUI

// MARK: - 状態

/// === アイコンを決める画面の状態 ===
/// 新規登録のアイコンのステップ（RegisterView）と、アカウント画面のアイコン変更のパネル（IconEditorPanel）で共通に使う。
/// 写真の読み込み・切り抜き位置・丸の外でのピンチをまとめて持つ
@MainActor
@Observable
final class IconEditorModel {
    /// 写真のシートで選んでいる写真
    var selectedPhoto: PhotosPickerItem?
    /// アイコンにする写真（扱いやすい大きさに縮めたもの）。未選択のときは nil
    private(set) var image: UIImage?
    /// 写真のどこを丸く切り抜くか
    var crop = IconCrop()
    /// 選んだ写真を読み込んでいる途中か
    private(set) var isLoading = false
    /// 写真を読み込めなかったときのメッセージ
    private(set) var loadErrorMessage: String?
    /// 丸の外でピンチし始めた時点の切り抜き（ピンチしていないときは nil）
    fileprivate(set) var outsidePinchStart: IconCrop?
    /// 今のアイコンの元の写真と切り抜き位置（loadCurrentIcon で読み込んだもの）。写真の選択を外したときはこれに戻す。
    /// 端末に元の写真が残っていればそれを、なければ切り抜き後のアイコンそのものを使う
    private var currentIcon: IconOriginalStore.Entry?
    /// image が今のアイコンのままか（写真のシートで新しい写真を選んでいない）
    private(set) var isShowingCurrentIcon = false

    /// 切り抜きに使う写真の長い辺の上限（ポイント）。大きな写真のままだと動かすのが重い
    private static let sourceMaxSide: CGFloat = 1024

    /// 保存する意味のある変更があるか。
    /// 新しい写真を選んだとき、または今のアイコンを拡大・移動したとき
    var hasChanges: Bool {
        guard image != nil else { return false }
        return !isShowingCurrentIcon || crop != currentIcon?.crop
    }

    /// 切り抜く前の写真と切り抜き位置を端末に残す（次に編集するとき、写真全体から調整し直せるように）。
    /// サーバーへアイコンを保存できたあとに呼ぶ
    /// - Parameter iconUrl: サーバーへ保存したアイコン（makeIconURL() で作ったもの）
    func saveOriginal(iconUrl: String, accountID: Int) {
        guard let image else { return }
        IconOriginalStore.save(original: image, crop: crop, iconUrl: iconUrl, accountID: accountID)
    }

    /// 丸の中に見えている範囲を切り抜いて、保存する大きさのアイコン（data: URL）にする。写真を選んでいないときは nil
    func makeIconURL() -> String? {
        image.flatMap {
            $0.iconDataURL(side: AccountAvatar.uploadSide, crop: crop.rect(in: $0.size))
        }
    }

    /// 今のアイコンを読み込み、写真を選ぶ前から丸の中で拡大・移動できるようにする。
    /// 端末に元の写真（IconOriginalStore）が残っていれば、写真全体と前回の切り抜き位置から始める。
    /// 残っていなければ、切り抜き後のアイコン（data: URL・http(s) の URL）を読み込む。アイコンがないときは何もしない
    func loadCurrentIcon(of account: Account) async {
        let loaded: IconOriginalStore.Entry?
        if let original = IconOriginalStore.load(iconUrl: account.iconUrl, accountID: account.id) {
            loaded = original
        } else if let decoded = AccountAvatar.decodeDataURL(account.iconUrl) {
            loaded = IconOriginalStore.Entry(image: decoded, crop: IconCrop())
        } else if let url = account.iconUrl.flatMap(URL.init(string:)),
                  url.scheme == "http" || url.scheme == "https",
                  let response = try? await URLSession.shared.data(from: url),
                  let downloaded = UIImage(data: response.0) {
            loaded = IconOriginalStore.Entry(image: downloaded, crop: IconCrop())
        } else {
            loaded = nil
        }
        guard let loaded else { return }
        currentIcon = loaded
        // 読み込んでいる間に写真を選んでいたら、そちらを優先する
        guard image == nil, selectedPhoto == nil else { return }
        image = loaded.image
        crop = loaded.crop
        isShowingCurrentIcon = true
    }

    /// 写真のシートで選んだ写真が変わったときに呼ぶ
    fileprivate func photoChanged(to item: PhotosPickerItem?) {
        guard let item else {
            // 選んだ写真をもう一度タップして選択を外したときは、今のアイコン（なければ未選択）に戻す
            withAnimation(.smooth(duration: 0.3)) {
                image = currentIcon?.image
                crop = currentIcon?.crop ?? IconCrop()
                isShowingCurrentIcon = currentIcon != nil
            }
            return
        }

        loadErrorMessage = nil
        isLoading = true
        Task {
            // 選択はそのまま残し、写真のシートでどれを選んだか分かるようにする
            defer { isLoading = false }
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let loaded = UIImage(data: data)
                else {
                    loadErrorMessage = "写真を読み込めませんでした"
                    return
                }
                let resized = loaded.downscaled(maxSide: Self.sourceMaxSide)
                // 読み込み中に別の写真を選び直していたら、古い方は使わない
                guard selectedPhoto == item else { return }
                withAnimation(.smooth(duration: 0.3)) {
                    image = resized
                    // 新しい写真は、真ん中を切り抜いた状態から始める
                    crop = IconCrop()
                    isShowingCurrentIcon = false
                }
            } catch {
                loadErrorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - 見出し（アイコンの切り抜き）

/// === アイコンを決める画面の上側 ===
/// 大きな丸いアイコンと、タイトル・説明・エラーを縦に並べる。
/// 写真を選ぶ前は今のアイコン、選んだら丸のまま位置と大きさを調整できる切り抜きを出す
struct IconEditorHeader: View {
    @Bindable var model: IconEditorModel
    /// 写真を選ぶ前に出すアカウント（今のアイコン、未設定ならグレーの人のマーク）
    let account: Account
    var title: String
    /// 写真を選ぶ前の説明
    var message: String
    /// 保存に失敗したときなど、外から出したいメッセージ（写真を読み込めなかったときのメッセージより優先する）
    var errorMessage: String? = nil

    /// アイコンの直径
    static let iconSize: CGFloat = 160

    private var shownError: String? {
        errorMessage ?? model.loadErrorMessage
    }

    var body: some View {
        VStack(spacing: 16) {
            preview

            VStack(spacing: 8) {
                Text(title)
                    .font(.title.bold())
                // 写真を選んだら、丸の中で切り抜きを調整できることを伝える
                Text(model.image == nil ? message : "ドラッグで位置、ピンチで大きさを\n調整できます。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            // 失敗したときのメッセージ
            if let shownError {
                Text(shownError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 20)
        .animation(.default, value: shownError)
    }

    /// アイコンの見た目（写真を選んだら切り抜き）
    private var preview: some View {
        Group {
            if let image = model.image {
                IconCropper(
                    image: image,
                    size: Self.iconSize,
                    crop: $model.crop,
                    isAdjustingOutside: model.outsidePinchStart != nil
                )
            } else {
                AccountAvatar(account: account, size: Self.iconSize)
            }
        }
        .overlay {
            if model.isLoading {
                ZStack {
                    Circle().fill(.black.opacity(0.35))
                    ProgressView().tint(.white)
                }
            }
        }
        .glassEffect(.clear, in: Circle())
        .animation(.smooth(duration: 0.3), value: model.image)
    }
}

extension View {
    /// このビューの範囲（丸の外）をつまんでも、丸の中心を基準にアイコンを拡大・縮小できるようにする。
    /// 丸の中でのピンチは丸の方の操作が優先されるので、二重には効かない
    func iconEditorOutsidePinch(_ model: IconEditorModel, isEnabled: Bool = true) -> some View {
        self
            .contentShape(Rectangle())
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        guard let image = model.image else { return }
                        let start = model.outsidePinchStart ?? model.crop
                        if model.outsidePinchStart == nil { model.outsidePinchStart = model.crop }
                        model.crop = start.zoomed(by: value.magnification).clamped(to: image.size)
                    }
                    .onEnded { _ in
                        model.outsidePinchStart = nil
                    },
                isEnabled: isEnabled && model.image != nil
            )
    }
}

// MARK: - 写真のシート

/// === 写真を選ぶシート ===
/// 標準の写真ピッカーを画面に埋め込み、上端をグラデーションで透明にして、上側のアイコンの領域と境目なくつなげる
struct IconPhotoSheet: View {
    @Bindable var model: IconEditorModel

    /// 上端をフェードさせる高さ（上側のアイコンの領域となじませる）
    static let fadeHeight: CGFloat = 72

    var body: some View {
        PhotosPicker(selection: $model.selectedPhoto, matching: .images) {
            Text("写真を選ぶ")
        }
        .photosPickerStyle(.inline)
        // キャンセル・追加などのボタンと、上下のバーを消して写真の一覧だけにする
        // （上のバーは背景が白く、フェードでなじまなくなるため）
        .photosPickerDisabledCapabilities(.selectionActions)
        .photosPickerAccessoryVisibility(.hidden, edges: .all)
        // 写真の一覧の上側にフェードの高さぶんの余白（セーフエリア）を足す。
        // 止まっているときは、一番上の日付（2026年…）や写真がフェードの下から始まって隠れず、
        // スクロールすると写真がフェードの中へ流れて薄く消えていく
        .safeAreaPadding(.top, Self.fadeHeight)
        // 上端だけ透明 → 不透明へのグラデーションで切り抜き、後ろの背景へ溶け込ませる
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.fadeHeight)
                Color.black
            }
        }
        // ホームバーの下まで写真を広げる
        .ignoresSafeArea(edges: .bottom)
        .onChange(of: model.selectedPhoto) { _, item in
            model.photoChanged(to: item)
        }
    }
}

// MARK: - アカウント画面から開くパネル

/// === アイコン変更のパネル ===
/// ログイン中のアカウント画面で、アイコンの編集ボタンから開く。
/// 中身は新規登録のアイコンのステップと同じ（上に大きな丸いアイコン、下に写真のシート）。
///
/// iOS のシート（.sheet）では出さない。シートの中に写真ピッカー（PhotosPicker の .inline）を埋め込むと、
/// ピッカーが外側のシートの高さを勝手に .large に書き換え、アカウント画面（透明な fullScreenCover）の上では
/// 画面いっぱいまで伸びてしまうため。代わりに、同じ見た目のパネルを3枚のレイヤーで自前で重ねる。
///   1. 背景のシート：GlassSheet.swift と同じガラスの背景（GlassSheetBackground）に、アイコンと見出しを載せる
///   2. 写真のシート：下側に写真の一覧（IconPhotoSheet）を重ねる（上端はフェードで背景になじむ）
///   3. ボタン：キャンセル・保存のガラスのボタンを写真の上に浮かべる
/// 下に引っ張って閉じる操作は付けず、キャンセル・保存のボタンで閉じる。
///
/// 親は .ignoresSafeArea() を付けて画面いっぱいに置き、表示・非表示を .transition(.move(edge: .bottom)) で切り替える
/// （中ではセーフエリアが効かないので、上下の余白は topInset・bottomInset で受け取る）
struct IconEditorPanel: View {
    let account: Account
    /// 画面の上端からパネルの上端までの高さ（ステータスバーの高さ。思い出一覧シートの最大と同じ位置になる）
    var topInset: CGFloat
    /// ホームバーの高さ（ボタンをこの上に置く）
    var bottomInset: CGFloat
    /// 保存できたときに呼ばれる（アイコンを差し替えたアカウントを渡す）
    var onSave: (Account) -> Void
    /// キャンセル・保存のあとに呼ばれる。親はこの中でパネルを外す
    var onClose: () -> Void

    @State private var model = IconEditorModel()
    @State private var isSaving = false
    @State private var errorMessage: String?

    /// 写真のシートがパネルの高さに占める割合（新規登録の画面と同じ）
    private static let photoSheetRatio: CGFloat = 0.58
    /// パネルの上の角丸（標準のシートと同じくらい）
    private static let topCornerRadius: CGFloat = 38
    /// 見出しの上の余白
    private static let headerTopPadding: CGFloat = 24

    /// パネルの形（上だけ角丸。下は画面の端に付けるので、画面の角の丸みで切れる）
    private static let shape = UnevenRoundedRectangle(
        topLeadingRadius: topCornerRadius,
        topTrailingRadius: topCornerRadius,
        style: .continuous
    )

    var body: some View {
        GeometryReader { geo in
            // 上端は思い出一覧シートの最大（.large）と同じ位置（ステータスバーの下端）にそろえ、下は画面の下端まで
            let height = max(geo.size.height - topInset, 0)

            ZStack(alignment: .bottom) {
                // ① 背景のシート（アイコン・見出し）
                VStack(spacing: 0) {
                    IconEditorHeader(
                        model: model,
                        account: account,
                        title: "アイコンを変更",
                        message: "下の写真から選んでください。",
                        errorMessage: errorMessage
                    )
                    // 上端は背景のガラスが透けていて詰まって見えるので、少し下げる
                    .padding(.top, Self.headerTopPadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .iconEditorOutsidePinch(model, isEnabled: !isSaving)

                    // 写真のシートの場所を空けておく。
                    // 写真のシートの上端はフェードで透明なので、その分は見出しの領域に含めて、
                    // 実際に写真が見え始める位置までの真ん中に見出しを置く
                    Color.clear
                        .frame(height: max(height * Self.photoSheetRatio - IconPhotoSheet.fadeHeight, 0))
                }

                // ② 写真のシート
                IconPhotoSheet(model: model)
                    .disabled(isSaving)
                    .frame(height: height * Self.photoSheetRatio)

                // ③ ボタン（写真の上に浮かべる。ホームバーの上に置く）
                buttons
                    .padding(.horizontal, 20)
                    .padding(.bottom, bottomInset + 8)
            }
            .frame(width: geo.size.width, height: height)
            // ガラスの背景。ConcentricRectangle がパネルの形に沿うよう、入れ物の形を教える
            .background { GlassSheetBackground() }
            .containerShape(Self.shape)
            .clipShape(Self.shape)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        // 今のアイコンを読み込み、写真を選ばなくても丸の中で拡大・移動できるようにする
        .task { await model.loadCurrentIcon(of: account) }
    }

    /// キャンセル・保存のボタン。写真の上に浮かぶので、どちらもガラスのボタンにして横に並べる
    private var buttons: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    onClose()
                } label: {
                    Text("キャンセル")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(isSaving)

                Button {
                    save()
                } label: {
                    ZStack {
                        Text("保存")
                            .fontWeight(.semibold)
                            .opacity(isSaving ? 0 : 1)
                        if isSaving {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                // 新しい写真を選ぶか、今のアイコンを拡大・移動するまでは押せない
                .disabled(isSaving || model.isLoading || !model.hasChanges)
            }
        }
    }

    /// 切り抜いたアイコンをサーバーへ保存し、保存できたら親へ渡してパネルを閉じる
    private func save() {
        guard !isSaving, !model.isLoading, model.hasChanges, let iconUrl = model.makeIconURL() else { return }
        errorMessage = nil
        isSaving = true

        Task {
            defer { isSaving = false }
            do {
                try await AuthService.updateProfile(accountID: account.id, iconUrl: iconUrl)
                // 次に編集するとき写真全体から調整し直せるよう、切り抜く前の写真を端末に残す
                model.saveOriginal(iconUrl: iconUrl, accountID: account.id)
                var updated = account
                updated.iconUrl = iconUrl
                onSave(updated)
                onClose()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
