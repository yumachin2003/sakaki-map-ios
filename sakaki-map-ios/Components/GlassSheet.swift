//
//  GlassSheet.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/15.
//

import SwiftUI

// MARK: - 使い方

/// === このアプリのシートの標準デザイン（透明なガラス＋上端だけ透けた不透明な背景） ===
/// シートの中身に `.glassSheet()` を付けるだけで、このデザインになる。
///
/// ```swift
/// .sheet(isPresented: $isPresented) {
///     SomeSheetContent()
///         .glassSheet()
///         .presentationDetents([.medium, .large])
/// }
/// ```
///
/// ※ 標準シートは .large（全画面）のとき iOS が下に不透明な層を敷くため、そこではガラスがグレーになる
extension View {
    /// シートの背景を、このアプリの標準デザインにする
    /// - Parameters:
    ///   - fadeOpacity: 不透明な背景をどれだけ見せるか（0 で全面ガラス、1 で上端だけガラス）
    ///   - fadeHeight: 上端からどこまでをガラスとして見せるか（ここから下は完全に不透明）
    func glassSheet(fadeOpacity: CGFloat = 1, fadeHeight: CGFloat = 140) -> some View {
        self
            .background {
                GlassSheetBackground(fadeOpacity: fadeOpacity, fadeHeight: fadeHeight)
            }
            // 標準の背景を消して、上の background を見せる
            .presentationBackground(.clear)
    }
}

// MARK: - 背景

/// シート全体を Siri のような、縁で光が屈折する透明なガラスにし、
/// その上に上端だけグラデーションで透けた不透明な背景を重ねる。
/// 形は ConcentricRectangle にして、シートの角丸（高さによって変わる）に自動で合わせる
struct GlassSheetBackground: View {
    /// 不透明な背景をどれだけ見せるか（0 で全面ガラス、1 で上端だけガラス）
    var fadeOpacity: CGFloat = 1
    /// 上端からどこまでをガラスとして見せるか（ここから下は完全に不透明）
    var fadeHeight: CGFloat = 140

    var body: some View {
        ZStack {
            // 下の層：縁で光が屈折する透明なガラス
            Color.clear
                .glassEffect(.clear, in: ConcentricRectangle())

            // 上の層：上端だけ透けた不透明な背景。
            // ガラスの縁いっぱいまで広げて、下の方の縁の反射（白い光）を隠す（上端は透けているので反射が残る）
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [
                        Color(.systemBackground).opacity(0),
                        Color(.systemBackground),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: fadeHeight)

                Color(.systemBackground)
            }
            .clipShape(ConcentricRectangle())
            .opacity(fadeOpacity)
            // シートの高さに合わせて fadeOpacity を変えたとき、背景だけを滑らかに切り替える
            .animation(.easeOut(duration: 0.15), value: fadeOpacity)
        }
        .ignoresSafeArea()
    }
}

#Preview {
    ZStack {
        // ガラスの見え方を確認するため、後ろに色を敷く
        LinearGradient(colors: [.teal, .green], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
    .sheet(isPresented: .constant(true)) {
        Text("シートの中身")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassSheet()
            .presentationDetents([.medium, .large])
    }
}
