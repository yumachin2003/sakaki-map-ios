//
//  MemoryDetailSheet.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/03.
//

import SwiftUI
import MapKit

/// === 選んだ思い出の詳細（一覧シートの上に重ねて出すシート）===
struct MemoryDetailSheet: View {
    let memory: Memory
    /// 現在地からのルート（現在地と一緒に表示しているときだけ。取得中・取得できないときは nil）
    let route: MKRoute?
    /// 閉じるボタンが押されたときの処理
    var onClose: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 名前と閉じるボタン（中身をスクロールしても上に残す）
            HStack(alignment: .firstTextBaseline) {
                Text(memory.name)
                    .font(.title2.bold())
                Spacer()
                // 閉じるボタン（一覧シートのアカウントボタンと同じ円形ガラス）
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("閉じる")
            }
            .padding(.horizontal)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        // オフラインで投稿して、まだサーバーへ送れていない思い出
                        if memory.isPending {
                            Label("送信待ち・オンラインになると自動で送信します", systemImage: "icloud.and.arrow.up")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        // 現在地からの所要時間と距離
                        if let route {
                            Label("\(travelTime(of: route))・\(distance(of: route))", systemImage: "car.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal)

                    // 画像（横にスクロールして見る）
                    if !memory.imageURLs.isEmpty {
                        imageStrip(memory.imageURLs)
                    }

                    // 説明
                    if let detail = memory.trimmedDetail {
                        Text(detail)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(.horizontal)
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.top, 20)
        // シートの背景をアプリ標準のデザイン（透明なガラス＋上端だけ透けた不透明な背景）にする
        .glassSheet()
    }

    // MARK: - 画像

    /// 画像の高さ
    private static let imageHeight: CGFloat = 200
    /// 画像が2枚以上のときの1枚の幅（隣の画像が少し見えて、横にスクロールできると分かるようにする）
    private static let imageWidth: CGFloat = 280

    /// 画像を横に並べる（1枚のときは幅いっぱい）
    private func imageStrip(_ urls: [URL]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(urls.enumerated()), id: \.offset) { index, url in
                    memoryImage(url)
                        .frame(height: Self.imageHeight)
                        .containerRelativeFrame(.horizontal) { length, _ in
                            // 1枚のときは見えている幅いっぱい（左右の余白を除く）
                            urls.count == 1 ? max(length - 32, 0) : Self.imageWidth
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityLabel("\(memory.name)の画像 \(index + 1)")
                }
            }
            .scrollTargetLayout()
        }
        // 左右の余白は、ほかの中身と揃える（スクロールするとシートの端まで流れる）
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
    }

    /// 1枚の画像（読み込み中はくるくる、読めないときは画像のアイコン）
    private func memoryImage(_ url: URL) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFill()
            case .failure:
                imagePlaceholder {
                    Image(systemName: "photo")
                        .font(.title)
                        .foregroundStyle(.secondary)
                }
            default:
                imagePlaceholder { ProgressView() }
            }
        }
    }

    /// 画像の代わりに出す灰色の四角
    private func imagePlaceholder<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        Rectangle()
            .fill(Color(.secondarySystemBackground))
            .overlay { content() }
    }

    /// 所要時間（例: 1時間5分）
    private func travelTime(of route: MKRoute) -> String {
        Duration.seconds(route.expectedTravelTime)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    /// 道のりの距離（例: 5.2 km）
    private func distance(of route: MKRoute) -> String {
        Measurement(value: route.distance, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
    }
}

#Preview {
    // 実際と同じようにシートとして出す（ルートは作れないので nil）
    Color.clear
        .sheet(isPresented: .constant(true)) {
            MemoryDetailSheet(
                memory: Memory(
                    id: 1,
                    name: "坂城駅",
                    latitude: 36.4617,
                    longitude: 138.1797,
                    detail: "しなの鉄道の駅。駅前には坂城町の鉄の展示館への案内があります。",
                    imageUrl: ["static/images/DSC_2667.JPG", "static/images/unnamed.jpg"]
                ),
                route: nil
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
}
