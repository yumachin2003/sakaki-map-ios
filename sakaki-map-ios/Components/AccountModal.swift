//
//  AccountModal.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/09.
//

import SwiftUI
import Combine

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

    /// ログイン中のアカウント（JSON）。ContentView と同じ保存先を見る。未ログインのときは nil
    @AppStorage(Account.storageKey) private var accountData: Data?

    /// 保存されているアカウントを読み出す（読めないときは未ログイン扱い）
    private var account: Account? {
        accountData.flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
    }

    @State private var isLoggingIn = false
    @State private var errorMessage: String?
    /// 入力中のユーザー名・パスワード（クロスチェック版のみ）
    @State private var usernameDraft = ""
    @State private var passwordDraft = ""
    /// ログアウトの確認を出しているか
    @State private var isLogoutConfirming = false
    /// 「オフライン投稿をしない」の設定（オンのときは、オフラインで投稿できなかった思い出を下書きに保存する）
    @AppStorage(OfflinePostQueue.disabledKey) private var disablesOfflinePosting = false
    /// ログイン中のカードで今出している画面
    @State private var page: Page = .main
    /// 1つの画面の幅（カードの中身の幅。画面を横に並べてスライドさせるのに使う。測るまでは 0）
    @State private var pageWidth: CGFloat = 0
    /// それぞれの画面の中身の高さ（今の画面の高さだけをスクロールできるようにするのに使う）
    @State private var pageHeights: [Page: CGFloat] = [:]
    /** 戻るスワイプで、指に合わせて画面を右へずらしている量。
        @GestureState だと、カードの中身（GlassCardModal があとで呼ぶ content の中）で読んでも
        ドラッグ中に描き直されなかったので、@State で持つ */
    @State private var backSwipeOffset: CGFloat = 0
    /// 今のドラッグが戻るスワイプ（右向き）か。動き始めの向きで決め、決まる前は nil
    @State private var isBackSwiping: Bool?
    /** ドラッグ中か（指を離すと自動で false に戻る）。
        スクロールに取られるなどしてドラッグが途中で止まると onEnded が呼ばれないので、
        これが false に戻ったのを body で見て、ずらしたままの画面を元へ戻す */
    @GestureState private var isBackSwipeTracking = false

    /// 送信待ちの一覧の検索欄に入力した文字
    @State private var pendingSearchText = ""
    /// 送信待ちの一覧の検索欄にフォーカスがあるか
    @FocusState private var isPendingSearchFocused: Bool
    /// 送信待ちの一覧を編集している（取り消しのボタンを出している）か
    @State private var isEditingPending = false
    /// 取り消すかを確認している送信待ちの思い出（確認を出していないときは nil）
    @State private var pendingToCancel: PendingMemory?
    /** キーボードの高さ（出ていないときは 0）。
        ガラスのカードはキーボードを避けずに画面の下まで広がるので、左下の検索欄がキーボードに隠れないよう、このぶん持ち上げる */
    @State private var keyboardHeight: CGFloat = 0

    /// ログイン中のカードの画面
    private enum Page: Hashable {
        case main          // アカウントの情報と設定
        case pendingPosts  // 設定 › 送信待ちの思い出（オフラインで投稿して、まだ送れていない思い出の一覧）
        case debug         // デバッグ（Debug ビルドだけ。オフライン状態の切り替え）
    }
    /** 最初の画面の右隣に並べておく、1つ下の画面。
        最初の画面へ戻るスライドの間も右へ抜けていく画面を出しておけるよう、page とは別に持ち、次に進むときに入れ替える */
    @State private var subPage: Page = .pendingPosts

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

    /// カードが止まる高さ（表示名の入力中は大にする）
    @State private var detent: GlassCard.Detent = .medium

    /// 閉じるときに縮む先の大きさ（ボタンに対する比率）。親のボタンもこの大きさから 100% へ戻す
    static let collapsedScale = GlassCard.collapsedScale

    var body: some View {
        GlassCardModal(
            sourceFrame: sourceFrame,
            title: title,
            detent: $detent,
            onCollapse: onCollapse,
            onCloseStart: onCloseStart
        ) { _ in
            EmptyView()
        } trailing: { _ in
            // 送信待ちの画面では、右上に編集ボタンを出す
            if let account, page == .pendingPosts {
                editButton(account)
            }
        } content: { close in
            // ログイン中はアカウントの情報、未ログインのときはログイン方法を出す
            if let account {
                pages(account, close: close)
            } else {
                form(close: close)
            }
        }
        // 送信待ちの画面から戻ったら、編集・検索をやめる（次に開いたときは最初の状態にする）
        .onChange(of: page) { _, newPage in
            guard newPage == .main else { return }
            isPendingSearchFocused = false
            isEditingPending = false
            pendingSearchText = ""
        }
        // 検索欄に入力するときは、キーボードで一覧が隠れないようカードを大きくする
        .onChange(of: isPendingSearchFocused) { _, focused in
            if focused {
                withAnimation(.smooth(duration: 0.35)) { detent = .large }
            }
        }
        // キーボードの高さを覚えておき、左下の戻るボタンと検索欄を持ち上げる
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { notification in
            let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            withAnimation(.smooth(duration: 0.3)) { keyboardHeight = frame?.height ?? 0 }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.smooth(duration: 0.3)) { keyboardHeight = 0 }
        }
        // アイコン変更のパネル（カードの上に、下からせり上がって重なる）
        .overlay { iconEditorLayer }
        // 戻るスワイプが途中で止まった（onEnded が呼ばれなかった）ときは、ずらした画面を元へ戻す
        .onChange(of: isBackSwipeTracking) { _, isTracking in
            guard !isTracking else { return }
            isBackSwiping = nil
            if backSwipeOffset != 0 {
                withAnimation(Self.pageAnimation) { backSwipeOffset = 0 }
            }
        }
    }

    /// ヘッダーの真ん中のタイトル（ログイン中の最初の画面は、アイコンと名前が見出しになるので出さない）
    private var title: String? {
        guard account != nil else { return "ログイン" }
        switch page {
        case .main: return nil
        case .pendingPosts: return "送信待ちの思い出"
        case .debug: return "デバッグ"
        }
    }

    /// 1つ下の画面から最初の画面へ戻るボタン（1つ下の画面の左下に浮かべる）
    private var backButton: some View {
        Button {
            withAnimation(Self.pageAnimation) { page = .main }
        } label: {
            Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .frame(width: Self.backButtonSize, height: Self.backButtonSize)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel("戻る")
    }

    /// 送信待ちの画面の右上の編集ボタン（押すと各行に取り消しのボタンを出し、「完了」に変わる）
    private func editButton(_ account: Account) -> some View {
        let isEmpty = OfflinePostQueue.shared.pending(for: account.id).isEmpty
        return Button {
            isPendingSearchFocused = false
            withAnimation(.smooth(duration: 0.3)) { isEditingPending.toggle() }
        } label: {
            Text(isEditingPending ? "完了" : "編集")
                .font(.body.weight(.semibold))
                .foregroundStyle(isEditingPending ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .contentTransition(.opacity)
                .padding(.horizontal, 16)
                .frame(height: Self.backButtonSize)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // 編集中は「完了」をアクセントカラーのガラスにする
        .glassEffect(
            isEditingPending ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
            in: Capsule()
        )
        // 送信待ちが無いときは編集できない（編集中に無くなったときは「完了」で抜けられるようにする）
        .disabled(isEmpty && !isEditingPending)
        .opacity(isEmpty && !isEditingPending ? 0.5 : 1)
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

            settingsSection(nil) {
                Button {
                    isLogoutConfirming = true
                } label: {
                    settingsRow(
                        "ログアウト",
                        systemImage: "rectangle.portrait.and.arrow.right",
                        tint: .red,
                        titleColor: .red
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .confirmationDialog(
                    "ログアウトしますか？",
                    isPresented: $isLogoutConfirming,
                    titleVisibility: .visible
                ) {
                    Button("ログアウト", role: .destructive) { logout(close: close) }
                }
            }
        }
        .padding(.top, 8)
        .animation(.default, value: errorMessage)
        .onAppear { nameDraft = account.displayName }
    }

    /// 画面を切り替える動き
    private static let pageAnimation: Animation = .smooth(duration: 0.35)
    /// 横に並べた画面同士の間隔（カードの中身の左右の余白の合計。隣の画面の端が余白に見えないようにする）
    private static let pageSpacing: CGFloat = 40

    /** ログイン中の画面（最初の画面と、1つ下の画面）。
        2つの画面を横に並べておき、並びを左端・右端のどちらに揃えるかを切り替えて、横にスライドさせる。
        画面を出し入れ（transition）すると、ガラス（glassEffect）があるので .move では動かせず、
        レイアウトの位置を変える方法では出し入れのときに動きが付かないため、両方の画面を置いたまま位置だけを動かす */
    @ViewBuilder
    private func pages(_ account: Account, close: GlassCardCloser) -> some View {
        Group {
            if pageWidth > 0 {
                HStack(alignment: .top, spacing: Self.pageSpacing) {
                    pageView(.main) { accountContent(account, close: close) }
                    pageView(subPage) { subPageContent(subPage, account: account) }
                }
                // 戻るスワイプ中は、指に合わせて並び全体を右へずらす。
                // ガラスも一緒に動くよう、.offset ではなく余白（レイアウト）でずらす（左右で打ち消して幅は変えない）
                .padding(.leading, backSwipeOffset)
                .padding(.trailing, -backSwipeOffset)
                // 並び全体（最初の画面と、右隣の1つ下の画面）を1画面の幅の枠に入れ、揃える端を変えて見える画面を切り替える
                .frame(width: pageWidth, alignment: page == .main ? .leading : .trailing)
                // 1つ下の画面にいるときは、右へのスワイプで戻れる
                .simultaneousGesture(backSwipeGesture, isEnabled: page != .main)
                // スクロールできる高さは、今の画面の高さだけにする（隣の画面の高さぶん余計にスクロールしないように）
                .frame(height: pageHeights[page], alignment: .top)
            } else {
                // 幅を測るまでは、最初の画面だけを出す
                accountContent(account, close: close)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            pageWidth = newWidth
        }
    }

    /// 1つ下の画面へ進む（右隣の画面を入れ替えてから、横にスライドする）
    private func open(_ target: Page) {
        isNameFocused = false
        // 右隣は画面の外にあるので、入れ替えは動きを付けずに行う
        subPage = target
        withAnimation(Self.pageAnimation) { page = target }
    }

    /// 1つ下の画面へ進む設定の行（右端に矢印）
    private func navigationRow(
        _ title: String,
        subtitle: String? = nil,
        systemImage: String,
        tint: Color,
        to target: Page
    ) -> some View {
        Button {
            open(target)
        } label: {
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

    /// 1つ下の画面の中身
    @ViewBuilder
    private func subPageContent(_ target: Page, account: Account) -> some View {
        switch target {
        case .main: EmptyView()
        case .pendingPosts: pendingPostsContent(account)
        case .debug: debugContent
        }
    }

    /** 1つ下の画面の入れ物。中身が短くても、カードの下端まで戻るスワイプを受けられるよう、見えている高さいっぱいまで広げ、
        左下に戻るボタン（と accessory で渡したもの）を浮かべる */
    private func subPageContainer<Content: View, Accessory: View>(
        @ViewBuilder content: () -> Content,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) -> some View {
        ZStack(alignment: .top) {
            // スクロールの見えている高さから、カードの中身の上下の余白（GlassCardModal の 16 と 24）を除いた高さまで広げる
            Color.clear
                .containerRelativeFrame(.vertical) { length, _ in
                    max(length - Self.cardContentVerticalPadding, 0)
                }

            content()
                // 中身が長くても、最後が左下の戻るボタンなどに隠れないよう、下にそのぶん空ける
                .padding(.bottom, Self.backButtonSize + 16 + keyboardLift)
        }
        // 中身のない所（行のすき間や下の空き）でも戻るスワイプを受けられるようにする
        .contentShape(Rectangle())
        // 左下の戻るボタンと、その横に置くもの（画面と一緒にスライドする）
        .overlay(alignment: .bottomLeading) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    backButton
                    accessory()
                }
            }
            .padding(.bottom, keyboardLift)
        }
    }

    // MARK: - デバッグの画面

    /// デバッグ用の設定（Debug ビルドだけ。CrossCheck・Release では出さない）
    @ViewBuilder
    private var debugContent: some View {
        #if DEBUG && !CROSSCHECK
        subPageContainer {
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
                }
            }
            .padding(.top, 8)
        }
        #else
        EmptyView()
        #endif
    }

    /** 1つ下の画面から最初の画面へ戻るスワイプ。iOS の戻るスワイプと同じく、画面が指についてくる。
        動き始めが右向きのときだけ戻るスワイプとして扱い、縦のスクロールやカードの高さの変更とはぶつからないようにする。
        指を離したとき、幅の 35% 以上ずらしたか、勢いよく払ったら戻り、そうでなければ元の位置へ戻す */
    private var backSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($isBackSwipeTracking) { _, state, _ in
                state = true
            }
            .onChanged { value in
                let dx = value.translation.width
                if isBackSwiping == nil {
                    isBackSwiping = dx > 0 && abs(dx) > abs(value.translation.height)
                }
                guard isBackSwiping == true else { return }
                backSwipeOffset = max(dx, 0)
            }
            .onEnded { value in
                // isBackSwipeTracking が戻ったときの処理と、どちらが先に呼ばれても動くよう、
                // 向きは isBackSwiping ではなく、ここで移動量から判断する
                isBackSwiping = nil
                let dx = value.translation.width
                let isHorizontal = dx > 0 && abs(dx) > abs(value.translation.height)
                let goesBack = isHorizontal
                    && (dx > pageWidth * 0.35 || value.predictedEndTranslation.width > pageWidth * 0.6)
                withAnimation(Self.pageAnimation) {
                    if goesBack { page = .main }
                    backSwipeOffset = 0
                }
            }
    }

    /// 横に並べる1つの画面（幅を揃え、高さを測る。見えていない画面は押せず、読み上げもしない）
    private func pageView<Content: View>(_ target: Page, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: pageWidth, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                pageHeights[target] = newHeight
            }
            .allowsHitTesting(page == target)
            .accessibilityHidden(page != target)
    }

    // MARK: - 設定 › 送信待ちの思い出の画面

    /// 送信待ちの思い出の一覧（右へスワイプすると最初の画面へ戻る。スワイプは pages の backSwipeGesture で受ける）
    private func pendingPostsContent(_ account: Account) -> some View {
        let pending = OfflinePostQueue.shared.pending(for: account.id)
        return subPageContainer {
            pendingPostsList(pending)
        } accessory: {
            // 戻るボタンの横の検索欄（送信待ちがあるときだけ）
            if !pending.isEmpty {
                pendingSearchField
            }
        }
        // 取り消すときの確認（下書きに戻すか、消すか）
        .confirmationDialog(
            pendingToCancel.map { "「\($0.name)」の送信を取り消しますか？" } ?? "",
            isPresented: Binding(
                get: { pendingToCancel != nil },
                set: { if !$0 { pendingToCancel = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingToCancel
        ) { post in
            Button("下書きに戻す") {
                withAnimation(.smooth(duration: 0.3)) { OfflinePostQueue.shared.returnToDrafts(id: post.id) }
            }
            Button("削除", role: .destructive) {
                withAnimation(.smooth(duration: 0.3)) { OfflinePostQueue.shared.remove(id: post.id) }
            }
        } message: { _ in
            Text("下書きに戻すと、思い出の追加の「下書き」から直して投稿し直せます。")
        }
    }

    /** キーボードが出ているときに、左下の戻るボタンと検索欄を持ち上げる量。
        カードの下端は画面の下端から outerPadding、中身の下端はそこから 24 上にあるので、
        キーボードの上端から 8 空くところまで上げる */
    private var keyboardLift: CGFloat {
        guard keyboardHeight > 0 else { return 0 }
        return max(keyboardHeight - GlassCard.outerPadding - 24 + 8, 0)
    }

    /// 戻るボタンの横の、送信待ちを名前と説明で絞り込む検索欄
    private var pendingSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("送信待ちを検索", text: $pendingSearchText)
                .focused($isPendingSearchFocused)
                .submitLabel(.search)
                .onSubmit { isPendingSearchFocused = false }
            if !pendingSearchText.isEmpty {
                Button {
                    pendingSearchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("検索をクリア")
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .frame(height: Self.backButtonSize)
        .glassEffect(.regular.interactive(), in: Capsule())
    }

    /// 検索欄の文字で絞り込んだ送信待ち（名前か説明に含むもの。空のときは全部）
    private func filteredPending(_ pending: [PendingMemory]) -> [PendingMemory] {
        let query = pendingSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return pending }
        return pending.filter {
            $0.name.localizedStandardContains(query) || ($0.detail?.localizedStandardContains(query) ?? false)
        }
    }

    /// 戻るボタンの大きさ（ヘッダーの×ボタンと同じ）
    private static let backButtonSize: CGFloat = 44

    /// カードの中身の上下の余白の合計（GlassCardModal で中身の上に 16、下に 24 空けている）
    private static let cardContentVerticalPadding: CGFloat = 16 + 24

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
            // 編集中は、左に取り消しのボタンを出す
            if isEditingPending {
                Button {
                    pendingToCancel = post
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red)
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
            } catch {
                errorMessage = error.localizedDescription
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
                errorMessage = error.localizedDescription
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
                errorMessage = error.localizedDescription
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
