import SwiftData
import SwiftUI

/// My recipe: a dish from your own kitchen. Add each ingredient as it goes into the pot (from the
/// food list, in grams), weigh the pot once it's cooked, say how many servings it makes, and it's
/// saved to log from again and again. See DESIGN.md › My Fitness › My recipes.
struct RecipeBuilder: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// Saved: the recipe as a food, to say how much of it was eaten.
    let onSaved: (FoodItem) -> Void

    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var ingredients: [RecipeIngredient] = []
    @State private var cookedText = ""
    @State private var servings = 4
    @State private var query = ""
    @State private var results: [FoodItem] = []
    @State private var picking: FoodItem?
    @State private var pickGrams = ""
    @FocusState private var searchFocused: Bool

    private var total: Nutrients { ingredients.reduce(.zero) { $0 + $1.nutrients } }
    private var rawGrams: Double { ingredients.reduce(0) { $0 + $1.grams } }
    /// The cooked weight typed in; anything past 30 kg is a typo and reads as not given.
    private var cooked: Double {
        let value = Double(cookedText.replacingOccurrences(of: ",", with: ".")) ?? 0
        return FitnessLimits.potGrams.contains(value) ? value : 0
    }
    private var pot: Double { cooked > 0 ? cooked : rawGrams }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TextField("Name it: Mum's rajma, Sunday dal…", text: $name)
                    .font(Typography.subtext)
                    .padding(14)
                    .adaptiveGlass(radius: 18, shadow: false)

                Eyebrow("What goes in", color: photoTheme?.tone ?? FitnessStyle.deep)
                if ingredients.isEmpty {
                    Text("Add each ingredient raw, as it goes into the pot: dal, rice, vegetables, and the oil or ghee too.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 0) {
                        ForEach(ingredients) { ingredient in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ingredient.name)
                                        .font(Typography.subtext)
                                        .lineLimit(2)
                                    Text("\(FoodText.grams(ingredient.grams)) g · \(FoodText.kcal(ingredient.nutrients.calories)) kcal")
                                        .font(Typography.caption)
                                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                }
                                Spacer()
                                Button {
                                    withAnimation(.snappy) { ingredients.removeAll { $0.id == ingredient.id } }
                                } label: {
                                    Image(systemName: "minus.circle.fill").foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(ingredient.name)")
                            }
                            .padding(.vertical, 10)
                            Divider().opacity(0.5)
                        }
                    }
                    .padding(.horizontal, 14)
                    .adaptiveGlass(radius: 20, shadow: false)
                }

                addIngredient

                Eyebrow("Once it's cooked", color: photoTheme?.tone ?? FitnessStyle.deep)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TextField("Weight of the cooked dish", text: $cookedText)
                            .keyboardType(.decimalPad)
                            .font(Typography.subtext)
                        Text("g")
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    Text("Weigh the pot with the food, then take off the empty pot's weight. Cooking adds or loses water, so this is what makes a katori of it accurate. Leave it empty to use the ingredients' \(FoodText.grams(rawGrams)) g.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                    Divider().opacity(0.5)
                    Stepper(value: $servings, in: 1...30) {
                        Text("Makes \(servings) serving\(servings == 1 ? "" : "s")")
                            .font(Typography.subtext)
                    }
                }
                .padding(14)
                .adaptiveGlass(radius: 20, shadow: false)

                if !ingredients.isEmpty {
                    let serving = total.scaled(1 / Double(servings))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("1 serving: \(FoodText.kcal(serving.calories)) kcal · \(FoodText.grams(serving.protein)) g protein · \(FoodText.grams(serving.carbs)) g carbs · \(FoodText.grams(serving.fat)) g fat")
                            .font(Typography.subtext)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(FoodText.grams(pot / Double(servings))) g each · per 100 g: \(FoodText.kcal(total.calories * 100 / max(pot, 1))) kcal")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    .padding(14)
                    .adaptiveGlass(radius: 20)
                }

                AsyncButton(label: "Save recipe", leadingSymbol: "checkmark", tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false) {
                    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty, !ingredients.isEmpty else { return }
                    let recipe = FoodRecipe(name: title, ingredients: ingredients, cookedGrams: cooked, servings: servings)
                    context.insert(recipe)
                    try? context.save()
                    Toasts.shared.info("Recipe saved", "Log \(title) any time from My recipes")
                    onSaved(recipe.item)
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || ingredients.isEmpty)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .task(id: query) {
            let text = query.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { results = []; return }
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) { FoodDatabase.search(text, limit: 12) }.value
            guard !Task.isCancelled else { return }
            results = found
        }
    }

    /// Search the food list, pick one, say how many grams.
    @ViewBuilder
    private var addIngredient: some View {
        if let picking {
            VStack(alignment: .leading, spacing: 10) {
                Text(picking.name)
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    TextField("Grams", text: $pickGrams)
                        .keyboardType(.decimalPad)
                        .font(Typography.button)
                    Text("g")
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    Spacer()
                    Button("Cancel") { self.picking = nil }
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    Button("Add") {
                        let grams = Double(pickGrams.replacingOccurrences(of: ",", with: ".")) ?? 0
                        // Up to 10 kg of one ingredient: past that it's a typo.
                        guard FitnessLimits.ingredientGrams.contains(grams) else { return }
                        withAnimation(.snappy) {
                            ingredients.append(RecipeIngredient(name: picking.name, foodID: picking.id, grams: grams, per100: picking.per100))
                            self.picking = nil
                            query = ""
                        }
                    }
                    .font(Typography.subtext)
                    .foregroundStyle(photoTheme == nil ? FitnessStyle.deep : FitnessStyle.light)
                }
                Text("Raw weight, as it goes in. A tablespoon of oil or ghee is about 14 g.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            .padding(14)
            .adaptiveGlass(radius: 20, shadow: false)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "plus.magnifyingglass")
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    TextField("Add an ingredient: toor dal, ghee, onion…", text: $query)
                        .font(Typography.subtext)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($searchFocused)
                }
                .padding(14)
                ForEach(results) { item in
                    Button {
                        searchFocused = false
                        pickGrams = ""
                        withAnimation(.snappy) { picking = item }
                    } label: {
                        HStack {
                            Text(item.name)
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                .multilineTextAlignment(.leading)
                            Spacer()
                            Text("\(FoodText.kcal(item.per100.calories)) kcal/100 g")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .adaptiveGlass(radius: 20, shadow: false)
        }
    }
}
