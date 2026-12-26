import SwiftUI
import UIKit

struct RecipeShareButton: View {
    let recipe: RecipeSnapshot
    let servings: Int
    @State private var poster: Poster?
    @State private var failed = false

    private struct Poster: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    var body: some View {
        Button {
            let renderer = ImageRenderer(content: RecipePoster(recipe: recipe, servings: servings)
                .environment(\.colorScheme, .light)
                .environment(\.dynamicTypeSize, .medium))
            var height: CGFloat = 0
            renderer.render { size, _ in
                // Use the measured height to bound the bitmap for long ingredient lists.
                height = size.height
            }
            renderer.scale = min(3, 8192 / max(1, height))
            if let image = renderer.uiImage {
                poster = Poster(image: image)
            } else {
                failed = true
            }
        } label: {
            Label("分享菜谱简图", systemImage: "square.and.arrow.up")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundStyle(Color.appAccent)
                .background(Color.appAccentSoft, in: RoundedRectangle(cornerRadius: 12))
        }
        .sheet(item: $poster) { item in
            PosterShareSheet(image: item.image)
        }
        .alert("简图生成失败", isPresented: $failed) {
            Button("确定", role: .cancel) {}
        }
    }
}

private struct PosterShareSheet: UIViewControllerRepresentable {
    let image: UIImage

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct RecipePoster: View {
    let recipe: RecipeSnapshot
    let servings: Int
    private let ink = Color(red: 0.10, green: 0.25, blue: 0.21)
    private let paper = Color(red: 0.99, green: 0.98, blue: 0.94)
    private let gold = Color(red: 1, green: 0.78, blue: 0.46)

    var body: some View {
        let nutrition = recipe.perServingNutrition.scaled(by: Double(servings))
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Image(systemName: "leaf.fill")
                    Text("食材清单").tracking(2)
                    Spacer()
                    Text("\(servings) 人份")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(gold)
                Text(recipe.title)
                    .font(.system(size: 29, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("\(Int(nutrition.kcal.rounded()))")
                        .font(.system(size: 38, weight: .heavy, design: .rounded))
                        .foregroundStyle(gold)
                    Text("kcal 总热量").font(.system(size: 13))
                }
                Rectangle().fill(paper.opacity(0.25)).frame(height: 1)
                HStack(spacing: 8) {
                    metric("蛋白质", nutrition.proteinG)
                    metric("碳水", nutrition.carbsG)
                    metric("脂肪", nutrition.fatG)
                }
            }
            .foregroundStyle(paper)
            .padding(24)
            .background(ink)

            VStack(alignment: .leading, spacing: 22) {
                section("食材", recipe.ingredients.filter { !$0.isPantrySeasoning })
                section("配料与调味", recipe.ingredients.filter { $0.isPantrySeasoning })
                if recipe.ingredients.isEmpty {
                    Text("暂无食材记录").font(.system(size: 15))
                }
            }
            .foregroundStyle(ink)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(gold).frame(height: 6)
        }
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
        .background(paper)
    }

    private func metric(_ label: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 12)).opacity(0.8)
            Text("\(value, specifier: "%.1f") g").font(.system(size: 18, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [RecipeIngredient]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Circle().fill(gold).frame(width: 10, height: 10)
                    Text(title).font(.system(size: 17, weight: .bold))
                }.padding(.bottom, 6)
                ForEach(rows.indices, id: \.self) { index in
                    let row = rows[index]
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(row.name + (row.isOptional ? " · 可选" : ""))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text(row.amount <= 0 ? "适量" : row.formattedAmount(scale: Double(servings) / Double(max(1, recipe.baseServings))))
                            .fontWeight(.semibold).monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 112, alignment: .trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 15))
                    .padding(.vertical, 10)
                    Rectangle().fill(ink.opacity(0.13)).frame(height: 1)
                }
            }
        }
    }
}
