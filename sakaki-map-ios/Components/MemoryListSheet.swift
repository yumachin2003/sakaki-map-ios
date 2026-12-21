//
//  MemoryListSheet.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/10/08.
//

import SwiftUI

/// === 思い出の場所リスト（下から出てくるシート）===
struct MemoryListSheet: View {
    let memories: [Memory]
    @Binding var searchText: String
    /// 計測した検索バー（ピル）の高さを親へ返す
    @Binding var searchBarHeight: CGFloat
    /// 検索バーがフォーカスされているか
    @FocusState private var isSearchFocused: Bool
    /// アカウントボタンの画面上の位置（ここからガラスのカードが広がる）
    @State private var accountButtonFrame: CGRect = .zero
    /// 追加ボタンの画面上の位置（ここからガラスのカードが広がる）
    @State private var addButtonFrame: CGRect = .zero
    /// 地図と一覧に、自分が投稿した思い出だけを出しているか（絞り込みボタンの色と、ヘッダーの見出しに使う）
    @AppStorage(MemoryFilter.showsOnlyMineKey) private var showsOnlyMyMemories = false
    /// 実際に自分の思い出だけに絞り込んでいるか（ログインしていないときは絞り込まない。MemoryMapView と同じ）
    private var isShowingOnlyMine: Bool { showsOnlyMyMemories && account != nil }
    /// ボタンから広げるガラスのカード
    private enum ActiveCard: Identifiable {
        case account     // アカウント
        case addMemory   // 思い出の追加
        case drafts      // 思い出の下書き（思い出の追加のカードを、下書きの一覧から開く）
        var id: Self { self }

        /// 追加ボタンから広げるカードか
        var isFromAddButton: Bool { self != .account }
    }
    /// 今出しているカード（出していないときは nil）
    @State private var activeCard: ActiveCard?
    /// カードが広がる起点のボタンの位置（画面座標）
    @State private var cardSourceFrame: CGRect = .zero
    /// 開くカードが最初に止まる高さ（一覧シートが全画面のときは、カードも大で開く）
    @State private var cardInitialDetent: GlassCard.Detent = .medium
    /// アイコンを隠しているボタン（カードが出ている間は、元のボタンのアイコンだけ消す）
    @State private var iconHiddenCard: ActiveCard?
    /// ログインしていないときの「ログインが必要です」を表示しているか
    @State private var isLoginRequiredAlertPresented = false
    /** アカウントのカードの「自分の投稿」で選ばれた思い出。
        カードを出している間は地図の詳細シートを出せないので、カードが閉じ終わってから開く */
    @State private var memoryToOpenAfterCard: Memory?
    /// ログイン中のアカウント（JSON）。ContentView・AccountModal と同じ保存先を見る。
    /// アイコンを変えるとここも書き換わるので、アカウントボタンのアイコンもすぐ変わる
    @AppStorage(Account.storageKey) private var accountData: Data?

    /// 保存されているアカウント（読めないときは nil）
    private var account: Account? {
        accountData.flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
    }
    /// 現在のシート（コンテンツ）の高さを親へ返す
    @Binding var sheetHeight: CGFloat
    /// ユーザーボタンが押されたときの処理（遷移先は親で決める）
    var onUserButtonTap: () -> Void = {}
    /// リストの思い出が押されたときの処理（フォーカスは親で行う）
    var onSelectMemory: (Memory) -> Void = { _ in }
    /// 思い出を追加できたときの処理（一覧の取り直しは親で行う）
    var onMemoryAdded: () -> Void = {}

    /// 検索バー周りの均一マージン（上下で共通）
    static let searchBarMargin: CGFloat = 12
    /// 最小ディテント時に検索バー以外で確保する高さ（上下マージンの合計）。
    /// 下側はセーフエリアを無視して手動で余白を取っているぶん上側が詰まって見えるので、2倍より多めに取る。
    static let collapsedMargins: CGFloat = searchBarMargin * 2.5

    /// ヘッダーの上下の余白
    private static let headerTopPadding: CGFloat = 20
    private static let headerBottomPadding: CGFloat = 8

    /** 最小ディテント（検索バーだけ）から広げた高さ。
        最小時の実測は最小ディテントより少し大きくなることがあるので、4pt の遊びを取ってから数える */
    private var extraHeight: CGFloat {
        max(sheetHeight - (searchBarHeight + Self.collapsedMargins + 4), 0)
    }

    /// ヘッダーの行が検索バーから離れきってから、ヘッダー表示や検索バーの拡大を終えるまでの距離
    private static let rowSeparationDistance: CGFloat = 16

    /// ヘッダーの行（アカウントボタンの行）の下端と、検索バー上端とのすき間（重なっている間は負）
    private var headerRowGap: CGFloat {
        searchBarTop - (accountButtonTop + searchBarHeight)
    }

    /** ヘッダーの行が検索バーからどれだけ離れたか（0 → 1）。
        ヘッダーの行が検索バーと重なっている間は 0 のままにし、離れきってから 16pt かけて 1 にする。
        途中で変え始めると、薄いヘッダーの文字が検索バーに透けたり、広がった検索バーがボタンの下に潜り込んだりするため。 */
    private var headerRowSeparation: CGFloat {
        min(max(headerRowGap / Self.rowSeparationDistance, 0), 1)
    }

    /** ヘッダーとリストをどれだけ表示するか（0 → 1）。
        ヘッダーの行が検索バーから離れてから少しずつフェードインさせる。
        最小時は 0 にしてリストを隠し、検索バーのガラスにリスト内容が透けないようにする。 */
    private var headerProgress: CGFloat {
        headerRowSeparation
    }

    /// 検索バー下の余白
    private static let searchBarBottomPadding: CGFloat = searchBarMargin * 1.25

    /// シート上端から検索バー上端までの距離
    private var searchBarTop: CGFloat {
        sheetHeight - Self.searchBarBottomPadding - searchBarHeight
    }

    /** シート上端からアカウントボタン上端までの距離。
        最小時は検索バーの横に並び、シートを広げるとヘッダーの位置（シート上端から headerTopPadding）で止まる。
        止まった後はシート上端に固定されるので、シートの拡大に合わせてそのまま上へ移動する。 */
    private var accountButtonTop: CGFloat {
        // 遊びの範囲（最小時）では検索バーにぴったり揃え、それより広げたら最小時の位置に留める。
        // ただしヘッダーの位置より下には下げず、そこからはシート上端に固定する
        let collapsedTop = searchBarTop - extraHeight
        // シートの高さを計測する前は負になるので 0 で止める
        return max(min(searchBarTop, max(collapsedTop, Self.headerTopPadding)), 0)
    }

    /// アカウントボタンが検索バーの行にかかっているか
    private var isAccountButtonInSearchRow: Bool {
        headerRowGap < 0
    }

    /** 検索バーを広げ始めるのを、ボタンが検索バーの行から離れきる何 pt 前にするか。
        大きくするほど早く広がり始める（ボタンの下端と検索バーの上端がこのぶん重なっている間に広がり出す） */
    private static let searchBarWidenLead: CGFloat = 15

    /// 検索バーをどれだけ広げたか（0: ボタンのぶん縮めている → 1: 横幅いっぱい）
    private var searchBarWidenProgress: CGFloat {
        min(max((headerRowGap + Self.searchBarWidenLead) / Self.rowSeparationDistance, 0), 1)
    }

    /// 検索バーの行に並ぶボタン同士のすき間（検索バーの HStack の spacing と同じ）
    private static let trailingButtonSpacing: CGFloat = 8

    /// 検索バー（と追加ボタン）の右側に空けておく幅（横にアカウントボタンがあるぶん）
    private var searchBarTrailingInset: CGFloat {
        // アカウントボタンが検索バーの行から離れるのに合わせて、空いたぶん検索バーと追加ボタンを右へ広げる
        (searchBarHeight + Self.trailingButtonSpacing) * (1 - searchBarWidenProgress)
    }

    /// 絞り込みボタンを出すか（シートを広げて、アカウントボタンが検索バーの行から離れたときだけ出す）
    private var showsFilterButton: Bool {
        headerRowSeparation > 0
    }

    /// 円形ガラスボタンのアイコン（検索バーと同じ高さ）
    /// アカウントボタンの中身。アイコンを設定していればそのアイコン、なければ人のマーク
    @ViewBuilder
    private var accountButtonIcon: some View {
        if let account, account.iconUrl?.isEmpty == false {
            // ガラスの縁が少し見えるよう、ボタンより一回り小さく出す
            AccountAvatar(account: account, size: max(searchBarHeight - Self.accountIconInset * 2, 0))
                .frame(width: searchBarHeight, height: searchBarHeight)
                .contentShape(Circle())
        } else {
            circleIcon("person.fill")
        }
    }

    /// アカウントボタンの縁から、中のアイコンまでの余白
    private static let accountIconInset: CGFloat = 3

    private func circleIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.title3)
            .foregroundStyle(.secondary)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: searchBarHeight, height: searchBarHeight)
            .contentShape(Circle())
    }

    /// 検索テキストで絞り込んだ一覧
    private var filteredMemories: [Memory] {
        guard !searchText.isEmpty else { return memories }
        return memories.filter { $0.name.localizedStandardContains(searchText) }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // 場所一覧（検索バーの裏まで表示し、ガラス越しに透けさせる）
            List(filteredMemories) { memory in
                // 押すとその思い出の地点へフォーカスする
                Button {
                    onSelectMemory(memory)
                } label: {
                    HStack {
                        Text(memory.name)
                            .foregroundStyle(.primary)
                        // オフラインで投稿して送信待ちの思い出には、雲のマークを付ける
                        if memory.isPending {
                            Spacer()
                            Image(systemName: "icloud.and.arrow.up")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("送信待ち")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // 末尾の行が検索バーに隠れ続けないよう、下に検索バーぶんの余白を確保
            .safeAreaInset(edge: .bottom) {
                Color.clear
                    .frame(height: searchBarHeight + Self.searchBarMargin * 2)
            }
            // 引き延ばした時のヘッダー（右側にはシート上端に固定したアカウントボタンが重なる）
            .safeAreaBar(edge: .top) {
                HStack {
                    // 自分の思い出だけ表示しているときは、見出しもそれに合わせる
                    Text(isShowingOnlyMine ? "自分の思い出一覧" : "みんなの思い出一覧")
                        .font(.title2.bold())
                        .contentTransition(.opacity)
                    Spacer()
                }
                .animation(.default, value: isShowingOnlyMine)
                // アカウントボタンと同じ高さを確保し、ヘッダーの高さを保つ
                .frame(height: searchBarHeight)
                .padding(.horizontal)
                .padding(.top, Self.headerTopPadding)
                .padding(.bottom, Self.headerBottomPadding)
            }
            // シートが細いとヘッダーぶん高さがはみ出すが、計測するシートの高さは実際の高さからずれないようにし、
            // はみ出しは下（検索バーの裏）へ逃がしてヘッダーをシート上端に留める
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            // 広げた高さに合わせてヘッダーとリストをフェードインする
            .opacity(headerProgress)
            .animation(.easeOut(duration: 0.15), value: headerProgress)
            // 薄いうちはリストを押せないようにする
            .allowsHitTesting(headerProgress >= 0.5)

            // 検索バー＋バツボタン（リストの前面にオーバーレイ・上下マージン均一）
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // 検索バー
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("思い出を検索", text: $searchText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isSearchFocused)
                        if isSearchFocused {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(12)
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 25))
                    // ピル自体の高さを計測して親へ返す（最小ディテントの算出に使う）
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { newHeight in
                        searchBarHeight = newHeight
                    }

                    // 追加ボタン（検索バーと同じ行に並べ、シートを広げてもこの行に留まる）。
                    // 検索中はバツボタンと入れ替える
                    if !isSearchFocused {
                        addMemoryButton
                    }

                    // 検索中だけ横に出すバツボタン（押すと検索バーの入力状態を解除）
                    if isSearchFocused {
                        Button {
                            isSearchFocused = false
                        } label: {
                            circleIcon("xmark")
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .accessibilityLabel("検索をやめる")
                    }
                }
            }
            .animation(.easeInOut(duration: 0.2), value: isSearchFocused)
            // アカウントボタンが横にある間は、そのぶん検索バーと追加ボタンを左へ寄せる
            .padding(.trailing, isSearchFocused ? 0 : searchBarTrailingInset)
            // 指を離すと計測した高さは止まる先の値へ一気に飛ぶので、シートの吸着に合わせて滑らかに変える
            .animation(.smooth(duration: 0.35), value: searchBarTrailingInset)
            .padding(.horizontal)
            .padding(.bottom, Self.searchBarBottomPadding)
        }
        // 絞り込みボタンとアカウントボタン（最小時は検索バーの横、広げるとシート上端に固定されて一緒に上へ移動する）
        .overlay(alignment: .topTrailing) {
            GlassEffectContainer(spacing: Self.trailingButtonSpacing) {
                HStack(spacing: Self.trailingButtonSpacing) {
                    // シートを広げたときだけ、アカウントボタンの左に絞り込みボタンを出す
                    if showsFilterButton {
                        filterButton
                            .transition(.opacity.combined(with: .scale(scale: 0.6)))
                    }
                    accountButton
                }
            }
            .animation(.smooth(duration: 0.3), value: showsFilterButton)
                .padding(.top, accountButtonTop)
                .padding(.trailing)
                // 検索バーと同じく、指を離したときの高さの飛びを滑らかにする
                .animation(.smooth(duration: 0.35), value: accountButtonTop)
                // 検索中に検索バーの行にいるときは、バツボタンと重なるので隠す
                .opacity(isSearchFocused && isAccountButtonInSearchRow ? 0 : 1)
                .allowsHitTesting(!(isSearchFocused && isAccountButtonInSearchRow))
                .animation(.easeInOut(duration: 0.2), value: isSearchFocused)
        }
        // 下部セーフエリアを無視し、検索バー下の余白を上側と同じ値で手動指定して均一にする
        .ignoresSafeArea(.container, edges: .bottom)
        // シートの背景を、透明なガラス＋上端だけ透けた不透明な背景にする。
        // 最小時（検索バーだけ）は全面ガラスにし、広げるにつれてリストと一緒に不透明な背景を出す
        .glassSheet(fadeOpacity: headerProgress)
        // シートの高さを計測し、最小かどうかの判定に使う
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            sheetHeight = newHeight
        }
        // アカウント・思い出の追加のカード。
        // 標準のシートだと全画面・キーボード表示で背景が不透明になりガラスが消えるため、
        // 透明な fullScreenCover の上に自前のガラスのカードを出す（GlassCardModal）。
        // 標準のズーム遷移は、透明な入れ物の縁に影が出て黒い線が横切るので使わない
        .fullScreenCover(item: $activeCard) {
            // 念のため、どんな閉じ方でもアイコンは必ず表示に戻す
            iconHiddenCard = nil
            // 「自分の投稿」で選ばれた思い出があれば、カードが閉じ終わったので地図で開く
            if let memory = memoryToOpenAfterCard {
                memoryToOpenAfterCard = nil
                onSelectMemory(memory)
            }
        } content: { card in
            cardView(card)
                .presentationBackground(.clear)
        }
        // ログインしていないときに追加ボタンを押したら、ログインを促す
        .alert("ログインが必要です", isPresented: $isLoginRequiredAlertPresented) {
            Button("ログイン") { openCard(.account) }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("思い出を追加するには、ログインしてください。")
        }
    }

    /// カードの中身
    @ViewBuilder
    private func cardView(_ card: ActiveCard) -> some View {
        switch card {
        case .account:
            AccountModal(
                sourceFrame: cardSourceFrame,
                // 縮んだガラスがフェードアウトするのと同時に、アイコンをフェードインさせる
                onCollapse: { iconHiddenCard = nil },
                memories: memories,
                onSelectMemory: { memory in memoryToOpenAfterCard = memory },
                // アカウントを削除したら、その人の思い出が消えるので、地図と一覧を取り直す
                onAccountDeleted: onMemoryAdded,
                initialDetent: cardInitialDetent
            )
        case .addMemory, .drafts:
            if let account {
                AddMemoryModal(
                    account: account,
                    sourceFrame: cardSourceFrame,
                    initialMode: card == .drafts ? .drafts : .compose,
                    onAdded: onMemoryAdded,
                    onCollapse: { iconHiddenCard = nil },
                    initialDetent: cardInitialDetent
                )
            }
        }
    }

    /// ボタンからカードを広げる
    private func openCard(_ card: ActiveCard) {
        guard activeCard == nil else { return }
        cardSourceFrame = card.isFromAddButton ? addButtonFrame : accountButtonFrame
        // 一覧シートが中より高い（全画面）ときは、カードも大で開く
        cardInitialDetent = sheetHeight > MemoryMapView.midHeight + 1 ? .large : .medium
        // ガラスが広がり始めると同時に、アイコンだけを素早く消す（その場に取り残されて見えないように）
        withAnimation(.easeOut(duration: 0.1)) { iconHiddenCard = card }
        // 入れ物（fullScreenCover）はアニメーションなしで出し、ボタンからカードへ広がる動きは GlassCardModal 側で行う
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { activeCard = card }
    }

    /// 追加ボタンからカードを開く（ログインしていないときはログインを促す）
    private func openAddCard(_ card: ActiveCard) {
        if account != nil {
            openCard(card)
        } else {
            isLoginRequiredAlertPresented = true
        }
    }

    /// 思い出を追加するボタン（アカウントボタンの左隣）。
    /// 押すと思い出を書くカード、長押しすると「投稿」「下書き」のメニューを出す
    private var addMemoryButton: some View {
        Menu {
            Button("投稿", systemImage: "square.and.pencil") {
                openAddCard(.addMemory)
            }
            Button("下書き", systemImage: "tray.full") {
                openAddCard(.drafts)
            }
        } label: {
            circleIcon("plus")
                .opacity(iconHiddenCard?.isFromAddButton == true ? 0 : 1)
        } primaryAction: {
            openAddCard(.addMemory)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel("思い出を追加")
        // カードの変形の起点にするため、ボタンの画面上の位置を覚えておく
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { newFrame in
            // カードを出している間は更新しない（縮む先がずれないように）
            guard activeCard == nil else { return }
            addButtonFrame = newFrame
        }
    }

    /// 絞り込みボタン（シートを広げたときだけ、アカウントボタンの左隣に出す）。
    /// 押すとボタンからメニューが変形して出てきて、みんなの思い出か自分の思い出かをチェックで選ぶ。
    /// 自分の思い出だけに絞り込んでいる間は、自分の吹き出しと同じアプリの色（青）にする
    private var filterButton: some View {
        Menu {
            Picker("表示する思い出", selection: $showsOnlyMyMemories) {
                Label("みんなの思い出", systemImage: "person.2")
                    .tag(false)
                Label("自分の思い出", systemImage: "person")
                    .tag(true)
            }
            // ログインしていないときは、自分の思い出が無いので選べないようにする
            .disabled(account == nil)
            if account == nil {
                Text("ログインすると、自分の思い出だけを表示できます")
            }
        } label: {
            // 自分の思い出だけ表示している間は、一人の人のアイコンにして、自分の思い出だけだと分かるようにする
            Image(systemName: isShowingOnlyMine ? "person.fill" : "line.3.horizontal.decrease")
                .font(.title3)
                .foregroundStyle(isShowingOnlyMine ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: searchBarHeight, height: searchBarHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel(isShowingOnlyMine ? "絞り込み（自分の思い出だけ表示中）" : "絞り込み")
    }

    /// アカウントボタン
    private var accountButton: some View {
        Button {
            openCard(.account)
        } label: {
            accountButtonIcon
                .opacity(iconHiddenCard == .account ? 0 : 1)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel("アカウント")
        // カードの変形の起点にするため、ボタンの画面上の位置を覚えておく
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { newFrame in
            // カードを出している間は更新しない（縮む先がずれないように）
            guard activeCard == nil else { return }
            accountButtonFrame = newFrame
        }
    }
}

#Preview {
    @Previewable @State var searchText = ""
    @Previewable @State var searchBarHeight: CGFloat = 50
    @Previewable @State var sheetHeight: CGFloat = 0
    // 実際と同じようにシートとして出し、一覧が見える中くらいの高さで表示する
    Color.clear
        .sheet(isPresented: .constant(true)) {
            MemoryListSheet(
                memories: [
                    Memory(id: 1, name: "坂城駅", latitude: 36.4617, longitude: 138.1797),
                    Memory(id: 2, name: "鉄の展示館", latitude: 36.4590, longitude: 138.1830),
                    Memory(id: 3, name: "長野大学", latitude: 36.3692, longitude: 138.2236),
                ],
                searchText: $searchText,
                searchBarHeight: $searchBarHeight,
                sheetHeight: $sheetHeight
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .interactiveDismissDisabled()
        }
}

/// 思い出の絞り込みの設定（地図と一覧で共通に使う）
enum MemoryFilter {
    /// 自分の思い出だけ表示するかの保存先（UserDefaults のキー）
    static let showsOnlyMineKey = "showsOnlyMyMemories"
}
