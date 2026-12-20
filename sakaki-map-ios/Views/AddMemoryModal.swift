//
//  AddMemoryModal.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/23.
//

import SwiftUI
import MapKit
import PhotosUI

/// === 思い出を追加するガラスのカード ===
/// 追加ボタンから広がるカード（アカウントのカードと同じ GlassCardModal）。
/// 名前と説明を入れ、写真を付け、地図を動かして中央のピンで場所を決めてサーバーへ送る。
/// オフラインのときは送信待ちとして端末に保存してピンを立て、オンラインになったら自動で送る（オフライン投稿）。
/// 入力を下書きとして端末に保存し、あとで開き直して投稿することもできる
struct AddMemoryModal: View {
    /// カードに出す画面
    enum Mode: Hashable {
        case compose  // 思い出を書く
        case drafts   // 下書きの一覧
    }

    /// 追加するアカウント（思い出の account_id と ID の先頭に使う）
    let account: Account
    /// 変形の起点になる追加ボタンの位置（画面座標）
    var sourceFrame: CGRect = .zero
    /// 最初に出す画面（追加ボタンの長押しメニューで「下書き」を選んだときは下書きの一覧）
    var initialMode: Mode = .compose
    /// 追加できたときの処理（親で一覧を取り直す）
    var onAdded: () -> Void = {}
    /// 閉じる動きの終わり際に呼ばれる（親はボタンのアイコンを表示に戻す）
    var onCollapse: () -> Void = {}
    /// 閉じる動きが始まるときに呼ばれる（親はボタンを GlassCard.collapsedScale にしておく）
    var onCloseStart: () -> Void = {}

    /// 最初に止まる高さ（一覧シートが全画面のときは大で開く）
    var initialDetent: GlassCard.Detent = .medium
    /// 開いてから選ばれた高さ（まだ動かしていないときは nil で、initialDetent のまま）
    @State private var chosenDetent: GlassCard.Detent?
    /// カードが止まる高さ
    private var detent: GlassCard.Detent {
        get { chosenDetent ?? initialDetent }
        nonmutating set { chosenDetent = newValue }
    }
    /// カードに渡す高さ
    private var detentBinding: Binding<GlassCard.Detent> {
        Binding(get: { detent }, set: { detent = $0 })
    }
    /// 今出している画面（最初の表示で initialMode に合わせる）
    @State private var mode: Mode?
    @State private var name = ""
    @State private var detail = ""
    /// 付けた画像（MemoryImageStore に保存したファイル名。並べた順に送る）
    @State private var imageFiles: [String] = []
    /// 写真ピッカーで選んだ写真（読み込んだら imageFiles に加えて空に戻す）
    @State private var pickedPhotos: [PhotosPickerItem] = []
    /// 選んだ写真を読み込んでいる途中か
    @State private var isAddingPhotos = false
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
    /// 下書きに保存したことなどのお知らせ
    @State private var infoMessage: String?

    /// 端末に保存した下書き（全アカウントぶん）
    @AppStorage(MemoryDraftStore.storageKey) private var draftsData: Data?
    /// 今開いている下書き（新しく書いているときは nil）
    @State private var editingDraftID: MemoryDraft.ID?
    /// 最後に保存した（または開いた）ときの名前と説明。これと違えば保存していない入力がある
    @State private var savedName = ""
    @State private var savedDetail = ""
    @State private var savedImageFiles: [String] = []
    /// 「オフライン投稿をしない」の設定（アカウントのカードで切り替える）
    @AppStorage(OfflinePostQueue.disabledKey) private var disablesOfflinePosting = false
    /// オフラインで投稿できなかったときのダイアログを出しているか（「オフライン投稿をしない」のときだけ）
    @State private var isOfflineAlertPresented = false
    /// 「再投稿」で送り直したあとにカードを閉じるための操作
    @State private var retryCloser: GlassCardCloser?

    private enum Field { case name, detail }

    /// 入力欄の背景色（アカウントのカードの設定の行と同じ）
    private static let rowBackground = Color(.secondarySystemBackground)
    /// 入力欄・地図の角丸（アカウントのカードの設定の行と同じ）
    private static let rowCornerRadius: CGFloat = 28
    /// 名前の最大文字数（サーバーの name 列の長さ）
    private static let maxNameLength = 100
    /// 説明の最大文字数（サーバーの detail 列の長さ）
    private static let maxDetailLength = 500

    /// 今の画面（最初の表示の前は initialMode）
    private var currentMode: Mode { mode ?? initialMode }

    /// 前後の空白を除いた名前
    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSubmit: Bool {
        !trimmedName.isEmpty && coordinate != nil && !isSubmitting
    }

    /// 名前・説明・画像に、まだ下書きに保存していない入力があるか
    private var hasUnsavedInput: Bool {
        let hasContent = !trimmedName.isEmpty
            || !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !imageFiles.isEmpty
        return hasContent && (name != savedName || detail != savedDetail || imageFiles != savedImageFiles)
    }

    /// このアカウントの下書き（新しい順）
    private var drafts: [MemoryDraft] {
        MemoryDraftStore.decode(draftsData)
            .filter { $0.accountID == account.id }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        GlassCardModal(
            sourceFrame: sourceFrame,
            detent: detentBinding,
            // 地図をドラッグで動かせるよう、中の高さでも中身のドラッグはカードの高さに使わない
            dragsContentInMedium: false,
            isDismissDisabled: isSubmitting,
            onCollapse: onCollapse,
            onCloseStart: onCloseStart,
            // 保存していない入力があるときは、×ボタンを押すと下書きに保存するかのメニューを出す
            closeConfirmation: hasUnsavedInput ? closeConfirmation : nil,
            // ヘッダーの真ん中で、書く画面と下書きの一覧を切り替える
            principal: AnyView(modePicker)
        ) { _ in
            EmptyView()
        } trailing: { close in
            if currentMode == .compose {
                submitButton(close: close)
            }
        } content: { _ in
            Group {
                switch currentMode {
                case .compose: composeForm
                case .drafts: draftList
                }
            }
            .padding(.top, 8)
            .disabled(isSubmitting)
            .animation(.default, value: errorMessage)
            .animation(.default, value: infoMessage)
        }
        // キーボードで入力欄が隠れないよう、入力中はカードを大きくする
        .onChange(of: focusedField) { _, field in
            if field != nil {
                withAnimation(.smooth(duration: 0.35)) { detent = .large }
            }
        }
        // 「オフライン投稿をしない」にしていて、オフラインで投稿できなかったときの、画面中央のダイアログ
        .alert("オフラインのため投稿できませんでした", isPresented: $isOfflineAlertPresented) {
            Button("下書きを開く") {
                withAnimation(.smooth(duration: 0.3)) { mode = .drafts }
            }
            Button("再投稿") {
                if let retryCloser { submit(close: retryCloser) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("入力した内容は下書きに保存しました。オンラインになったら再投稿するか、下書きから開いて投稿してください。")
        }
        .onAppear {
            if mode == nil { mode = initialMode }
        }
        // 写真ピッカーで写真を選んだら、送れる大きさにして保存し、付けた画像に加える
        .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            addPhotos(items)
        }
        // カードを閉じたら、下書きにも送信待ちにもしなかった画像を端末から消す
        .onDisappear {
            MemoryImageStore.removeUnreferenced()
        }
    }

    /// 閉じる前に×ボタンから出す「下書きに保存しますか？」のメニュー
    private var closeConfirmation: GlassCardCloseConfirmation {
        GlassCardCloseConfirmation(
            title: "保存していない内容があります",
            actions: [
                .init(title: "下書きに保存", systemImage: "tray.and.arrow.down") { close in
                    saveDraft()
                    close()
                },
                .init(title: "保存せずに閉じる", role: .destructive, systemImage: "trash") { close in
                    close()
                },
            ]
        )
    }

    // MARK: - 思い出を書く画面

    /// 名前・説明・場所の入力
    private var composeForm: some View {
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

            section("写真", footer: "\(MemoryImageStore.maxCount)枚まで付けられます") {
                photoRow
            }

            section("場所", footer: "地図を動かして、ピンを思い出の場所に合わせてください") {
                locationPicker
            }

            // 追加に失敗したときのメッセージ
            if let errorMessage {
                message(errorMessage, color: .red)
            }
            // 下書きに保存したときのお知らせ
            if let infoMessage {
                message(infoMessage, color: .secondary)
            }
        }
    }

    // MARK: - 写真

    /// 写真の大きさ（正方形）
    private static let photoSize: CGFloat = 84

    /// 付けた写真を横に並べ、最後に写真を足すボタンを置く
    private var photoRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(imageFiles, id: \.self) { name in
                    photoThumbnail(name)
                        .transition(.scale.combined(with: .opacity))
                }

                if isAddingPhotos {
                    // 読み込み中
                    photoTile {
                        ProgressView()
                    }
                } else if imageFiles.count < MemoryImageStore.maxCount {
                    PhotosPicker(
                        selection: $pickedPhotos,
                        maxSelectionCount: MemoryImageStore.maxCount - imageFiles.count,
                        selectionBehavior: .ordered,
                        matching: .images
                    ) {
                        photoTile {
                            VStack(spacing: 4) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.title2)
                                Text("追加")
                                    .font(.caption)
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("写真を追加")
                }
            }
            .padding(12)
            .animation(.smooth(duration: 0.3), value: imageFiles)
        }
        .scrollIndicators(.hidden)
    }

    /// 付けた写真1枚（右上のボタンで外す）
    private func photoThumbnail(_ name: String) -> some View {
        AsyncImage(url: MemoryImageStore.fileURL(for: name)) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .scaledToFill()
            } else {
                Color(.tertiarySystemFill)
            }
        }
        .frame(width: Self.photoSize, height: Self.photoSize)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 16, style: .continuous))
        // 長押しで写真を大きく見せ、メニューから外せるようにする
        .contextMenu {
            Button("選択を解除", systemImage: "xmark.circle", role: .destructive) {
                imageFiles.removeAll { $0 == name }
            }
        } preview: {
            photoPreview(name)
        }
        .overlay(alignment: .topTrailing) {
            Button {
                imageFiles.removeAll { $0 == name }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.6))
                    .padding(4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("写真を外す")
        }
    }

    /// 長押ししたときに出す、写真全体のプレビュー（元の縦横比のまま）
    @ViewBuilder
    private func photoPreview(_ name: String) -> some View {
        if let image = UIImage(contentsOfFile: MemoryImageStore.fileURL(for: name).path),
           image.size.width > 0, image.size.height > 0 {
            // 画面に収まる大きさまで縮める
            let maxSize = CGSize(width: 360, height: 480)
            let scale = min(maxSize.width / image.size.width, maxSize.height / image.size.height, 1)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: image.size.width * scale, height: image.size.height * scale)
        } else {
            Color(.tertiarySystemFill)
                .frame(width: 240, height: 240)
        }
    }

    /// 写真と同じ大きさの枠（写真を足すボタン・読み込み中）
    private func photoTile<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(.tertiarySystemFill))
            .frame(width: Self.photoSize, height: Self.photoSize)
            .overlay { content() }
    }

    /// 選んだ写真を読み込み、送れる大きさの JPEG にして保存して、付けた画像に加える
    private func addPhotos(_ items: [PhotosPickerItem]) {
        isAddingPhotos = true
        Task {
            defer {
                isAddingPhotos = false
                pickedPhotos = []
            }
            var failed = false
            for item in items {
                guard imageFiles.count < MemoryImageStore.maxCount else { break }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        failed = true
                        continue
                    }
                    // 縮めて JPEG にするのは重いので、メインスレッドの外で行う
                    guard let jpeg = await Task.detached(operation: { MemoryImageStore.preparedJPEG(from: data) }).value else {
                        failed = true
                        continue
                    }
                    imageFiles.append(try MemoryImageStore.save(jpeg))
                } catch {
                    failed = true
                }
            }
            if failed {
                errorMessage = "読み込めなかった写真がありました"
            }
        }
    }

    /// 赤字のエラーや、灰色のお知らせ
    private func message(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
    }

    // MARK: - 下書きの一覧

    /// 下書きの一覧（押すとその下書きを開く）
    private var draftList: some View {
        VStack(alignment: .leading, spacing: 10) {
            if drafts.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("下書きはありません")
                        .foregroundStyle(.secondary)
                    Text("書きかけの思い出は、紙飛行機のボタンを長押しして「下書きに保存」で残しておけます。「オフライン投稿をしない」にしているときは、オフラインで投稿できなかった思い出も自動で下書きに保存されます。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .padding(.horizontal, 20)
            } else {
                Text("押すと開いて、続きを書いたり投稿したりできます")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 20)

                VStack(spacing: 0) {
                    ForEach(drafts) { draft in
                        if draft.id != drafts.first?.id {
                            Divider().padding(.leading, 20)
                        }
                        draftRow(draft)
                    }
                }
                .background(Self.rowBackground)
                .clipShape(RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous))
            }
        }
    }

    /// 下書きの1行（名前・説明の始め・保存した日時と、消すボタン）
    private func draftRow(_ draft: MemoryDraft) -> some View {
        HStack(spacing: 12) {
            Button {
                openDraft(draft)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(draft.name.isEmpty ? "名前なし" : draft.name)
                        .foregroundStyle(draft.name.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                    if !draft.detail.isEmpty {
                        Text(draft.detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Text(draft.updatedAt, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                deleteDraft(draft)
            } label: {
                Image(systemName: "trash")
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.red)
            .accessibilityLabel("下書きを削除")
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
    }

    // MARK: - ヘッダーのボタン

    /** ヘッダーの真ん中の、書く画面と下書きの一覧を切り替える Picker（標準のセグメント。選んでいる方にガラスのつまみが付く）。
        下書きがあるときは、その数を「下書き」の横に出す */
    private var modePicker: some View {
        Picker("画面", selection: Binding(
            get: { currentMode },
            set: { newMode in
                focusedField = nil
                withAnimation(.smooth(duration: 0.3)) { mode = newMode }
            }
        )) {
            // 標準のセグメントは項目を文字列として扱い、文字に埋め込んだアイコンは出ないので、文字だけにする
            Text("投稿").tag(Mode.compose)
            Text(drafts.isEmpty ? "下書き" : "下書き \(drafts.count)").tag(Mode.drafts)
        }
        .pickerStyle(.segmented)
        .frame(width: 180)
        .disabled(isSubmitting)
    }

    /// ヘッダー右の投稿ボタン（紙飛行機）
    private func submitButton(close: GlassCardCloser) -> some View {
        Menu {
            Button("下書きに保存", systemImage: "tray.and.arrow.down") {
                focusedField = nil
                saveDraft()
                infoMessage = "下書きに保存しました"
            }
            .disabled(!hasUnsavedInput)

            Button("今すぐ投稿", systemImage: "paperplane") {
                submit(close: close)
            }
            .disabled(!canSubmit)
        } label: {
            Group {
                if isSubmitting {
                    ProgressView()
                } else {
                    Image(systemName: "paperplane.fill")
                        .font(.body.weight(.semibold))
                }
            }
            .foregroundStyle(canSubmit ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        } primaryAction: {
            // 押したときはそのまま投稿する（長押しで「下書きに保存」「今すぐ投稿」のメニュー）
            submit(close: close)
        }
        .glassEffect(
            canSubmit ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
            in: Circle()
        )
        // 投稿も下書きの保存もできないときだけ押せなくする（名前が空でも、説明があれば下書きには保存できる）
        .disabled(isSubmitting || !(canSubmit || hasUnsavedInput))
        .accessibilityLabel("投稿")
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

    // MARK: - 下書きの保存

    /// 今の入力を下書きに保存する（開いている下書きがあれば上書きする）
    private func saveDraft() {
        var all = MemoryDraftStore.decode(draftsData)
        let draft = MemoryDraft(
            id: editingDraftID ?? UUID(),
            accountID: account.id,
            name: name,
            detail: detail,
            latitude: coordinate?.latitude,
            longitude: coordinate?.longitude,
            updatedAt: .now,
            imageFiles: imageFiles
        )
        if let index = all.firstIndex(where: { $0.id == draft.id }) {
            all[index] = draft
        } else {
            all.append(draft)
        }
        draftsData = MemoryDraftStore.encode(all)
        editingDraftID = draft.id
        savedName = name
        savedDetail = detail
        savedImageFiles = imageFiles
    }

    /// 下書きを開いて、書く画面に入れる。
    /// 今の入力に保存していないものがあれば、消えないよう先に下書きに保存しておく
    private func openDraft(_ draft: MemoryDraft) {
        if hasUnsavedInput && editingDraftID != draft.id {
            saveDraft()
        }
        name = draft.name
        detail = draft.detail
        imageFiles = draft.images
        savedName = draft.name
        savedDetail = draft.detail
        savedImageFiles = draft.images
        editingDraftID = draft.id
        if let saved = draft.coordinate {
            coordinate = saved
            cameraPosition = .camera(MapCamera(centerCoordinate: saved, distance: 3000))
        }
        errorMessage = nil
        infoMessage = nil
        withAnimation(.smooth(duration: 0.3)) { mode = .compose }
    }

    /// 下書きを消す
    private func deleteDraft(_ draft: MemoryDraft) {
        draftsData = MemoryDraftStore.encode(
            MemoryDraftStore.decode(draftsData).filter { $0.id != draft.id }
        )
        // 開いている下書きを消したときは、書く画面の内容は新しい入力として残す
        if editingDraftID == draft.id {
            editingDraftID = nil
            savedName = ""
            savedDetail = ""
            savedImageFiles = []
        }
    }

    // MARK: - 投稿

    /** 思い出をサーバーへ送り、できたらカードを閉じる。
        通信できないときは、送信待ちにしてピンを立て、オンラインのときと同じようにカードを閉じる（オフライン投稿）。
        「オフライン投稿をしない」にしているときは、下書きに保存してダイアログを出す */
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
        infoMessage = nil

        // オフラインと分かっているときは、通信の失敗を待たずにすぐ送信待ちにする
        if !disablesOfflinePosting && !NetworkMonitor.shared.isOnline {
            postOffline(name: name, detail: detail, coordinate: coordinate, close: close)
            return
        }

        let imageFiles = imageFiles
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                // 画像を先にアップロードして、サーバーでのパスをもらう
                let imageUrls = try await MemoryService.uploadImages(named: imageFiles)
                // 既存の ID と重なると上書きされてしまうので、送る直前に最新の一覧から ID を決める
                let memories = try await MemoryService.fetchMemories()
                let id = MemoryService.nextMemoryID(accountID: account.id, existing: memories)
                try await MemoryService.addMemory(
                    id: id,
                    name: name,
                    coordinate: coordinate,
                    detail: detail.isEmpty ? nil : detail,
                    accountID: account.id,
                    imageUrls: imageUrls
                )
                deleteEditingDraft()
                onAdded()
                close()
            } catch let error where error.isOffline {
                if disablesOfflinePosting {
                    // オフライン投稿をしないときは、投稿を保留して下書きに保存する
                    saveDraft()
                    retryCloser = close
                    isOfflineAlertPresented = true
                } else {
                    // 通信できなかったときは、送信待ちにする
                    postOffline(name: name, detail: detail, coordinate: coordinate, close: close)
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// 送信待ちに加えてピンを立て、投稿できたときと同じようにカードを閉じる（オンラインになったら自動で送る）
    private func postOffline(name: String, detail: String, coordinate: CLLocationCoordinate2D, close: GlassCardCloser) {
        OfflinePostQueue.shared.enqueue(
            accountID: account.id,
            name: name,
            detail: detail.isEmpty ? nil : detail,
            coordinate: coordinate,
            // 画像は端末に保存したまま送信待ちに引き継ぎ、送るときにアップロードする
            imageFiles: imageFiles
        )
        deleteEditingDraft()
        onAdded()
        close()
    }

    /// 下書きから投稿したときは、その下書きを消す
    private func deleteEditingDraft() {
        if let editingDraftID,
           let draft = drafts.first(where: { $0.id == editingDraftID }) {
            deleteDraft(draft)
        }
    }
}

#Preview {
    ZStack {
        // ガラスの見え方を確認するため、後ろに色を敷く
        LinearGradient(colors: [.teal, .green], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        AddMemoryModal(
            account: Account(
                id: 2, dispName: "テスト", username: "test", email: nil, iconUrl: nil,
                pinColor: "red", textSize: 15, fontFamily: "sans-serif"
            ),
            sourceFrame: CGRect(x: 280, y: 760, width: 50, height: 50)
        )
    }
}
