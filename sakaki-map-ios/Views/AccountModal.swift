//
//  AccountModal.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/09.
//

import SwiftUI

/// === アカウントボタンから出てくるガラスのカード ===
/// ログイン中はアカウントの情報とログアウトボタン、未ログインのときは
/// パスキー（と今後追加する Apple アカウント）でログインする画面を出す。
/// クロスチェック版（ServerConfig.usesPasswordLogin）では、ユーザー名とパスワードでログインする。
/// カードの見た目・動き（ボタンから広がる・中/大の高さ・ドラッグ）は GlassCardModal で共通にしている
struct AccountModal: View {
    /// 変形の起点になるアカウントボタンの位置（画面座標）
    var sourceFrame: CGRect = .zero
    /// ログインに成功したときに呼ばれる（受け取ったアカウントを親へ渡す）
    var onLogin: ((Account) -> Void)? = nil
    /// 閉じる動きの終わり際（ガラスのフェードアウトと同じタイミング）に呼ばれる。
    /// 親はこの中でボタンのアイコンを表示に戻すと、ガラスと同時にアイコンがフェードインする
    var onCollapse: () -> Void = {}
    /// 閉じる動きが始まるときに呼ばれる（アニメーションなし）。
    /// 親はこの中でボタンを collapsedScale の大きさにしておくと、縮んだガラスとぴったり重なる
    var onCloseStart: () -> Void = {}
    /// 地図と一覧に出している思い出（このうち自分が投稿したものを「自分の投稿」に並べる）
    var memories: [Memory] = []
    /// 「自分の投稿」で思い出が選ばれたときに呼ばれる（カードを閉じてから、地図でその思い出を開く）
    var onSelectMemory: (Memory) -> Void = { _ in }
    /// アカウントを削除できたときに呼ばれる（消えた思い出を地図と一覧から外すため、親が取り直す）
    var onAccountDeleted: () -> Void = {}

    /// ログイン中のアカウント（JSON）。ContentView と同じ保存先を見る。未ログインのときは nil
    @AppStorage(Account.storageKey) private var accountData: Data?

    /// 保存されているアカウントを読み出す（読めないときは未ログイン扱い）
    private var account: Account? {
        accountData.flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
    }

    @State private var isLoggingIn = false
    /// アカウントを削除している途中か
    @State private var isDeletingAccount = false
    /// アカウント削除の確認で入力するパスワード（クロスチェック版のみ）を聞いているか
    @State private var isDeletePasswordPromptPresented = false
    /// アカウント削除の確認で入力したパスワード（クロスチェック版のみ）
    @State private var deletePasswordDraft = ""
    /// アカウント削除の画面に出すエラー
    @State private var deleteErrorMessage: String?
    /// 思い出の下書き（アカウント削除の画面で、この端末から消える数を出す・削除したら消す）
    @AppStorage(MemoryDraftStore.storageKey) private var draftsData: Data?
    @State private var errorMessage: String?
    /// 入力中のユーザー名・パスワード（クロスチェック版のみ）
    @State private var usernameDraft = ""
    @State private var passwordDraft = ""
    /// 「オフライン投稿をしない」の設定（オンのときは、オフラインで投稿できなかった思い出を下書きに保存する）
    @AppStorage(OfflinePostQueue.disabledKey) private var disablesOfflinePosting = false
    /// ログイン中のカードで、最初の画面から進んでいる画面（空なら最初の画面）
    @State private var path: [Page] = []

    /// 送信待ちの一覧の検索欄に入力した文字
    @State private var pendingSearchText = ""
    /// 送信待ちの一覧の検索欄にフォーカスがあるか
    @FocusState private var isPendingSearchFocused: Bool
    /// 送信待ちの一覧を編集している（取り消しのボタンを出している）か
    @State private var isEditingPending = false
    /// 自分の投稿の一覧の検索欄に入力した文字
    @State private var myPostsSearchText = ""
    /// 自分の投稿の一覧の検索欄にフォーカスがあるか
    @FocusState private var isMyPostsSearchFocused: Bool

    /// ログイン中のカードの、最初の画面から進む画面
    private enum Page: Hashable {
        case myPosts       // 思い出 › 自分の投稿（自分が投稿した思い出の一覧。押すと地図で開く）
        case pendingPosts  // 設定 › 送信待ちの思い出（オフラインで投稿して、まだ送れていない思い出の一覧）
        case debug         // デバッグ（Debug ビルドだけ。オフライン状態の切り替え）
        case deleteAccount // アカウントを削除（消えるものを並べて確かめてから削除する）
    }

    /// 入力中の表示名
    @State private var nameDraft = ""
    /// 表示名の入力欄にフォーカスがあるか
    @FocusState private var isNameFocused: Bool
    /// 表示名を保存している途中か
    @State private var isSavingName = false
    /// アイコン変更のパネル（新規登録のアイコンの画面と同じ中身）を出しているか
    @State private var isIconEditorPresented = false
    /// アイコン変更のパネルを画面の位置まで上げているか（false のときは画面のすぐ下にいる）
    @State private var isIconEditorRaised = false

    /// アイコン変更のパネルを出す・閉じる動き（標準のシートに近い、行き過ぎないばね）
    private static let iconEditorAnimation: Animation = .spring(duration: 0.4, bounce: 0)

    /// 表示名の最大文字数（サーバーの disp_name 列の長さ）
    private static let maxNameLength = 30
    /// 設定の行の背景色
    private static let rowBackground = Color(.secondarySystemBackground)
    /// 設定の行の角丸
    private static let rowCornerRadius: CGFloat = 28

    /// 最初に止まる高さ（一覧シートが全画面のときは大で開く）
    var initialDetent: GlassCard.Detent = .medium
    /// 開いてから選ばれた高さ（まだ動かしていないときは nil で、initialDetent のまま）
    @State private var chosenDetent: GlassCard.Detent?
    /// カードが止まる高さ（表示名の入力中は大にする）
    private var detent: GlassCard.Detent {
        get { chosenDetent ?? initialDetent }
        nonmutating set { chosenDetent = newValue }
    }
    /// カードに渡す高さ
    private var detentBinding: Binding<GlassCard.Detent> {
        Binding(get: { detent }, set: { detent = $0 })
    }

    /// 閉じるときに縮む先の大きさ（ボタンに対する比率）。親のボタンもこの大きさから 100% へ戻す
    static let collapsedScale = GlassCard.collapsedScale

    var body: some View {
        // 中身は NavigationStack にして、画面の移り変わり・戻るスワイプ・ツールバーのボタンの入れ替わりを標準の動きにする
        GlassCardModal(
            sourceFrame: sourceFrame,
            detent: detentBinding,
            onCollapse: onCollapse,
            onCloseStart: onCloseStart,
            hostsNavigation: true
        ) { close in
            NavigationStack(path: $path) {
                rootPage(close: close)
                    .navigationDestination(for: Page.self) { target in
                        if let account {
                            subPage(target, account: account, close: close)
                        }
                    }
            }
        }
        .onChange(of: path) { _, newPath in
            isNameFocused = false
            // 最初の画面へ戻ったら、送信待ちの画面の編集・検索をやめる（次に開いたときは最初の状態にする）
            guard newPath.isEmpty else { return }
            isPendingSearchFocused = false
            isEditingPending = false
            pendingSearchText = ""
            isMyPostsSearchFocused = false
            myPostsSearchText = ""
        }
        // 検索欄に入力するときは、キーボードで一覧が隠れないようカードを大きくする
        .onChange(of: isPendingSearchFocused || isMyPostsSearchFocused) { _, focused in
            if focused {
                withAnimation(.smooth(duration: 0.35)) { detent = .large }
            }
        }
        // アイコン変更のパネル（カードの上に、下からせり上がって重なる）
        .overlay { iconEditorLayer }
    }

    /// 最初の画面（ログイン中はアカウントの情報と設定、未ログインのときはログイン方法）。左上に×ボタンを置く
    private func rootPage(close: GlassCardCloser) -> some View {
        pageScroll {
            if let account {
                accountContent(account, close: close)
            } else {
                form(close: close)
            }
        }
        // ログイン中の最初の画面は、アイコンと名前が見出しになるのでタイトルを出さない
        .navigationTitle(account == nil ? "ログイン" : "")
        // 最初の画面には戻る先がないので、戻るボタンは出さない（左上は×ボタンだけにする）
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("閉じる", systemImage: "xmark") { close() }
            }
        }
    }

    /// 1つ下の画面
    @ViewBuilder
    private func subPage(_ target: Page, account: Account, close: GlassCardCloser) -> some View {
        switch target {
        case .myPosts: myPostsPage(account, close: close)
        case .pendingPosts: pendingPostsPage(account)
        case .debug: debugPage
        case .deleteAccount: deleteAccountPage(account, close: close)
        }
    }

    /// カードの中の1つの画面（スクロールする中身・タイトルの出し方・背景を揃える）
    private func pageScroll<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            content()
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 24)
        }
        .navigationBarTitleDisplayMode(.inline)
        // 戻るボタンは、前の画面のタイトルを出さず矢印だけにする
        .toolbarRole(.editor)
        .glassCardPageBackground()
    }

    /// 送信待ちの画面の右上の編集ボタン（押すと各行に取り消しのボタンを出し、「完了」に変わる）
    @ViewBuilder
    private func editButton(_ account: Account) -> some View {
        let isEmpty = OfflinePostQueue.shared.pending(for: account.id).isEmpty
        if isEditingPending {
            // 編集中に送信待ちが無くなっても「完了」で抜けられる
            Button("完了", role: .confirm) {
                withAnimation(.smooth(duration: 0.3)) { isEditingPending = false }
            }
        } else {
            Button("編集") {
                isPendingSearchFocused = false
                withAnimation(.smooth(duration: 0.3)) { isEditingPending = true }
            }
            // 送信待ちが無いときは編集できない
            .disabled(isEmpty)
        }
    }

    /// ログイン方法のボタン（パスキー・Apple でサインイン。クロスチェック版はユーザー名とパスワード）
    private func form(close: GlassCardCloser) -> some View {
        VStack(spacing: 12) {
            if ServerConfig.usesPasswordLogin {
                passwordForm(close: close)
            } else {
                // パスキーで続行するボタン
                Button {
                    continueWithPasskey(close: close)
                } label: {
                    loginButtonLabel("パスキーで続行", systemImage: "person.badge.key.fill")
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(isLoggingIn)

                // Apple でサインインするボタン。
                // 標準の SignInWithAppleButton は見た目を変えられないため、パスキーのボタンと同じガラスのボタンを自前で作る
                Button {
                    continueWithApple()
                } label: {
                    Label("Appleでサインイン", systemImage: "apple.logo")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                // Apple のガイドラインに合わせて黒いガラスにする
                .buttonStyle(.glassProminent)
                .tint(.black)
                .controlSize(.large)
                .disabled(isLoggingIn)
            }

            // ログインに失敗したときのメッセージ
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }
        }
        .padding(.top, 8)
        .animation(.default, value: errorMessage)
    }

    /// ユーザー名とパスワードの入力欄と、ログインのボタン（クロスチェック版）
    @ViewBuilder
    private func passwordForm(close: GlassCardCloser) -> some View {
        PasswordFields(
            username: $usernameDraft,
            password: $passwordDraft,
            onReturn: { continueWithPassword(close: close) },
            onFocusChange: { focused in
                // キーボードで入力欄が隠れないよう、カードを大きくする
                if focused {
                    withAnimation(.smooth(duration: 0.35)) { detent = .large }
                }
            }
        )
        .disabled(isLoggingIn)

        Button {
            continueWithPassword(close: close)
        } label: {
            loginButtonLabel("ログイン", systemImage: "person.crop.circle.badge.checkmark")
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .disabled(isLoggingIn || !isCredentialValid)
    }

    /// ログインのボタンの中身（ログイン中はくるくるに入れ替える）
    private func loginButtonLabel(_ title: String, systemImage: String) -> some View {
        ZStack {
            Label(title, systemImage: systemImage)
                .fontWeight(.semibold)
                .opacity(isLoggingIn ? 0 : 1)
            if isLoggingIn {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    /// ユーザー名とパスワードがどちらも入力されているか
    private var isCredentialValid: Bool {
        !usernameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !passwordDraft.isEmpty
    }

    // MARK: - ログイン中の画面

    /// ログイン中の画面（アイコン・表示名の変更、アカウントの情報、ログアウト）
    private func accountContent(_ account: Account, close: GlassCardCloser) -> some View {
        VStack(spacing: 28) {
            VStack(spacing: 24) {
                avatarEditor(account)
                nameEditor(account)
            }

            // 保存に失敗したときのメッセージ
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
            }

            settingsSection("アカウント") {
                settingsRow(
                    "ユーザー名",
                    subtitle: "@\(account.username)",
                    systemImage: "person.text.rectangle.fill",
                    tint: .gray
                )
                if let email = account.email, !email.isEmpty {
                    rowDivider
                    settingsRow(email, systemImage: "envelope.fill", tint: .blue)
                }
            }

            settingsSection("思い出") {
                // 自分の投稿の一覧は、1つ下の画面に出す
                let count = myMemories(account).count
                navigationRow(
                    "自分の投稿",
                    subtitle: count > 0 ? "\(count)件" : "なし",
                    systemImage: "mappin.and.ellipse",
                    tint: .green,
                    to: .myPosts
                )
            }

            settingsSection("設定") {
                toggleRow(
                    "オフライン投稿をしない",
                    subtitle: disablesOfflinePosting
                        ? "オフラインのときは投稿せず、下書きに保存します"
                        : "オフラインのときもピンを立て、オンラインになったら自動で送信します",
                    systemImage: "icloud.slash.fill",
                    tint: .orange,
                    isOn: $disablesOfflinePosting
                )
                rowDivider
                // 送信待ちの一覧は、1つ下の画面に出す
                let count = OfflinePostQueue.shared.pending(for: account.id).count
                navigationRow(
                    "送信待ちの思い出",
                    subtitle: count > 0 ? "\(count)件" : "なし",
                    systemImage: "icloud.and.arrow.up.fill",
                    tint: .blue,
                    to: .pendingPosts
                )
            }

            #if DEBUG && !CROSSCHECK
            // Debug ビルドだけのデバッグ用の設定（1つ下の画面にまとめる）
            settingsSection(nil) {
                navigationRow(
                    "デバッグ",
                    systemImage: "ladybug.fill",
                    tint: .gray,
                    to: .debug
                )
            }
            #endif

            // 押すと行からメニューが変形して出てくる（標準のメニュー。送信待ちの取り消しと同じ作り）。
            // 行の背景も一緒に変形するよう、settingsSection に入れず、背景をメニューのボタンの中に描く
            Menu {
                Section("ログアウトしますか？") {
                    Button("ログアウト", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        logout(close: close)
                    }
                }
            } label: {
                settingsRow(
                    "ログアウト",
                    systemImage: "rectangle.portrait.and.arrow.right",
                    tint: .red,
                    titleColor: .red
                )
                .background(
                    Self.rowBackground,
                    in: RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)

            // アカウントを削除する行。押すと、消えるものを並べた画面へ進む
            NavigationLink(value: Page.deleteAccount) {
                settingsRow(
                    "アカウントを削除",
                    systemImage: "trash.fill",
                    tint: .red,
                    titleColor: .red
                )
                .overlay(alignment: .trailing) {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 20)
                }
                .background(
                    Self.rowBackground,
                    in: RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 8)
        .animation(.default, value: errorMessage)
        .onAppear { nameDraft = account.displayName }
    }

    // MARK: - アカウントを削除の画面

    /** アカウントを削除する画面。削除すると何が消えるかを1つずつ並べ、下のボタンで削除する。
        削除するときは、パスキー（クロスチェック版はパスワード）で本人確認する */
    private func deleteAccountPage(_ account: Account, close: GlassCardCloser) -> some View {
        // サーバーから消える、投稿した思い出と写真の数
        let posted = memories.filter { !$0.isPending && $0.accountID == account.id }
        let photoCount = posted.reduce(0) { $0 + $1.imageURLs.count }
        // この端末から消える、送信待ちと下書きの数
        let pendingCount = OfflinePostQueue.shared.pending(for: account.id).count
        let draftCount = MemoryDraftStore.decode(draftsData).filter { $0.accountID == account.id }.count

        return ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                // 見出しと説明
                VStack(alignment: .leading, spacing: 8) {
                    Text("アカウントを削除")
                        .font(.title2.bold())
                    Text("このアカウントと、投稿した思い出がサーバーから削除されます。削除したものは元に戻せません。")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)

                // 削除されるもの
                VStack(spacing: 12) {
                    deletionItem(title: "アカウント", detail: "\(account.displayName)・アイコン") {
                        AccountAvatar(account: account, size: 44)
                    }
                    deletionItem(
                        title: "投稿した思い出",
                        detail: posted.isEmpty
                            ? "まだありません"
                            : photoCount > 0 ? "\(posted.count)件・写真\(photoCount)枚" : "\(posted.count)件"
                    ) {
                        deletionIcon("mappin.and.ellipse")
                    }
                    if ServerConfig.usesPasswordLogin {
                        deletionItem(title: "ログイン情報", detail: "ユーザー名とパスワード") {
                            deletionIcon("key.fill")
                        }
                    } else {
                        deletionItem(
                            title: "パスキー",
                            detail: "サーバーと、iPhoneの「パスワード」アプリから削除されます"
                        ) {
                            deletionIcon("person.badge.key.fill")
                        }
                    }
                    // この端末に、まだ送れていない思い出が残っているときだけ出す
                    if pendingCount + draftCount > 0 {
                        deletionItem(
                            title: "この端末の思い出",
                            detail: [
                                pendingCount > 0 ? "送信待ち\(pendingCount)件" : nil,
                                draftCount > 0 ? "下書き\(draftCount)件" : nil,
                            ].compactMap(\.self).joined(separator: "・")
                        ) {
                            deletionIcon("tray.full.fill")
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        // 削除・キャンセルのボタンは、画面の下に固定する
        .safeAreaInset(edge: .bottom) {
            deleteAccountButtons(account, close: close)
        }
        .navigationBarTitleDisplayMode(.inline)
        // 戻るボタンは、前の画面のタイトルを出さず矢印だけにする
        .toolbarRole(.editor)
        // 削除している間は戻れないようにする
        .navigationBarBackButtonHidden(isDeletingAccount)
        .glassCardPageBackground()
        .onAppear { deleteErrorMessage = nil }
        // クロスチェック版は、パスワードで本人確認してから削除する
        .alert("パスワードを入力", isPresented: $isDeletePasswordPromptPresented) {
            SecureField("パスワード", text: $deletePasswordDraft)
            Button("削除", role: .destructive) {
                deleteAccount(account, password: deletePasswordDraft, close: close)
            }
            Button("キャンセル", role: .cancel) { deletePasswordDraft = "" }
        } message: {
            Text("アカウントを削除するには、パスワードを入力してください。")
        }
    }

    /// アカウントを削除の画面の下の、削除・キャンセルのボタン（とエラー）
    private func deleteAccountButtons(_ account: Account, close: GlassCardCloser) -> some View {
        VStack(spacing: 12) {
            if let deleteErrorMessage {
                Text(deleteErrorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }

            Button {
                if ServerConfig.usesPasswordLogin {
                    deletePasswordDraft = ""
                    isDeletePasswordPromptPresented = true
                } else {
                    deleteAccount(account, password: nil, close: close)
                }
            } label: {
                // 削除している間は、文字の代わりにくるくるを出す（ボタンの大きさは変えない）
                Text("アカウントを削除")
                    .fontWeight(.semibold)
                    .opacity(isDeletingAccount ? 0 : 1)
                    .overlay {
                        if isDeletingAccount {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.red)

            Button {
                path.removeLast()
            } label: {
                Text("キャンセル")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .controlSize(.extraLarge)
        .disabled(isDeletingAccount)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .animation(.default, value: deleteErrorMessage)
    }

    /// アカウントを削除の画面の、削除されるもの1つ（左にアイコン、右に名前と説明）
    private func deletionItem<Icon: View>(
        title: String,
        detail: String,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        HStack(spacing: 16) {
            icon()
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(
            Self.rowBackground,
            in: RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous)
        )
    }

    /// 削除されるものの、線で描いたアイコン
    private func deletionIcon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 28))
            .foregroundStyle(.tint)
    }

    /// 1つ下の画面へ進む設定の行（右端に矢印）
    private func navigationRow(
        _ title: String,
        subtitle: String? = nil,
        systemImage: String,
        tint: Color,
        to target: Page
    ) -> some View {
        NavigationLink(value: target) {
            settingsRow(title, subtitle: subtitle, systemImage: systemImage, tint: tint)
                // 右端の矢印（押すと1つ下の画面へ進む）
                .overlay(alignment: .trailing) {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 20)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - デバッグの画面

    /// デバッグ用の設定（Debug ビルドだけ。CrossCheck・Release では出さない）
    @ViewBuilder
    private var debugPage: some View {
        #if DEBUG && !CROSSCHECK
        pageScroll {
            VStack(spacing: 28) {
                settingsSection(nil) {
                    toggleRow(
                        "オフラインにする",
                        subtitle: "通信できる状態でも、オフラインのときと同じように動かします",
                        systemImage: "wifi.slash",
                        tint: .gray,
                        isOn: Binding(
                            get: { NetworkMonitor.shared.isSimulatingOffline },
                            set: { NetworkMonitor.shared.isSimulatingOffline = $0 }
                        )
                    )
                    rowDivider
                    toggleRow(
                        "低電力モードにする",
                        subtitle: "低電力モードでなくても、低電力モードのときと同じように動かします（地図を1枚だけ描く）",
                        systemImage: "battery.25percent",
                        tint: .yellow,
                        isOn: Binding(
                            get: { PowerMonitor.shared.isSimulatingLowPower },
                            set: { PowerMonitor.shared.isSimulatingLowPower = $0 }
                        )
                    )
                    rowDivider
                    toggleRow(
                        "パスキーが無いことにする",
                        subtitle: "この端末にパスキーが保存されていても、はじめての人の端末と同じように動かします（ログアウトして試します）",
                        systemImage: "person.badge.key.fill",
                        tint: .blue,
                        isOn: Binding(
                            get: { PasskeyDebug.shared.isSimulatingNoSavedPasskey },
                            set: { PasskeyDebug.shared.isSimulatingNoSavedPasskey = $0 }
                        )
                    )
                }
            }
            .padding(.top, 8)
        }
        .navigationTitle("デバッグ")
        #else
        EmptyView()
        #endif
    }

    // MARK: - 思い出 › 自分の投稿の画面

    /// 自分が投稿した思い出（送信待ちを先に、そのあとは新しい順）
    private func myMemories(_ account: Account) -> [Memory] {
        memories
            .filter { $0.isPending || $0.accountID == account.id }
            .sorted { lhs, rhs in
                // 送信待ちの仮の ID は負の数なので、先に並べる。サーバーの ID は大きいほど新しい
                if lhs.isPending != rhs.isPending { return lhs.isPending }
                return lhs.isPending ? lhs.id < rhs.id : lhs.id > rhs.id
            }
    }

    /// 自分の投稿の一覧。下に検索欄（標準の検索）を置く。押すとカードを閉じて、地図でその思い出を開く
    private func myPostsPage(_ account: Account, close: GlassCardCloser) -> some View {
        let mine = myMemories(account)
        let query = myPostsSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = query.isEmpty ? mine : mine.filter {
            $0.name.localizedStandardContains(query) || ($0.detail?.localizedStandardContains(query) ?? false)
        }
        return pageScroll {
            VStack(spacing: 28) {
                settingsSection(nil, footer: mine.isEmpty ? nil : "押すと地図でその思い出を開きます") {
                    if shown.isEmpty {
                        // 投稿が無いときと、検索で見つからなかったとき
                        Text(mine.isEmpty ? "まだ投稿した思い出はありません" : "見つかりませんでした")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 14)
                    } else {
                        ForEach(shown) { memory in
                            if memory.id != shown.first?.id {
                                Divider().padding(.leading, 20)
                            }
                            Button {
                                // カードを閉じてから、地図でその思い出を開く（親が閉じ終わるのを待って開く）
                                onSelectMemory(memory)
                                close()
                            } label: {
                                myPostRow(memory)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.top, 8)
            .animation(.smooth(duration: 0.3), value: shown.map(\.id))
        }
        .navigationTitle("自分の投稿")
        .searchable(text: $myPostsSearchText, prompt: "自分の投稿を検索")
        .searchFocused($isMyPostsSearchFocused)
        .toolbar {
            // 検索欄は下に出す
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
        }
    }

    /// 自分の投稿の1行（左に写真、名前と説明、送信待ちならその印）
    private func myPostRow(_ memory: Memory) -> some View {
        HStack(spacing: 12) {
            if let url = memory.imageURLs.first {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color(.tertiarySystemFill)
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(memory.name)
                    .lineLimit(1)
                if let detail = memory.trimmedDetail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if memory.isPending {
                    Label("送信待ち", systemImage: "icloud.and.arrow.up")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    // MARK: - 設定 › 送信待ちの思い出の画面

    /// 送信待ちの思い出の一覧。右上に編集ボタン、下に検索欄（標準の検索）を置く
    private func pendingPostsPage(_ account: Account) -> some View {
        pageScroll {
            pendingPostsList(OfflinePostQueue.shared.pending(for: account.id))
        }
        .navigationTitle("送信待ちの思い出")
        .searchable(text: $pendingSearchText, prompt: "送信待ちを検索")
        .searchFocused($isPendingSearchFocused)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                editButton(account)
            }
            // 検索欄は下に出す
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
        }
    }

    /// 検索欄の文字で絞り込んだ送信待ち（名前か説明に含むもの。空のときは全部）
    private func filteredPending(_ pending: [PendingMemory]) -> [PendingMemory] {
        let query = pendingSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return pending }
        return pending.filter {
            $0.name.localizedStandardContains(query) || ($0.detail?.localizedStandardContains(query) ?? false)
        }
    }

    /// 送信待ちの思い出の一覧と、その下の説明
    private func pendingPostsList(_ pending: [PendingMemory]) -> some View {
        let shown = filteredPending(pending)
        return VStack(spacing: 28) {
            settingsSection(
                nil,
                footer: pending.isEmpty
                    ? nil
                    : (NetworkMonitor.shared.isOnline ? "まもなく送信します" : "オンラインになると自動で送信します")
            ) {
                if shown.isEmpty {
                    // 送信待ちが無いときと、検索で見つからなかったとき
                    Text(pending.isEmpty ? "送信待ちの思い出はありません" : "見つかりませんでした")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                } else {
                    ForEach(shown) { post in
                        if post.id != shown.first?.id {
                            Divider().padding(.leading, 20)
                        }
                        pendingRow(post)
                    }
                }
            }
        }
        .padding(.top, 8)
        .animation(.smooth(duration: 0.3), value: shown.map(\.id))
    }

    /// アイコン変更のパネルと、その後ろの暗い幕。
    /// iOS のシートの中に写真ピッカーを埋め込むと、ピッカーがシートを画面いっぱいへ書き換えてしまうので、
    /// シートは使わず、同じ見た目のパネル（IconEditorPanel）をこの画面の上に自前で重ねる
    ///
    /// 下からせり上がる動きは、.transition(.move) や .offset ではなく、.position（レイアウトの位置）を
    /// 動かして作る。.move・.offset は描画の段階でずらすだけなので、ガラス（glassEffect）を付けた
    /// アイコンだけがずれずに最終位置に止まって見えてしまうため
    private var iconEditorLayer: some View {
        GeometryReader { geo in
            ZStack {
                if isIconEditorPresented {
                    // 後ろの暗い幕（標準のシートと同じように後ろを少し暗くし、カードのタップを止める）
                    Color.black.opacity(isIconEditorRaised ? 0.2 : 0)
                        .contentShape(Rectangle())
                        .onTapGesture {}
                }

                if isIconEditorPresented, let account {
                    IconEditorPanel(
                        account: account,
                        topInset: GlassCard.windowSafeAreaTop,
                        bottomInset: GlassCard.windowSafeAreaBottom,
                        onSave: { updated in store(updated) },
                        onClose: closeIconEditor
                    )
                    .frame(width: geo.size.width, height: geo.size.height)
                    // 下げているときは画面の外（すぐ下）に置き、上げると画面の位置へ動く
                    .position(
                        x: geo.size.width / 2,
                        y: geo.size.height * (isIconEditorRaised ? 0.5 : 1.5)
                    )
                    // 画面の外に置いた状態で一度描いてから、上げるアニメーションを始める
                    .onAppear {
                        withAnimation(Self.iconEditorAnimation) { isIconEditorRaised = true }
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    /// アイコン変更のパネルを下げてから外す
    private func closeIconEditor() {
        withAnimation(Self.iconEditorAnimation) {
            isIconEditorRaised = false
        } completion: {
            isIconEditorPresented = false
        }
    }

    /// アイコン（タップでアイコン変更のパネルを開く）
    private func avatarEditor(_ account: Account) -> some View {
        Button {
            // まず画面の外に置き（onAppear で上げる）
            isIconEditorRaised = false
            isIconEditorPresented = true
        } label: {
            AccountAvatar(account: account, size: 100)
                // 右下の鉛筆のボタン
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "pencil")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .glassEffect(.regular, in: Circle())
                        .offset(x: 6, y: 2)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("アイコンを変更")
    }

    /// 表示名の入力欄（中央に名前、右に鉛筆のボタン）
    private func nameEditor(_ account: Account) -> some View {
        HStack(spacing: 12) {
            // 右のボタンと同じ幅を左にも空けて、名前を真ん中に置く
            Color.clear.frame(width: 28, height: 1)

            TextField("表示名", text: $nameDraft)
                .font(.body.weight(.medium))
                .multilineTextAlignment(.center)
                .focused($isNameFocused)
                .submitLabel(.done)
                .onSubmit { isNameFocused = false }
                .disabled(isSavingName)

            Button {
                isNameFocused.toggle()
            } label: {
                Group {
                    if isSavingName {
                        ProgressView()
                    } else {
                        Image(systemName: isNameFocused ? "checkmark" : "pencil")
                            .font(.body.weight(.semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(isSavingName)
            .accessibilityLabel(isNameFocused ? "表示名を保存" : "表示名を変更")
        }
        .padding(.horizontal, 20)
        .frame(height: 60)
        // Liquid Glass の入力欄（触ると光って少し膨らむ）
        .glassEffect(.regular.interactive(), in: Capsule())
        .onChange(of: isNameFocused) { _, focused in
            if focused {
                // キーボードで入力欄が隠れないよう、カードを大きくする
                withAnimation(.smooth(duration: 0.35)) { detent = .large }
            } else {
                // 入力が終わったら（完了・チェック・ほかの場所のタップ）保存する
                saveName()
            }
        }
    }

    /// 見出し付きの設定のまとまり（角丸の背景に行を並べる）
    private func settingsSection<Content: View>(
        _ title: String?,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 20)
            }
            VStack(spacing: 0) {
                content()
            }
            .background(
                Self.rowBackground,
                in: RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous)
            )
            // まとまりの下の小さな説明
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
            }
        }
    }

    /// 設定の1行（色付きの四角いアイコン・タイトル・小さな説明）
    private func settingsRow(
        _ title: String,
        subtitle: String? = nil,
        systemImage: String,
        tint: Color,
        titleColor: Color = .primary
    ) -> some View {
        HStack(spacing: 14) {
            rowIcon(systemImage, tint: tint)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    /// 右端にトグルのある設定の1行（説明は折り返して全部出す）
    private func toggleRow(
        _ title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        isOn: Binding<Bool>
    ) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 14) {
                rowIcon(systemImage, tint: tint)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .animation(.default, value: isOn.wrappedValue)
    }

    /// 送信待ちの一覧の1行（名前・説明の始め・投稿した日時）
    private func pendingRow(_ post: PendingMemory) -> some View {
        HStack(spacing: 12) {
            // 編集中は、左に取り消しのボタンを出す。
            // 押すとボタンからメニューが変形して出てくる（標準のメニュー。×ボタンの閉じる前の確認と同じ作り）
            if isEditingPending {
                Menu {
                    Section("「\(post.name)」の送信を取り消しますか？") {
                        Button("下書きに戻す", systemImage: "tray.and.arrow.down") {
                            withAnimation(.smooth(duration: 0.3)) { OfflinePostQueue.shared.returnToDrafts(id: post.id) }
                        }
                        Button("削除", systemImage: "trash", role: .destructive) {
                            withAnimation(.smooth(duration: 0.3)) { OfflinePostQueue.shared.remove(id: post.id) }
                        }
                    }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("「\(post.name)」の送信を取り消す")
                .transition(.move(edge: .leading).combined(with: .opacity))
            }

            pendingRowText(post)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .transition(.opacity)
    }

    /// 送信待ちの一覧の1行の文字（名前・説明の始め・投稿した日時）
    private func pendingRowText(_ post: PendingMemory) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(post.name)
                .lineLimit(1)
            if let detail = post.detail, !detail.isEmpty {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Text(post.createdAt, format: .relative(presentation: .named))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 設定の行の、色付きの四角いアイコン
    private func rowIcon(_ systemImage: String, tint: Color) -> some View {
        Image(systemName: systemImage)
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// 行の区切り線（アイコンの右から引く）
    private var rowDivider: some View {
        Divider().padding(.leading, 68)
    }

    // MARK: - 操作

    /// アカウントを端末に保存し直す（ContentView などほかの画面にも反映される）
    private func store(_ account: Account) {
        accountData = try? JSONEncoder().encode(account)
    }

    /// 入力した表示名をサーバーへ保存する。空・長すぎる・変わっていないときは送らない
    private func saveName() {
        guard let account, !isSavingName else { return }
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !name.isEmpty else {
            nameDraft = account.displayName
            return
        }
        guard name.count <= Self.maxNameLength else {
            errorMessage = "表示名は\(Self.maxNameLength)文字以内にしてください"
            nameDraft = account.displayName
            return
        }
        guard name != account.displayName else {
            nameDraft = name
            return
        }

        errorMessage = nil
        isSavingName = true
        Task {
            defer { isSavingName = false }
            do {
                try await AuthService.updateProfile(accountID: account.id, dispName: name)
                var updated = account
                updated.dispName = name
                store(updated)
                nameDraft = name
                // ログインのシートや「パスワード」アプリでも、新しい表示名で出るようにする
                await PasskeyService.updatePasskeyName(for: updated)
            } catch {
                errorMessage = error.userMessage
                nameDraft = account.displayName
            }
        }
    }

    /// カードを閉じてから、端末に保存したアカウントを消してログアウトする。
    /// 消すと ContentView が新規作成の画面へ切り替わるので、カードが縮み終わってから行う
    private func logout(close: GlassCardCloser) {
        close {
            withAnimation(.smooth) { accountData = nil }
        }
    }

    /** 本人確認してアカウントを削除し、成功したらカードを閉じてログアウトする。
        password が nil ならパスキーで、あればそのパスワードで本人確認する（クロスチェック版）。
        削除できたら、この端末に残っているそのアカウントの送信待ちと下書きも消す（もう送れないので） */
    private func deleteAccount(_ account: Account, password: String?, close: GlassCardCloser) {
        guard !isDeletingAccount else { return }
        deleteErrorMessage = nil
        isDeletingAccount = true

        Task {
            defer {
                isDeletingAccount = false
                deletePasswordDraft = ""
            }
            do {
                if let password {
                    try await AuthService.deleteAccount(id: account.id, password: password)
                } else {
                    try await PasskeyService.deleteAccount(id: account.id)
                }
                removeLocalData(of: account.id)
                onAccountDeleted()
                // 消すと ContentView が新規作成の画面へ切り替わるので、カードが縮み終わってから行う（ログアウトと同じ）
                close {
                    withAnimation(.smooth) { accountData = nil }
                }
            } catch is CancellationError {
                // パスキーの選択をキャンセルしたときは何もしない
            } catch {
                deleteErrorMessage = error.userMessage
            }
        }
    }

    /// 削除したアカウントの送信待ちと下書きを、この端末から消す（付けていた画像も消える）
    private func removeLocalData(of accountID: Int) {
        let queue = OfflinePostQueue.shared
        for post in queue.pending(for: accountID) {
            queue.remove(id: post.id)
        }
        let drafts = MemoryDraftStore.decode(draftsData)
        let (removed, kept) = (drafts.filter { $0.accountID == accountID }, drafts.filter { $0.accountID != accountID })
        guard !removed.isEmpty else { return }
        draftsData = MemoryDraftStore.encode(kept)
        MemoryImageStore.delete(removed.flatMap(\.images))
    }

    /// 端末に保存されたパスキーでログインし、成功したらカードを閉じる
    private func continueWithPasskey(close: GlassCardCloser) {
        guard !isLoggingIn else { return }
        errorMessage = nil
        isLoggingIn = true

        Task {
            defer { isLoggingIn = false }
            do {
                let account = try await PasskeyService.login()
                // ログイン状態を端末に残す（次にカードを開いたときはログイン中の画面になる）
                accountData = try? JSONEncoder().encode(account)
                onLogin?(account)
                close()
            } catch is CancellationError {
                // パスキーの選択をキャンセルしたときは何も表示しない
                #if DEBUG
                print("[Passkey] キャンセルされました")
                #endif
            } catch {
                #if DEBUG
                // Xcode のデバッグエリアに、エラーの種類・ドメイン・コードまで詳しく出す
                let nsError = error as NSError
                print("""
                    [Passkey] ログインに失敗しました
                      error: \(error)
                      domain: \(nsError.domain) / code: \(nsError.code)
                      userInfo: \(nsError.userInfo)
                    """)
                #endif
                errorMessage = error.userMessage
            }
        }
    }

    /// 入力したユーザー名とパスワードでログインし、成功したらカードを閉じる（クロスチェック版）
    private func continueWithPassword(close: GlassCardCloser) {
        guard !isLoggingIn, isCredentialValid else { return }
        errorMessage = nil
        isLoggingIn = true
        let username = usernameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = passwordDraft

        Task {
            defer { isLoggingIn = false }
            do {
                let account = try await AuthService.login(username: username, password: password)
                // ログイン状態を端末に残す（次にカードを開いたときはログイン中の画面になる）
                accountData = try? JSONEncoder().encode(account)
                passwordDraft = ""
                onLogin?(account)
                close()
            } catch {
                errorMessage = error.userMessage
            }
        }
    }

    /// Apple でサインインする。
    /// TODO: サーバーのデータベースができたら、ASAuthorizationAppleIDProvider のリクエスト（scopes: fullName, email）を
    /// ASAuthorizationController で実行し、受け取った identityToken をサーバーへ送ってアカウントを受け取り、
    /// onLogin?(account) → close() を呼ぶ。
    /// 実際に動かすには、ターゲットの Signing & Capabilities に「Sign in with Apple」を追加する必要がある
    private func continueWithApple() {
        guard !isLoggingIn else { return }
        errorMessage = nil
    }
}

/// === アカウントのアイコン ===
/// iconUrl の画像を丸く表示する。data: URL（アプリから保存したもの）と http(s) の URL の両方に対応する。
/// 画像がない・読めないときは、グレーの丸に人のマークを出す
struct AccountAvatar: View {
    /// アイコンとして保存するときの一辺のピクセル数
    static let uploadSide: CGFloat = 256

    let account: Account
    var size: CGFloat

    var body: some View {
        Group {
            if let image = Self.decodeDataURL(account.iconUrl) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let url = account.iconUrl.flatMap(URL.init(string:)),
                      url.scheme == "http" || url.scheme == "https" {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    /// 画像がないときのアイコン
    private var placeholder: some View {
        ZStack {
            Circle().fill(Color(.systemGray4).gradient)
            Image(systemName: "person.fill")
                .font(.system(size: size * 0.45))
                .foregroundStyle(.white)
        }
    }

    /// "data:image/jpeg;base64,..." の形の文字列から画像を取り出す（それ以外は nil）
    static func decodeDataURL(_ string: String?) -> UIImage? {
        guard let string, string.hasPrefix("data:"),
              let comma = string.firstIndex(of: ",")
        else { return nil }
        return Data(base64Encoded: String(string[string.index(after: comma)...]))
            .flatMap(UIImage.init(data:))
    }
}

private extension Account {
    /// 表示名（未設定のときはユーザー名）
    var displayName: String {
        if let dispName, !dispName.isEmpty { return dispName }
        return username
    }
}

extension UIImage {
    /// crop の範囲（写真の座標の正方形）を切り抜いて side × side ピクセルに縮め、JPEG の data: URL にする。
    /// crop を省いたときは、真ん中を正方形に切り抜く
    func iconDataURL(side: CGFloat, crop: CGRect? = nil) -> String? {
        let shortSide = min(size.width, size.height)
        let crop = crop ?? CGRect(
            x: (size.width - shortSide) / 2,
            y: (size.height - shortSide) / 2,
            width: shortSide,
            height: shortSide
        )
        let scale = side / crop.width

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(
            size: CGSize(width: side, height: side),
            format: format
        ).image { _ in
            // 切り抜く範囲の左上が原点に来るようにずらして描く。
            // draw(in:) は写真の向き（imageOrientation）も反映して描く
            draw(in: CGRect(
                x: -crop.minX * scale,
                y: -crop.minY * scale,
                width: size.width * scale,
                height: size.height * scale
            ))
        }

        guard let jpeg = resized.jpegData(compressionQuality: 0.8) else { return nil }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }
}

#Preview {
    ZStack {
        // ガラスの見え方を確認するため、後ろに色を敷く
        LinearGradient(colors: [.teal, .green], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        AccountModal(sourceFrame: CGRect(x: 330, y: 760, width: 50, height: 50))
    }
}
