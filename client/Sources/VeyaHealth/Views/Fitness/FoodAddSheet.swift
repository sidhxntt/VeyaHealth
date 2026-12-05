import PhotosUI
import SwiftData
import SwiftUI
import VisionKit

/// Adding food: search the food list (everyday picks and Indian dishes first), favourites and
/// recent foods, a barcode, a photo of the plate, or quick calories. Picking a food asks how
/// much, in its usual portions or grams. See DESIGN.md › My Fitness › Adding food.
struct FoodAddSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let day: Date

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \FoodEntry.day) private var foods: [FoodEntry]
    @Query(sort: \FoodRecipe.createdAt, order: .reverse) private var recipes: [FoodRecipe]
    @AppStorage(FoodFavourites.key) private var favouritesJSON = "[]"

    @State private var meal: MealSlot
    @State private var step: Step = .browse
    @State private var query = ""
    @State private var results: [FoodItem] = []
    @State private var searching = false
    @FocusState private var searchFocused: Bool

    enum Step: Hashable {
        case browse, portion(FoodItem), barcode, photo, quick, recipes, newRecipe
    }

    init(meal: MealSlot, day: Date) {
        self.day = day
        _meal = State(initialValue: meal)
    }

    /// The everyday foods shown before a search.
    private static let popular = ["dish:roti", "pick:rice-white-cooked", "dish:dal-tadka", "pick:curd-dahi", "pick:egg-boiled", "dish:chai",
                                  "pick:milk-toned-2", "pick:banana", "dish:idli", "dish:poha", "pick:chicken-breast-cooked", "pick:paneer-estimate"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.top, 24)
                .padding(.horizontal, 24)
            Group {
                switch step {
                case .browse: browse
                case let .portion(item): FoodPortionView(item: item, meal: meal, day: day, favourites: $favouritesJSON) { dismiss() }
                case .barcode: BarcodeStep { item in withAnimation(.snappy) { step = .portion(item) } }.padding(.horizontal, 24)
                case .photo: MealPhotoStep(meal: meal, day: day) { dismiss() }
                case .quick: QuickAddStep(meal: meal, day: day) { dismiss() }
                case .recipes: recipeList
                case .newRecipe: RecipeBuilder { item in withAnimation(.snappy) { step = .portion(item) } }
                }
            }
            .padding(.top, 14)
            // The lists scroll edge to edge with the margin inside them, so cards' and buttons' shadows
            // aren't cut off at the sides.
            .contentMargins(.horizontal, 24, for: .scrollContent)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .adaptiveGround()
        .onAppear { FoodDatabase.warmUp() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if step != .browse {
                    Button {
                        withAnimation(.snappy) { step = .browse }
                    } label: {
                        Image(systemName: "arrow.left")
                            .font(Typography.button)
                            .frame(width: 44, height: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to search")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow("Add food", color: photoTheme?.tone ?? FitnessStyle.deep)
                    Text(title)
                        .font(Typography.cardTitle)
                }
                Spacer()
            }
            SubTabs(selection: $meal, tabs: MealSlot.allCases.map { SubTab(value: $0, title: $0.title) })
        }
    }

    private var title: String {
        switch step {
        case .browse: "What did you have?"
        case .portion: "How much?"
        case .barcode: "Scan a barcode"
        case .photo: "Snap your plate"
        case .quick: "Quick add"
        case .recipes: "My recipes"
        case .newRecipe: "New recipe"
        }
    }

    // MARK: Browse

    private var browse: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                TextField("Search: dal, roti, banana…", text: $query)
                    .font(Typography.subtext)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($searchFocused)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle((photoTheme?.soft ?? Theme.subtle)) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .adaptiveGlass(radius: 18, shadow: false)
            .padding(.horizontal, 24)

            HStack(spacing: 8) {
                mode("barcode.viewfinder", "Barcode") { step = .barcode }
                mode("camera.fill", "Photo") { step = .photo }
                mode("frying.pan.fill", "My recipe") { step = recipes.isEmpty ? .newRecipe : .recipes }
                mode("plus.forwardslash.minus", "Quick add") { step = .quick }
            }
            .padding(.horizontal, 24)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        suggestions
                    } else if results.isEmpty && matchingRecipes.isEmpty {
                        Text(searching ? "Searching…" : "Nothing found for \"\(query)\". Try another name, or use Quick add.")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .padding(.top, 12)
                    } else {
                        ForEach(matchingRecipes) { row($0) }
                        ForEach(results) { item in
                            row(item)
                        }
                    }
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .task(id: query) {
            let text = query.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { results = []; return }
            searching = true
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) { FoodDatabase.search(text) }.value
            guard !Task.isCancelled else { return }
            results = found
            searching = false
        }
    }

    private func mode(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button {
            searchFocused = false
            withAnimation(.snappy) { action() }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(Typography.button)
                Text(label)
                    .font(Typography.caption)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .adaptiveGlass(radius: 18, shadow: false)
        }
        .buttonStyle(CardButtonStyle())
    }

    @ViewBuilder
    private var suggestions: some View {
        let favourites = FoodFavourites.decode(favouritesJSON).compactMap { FoodDatabase.item($0) }
        let recent = FitnessSummary(foods: foods.map(\.snapshot), weights: []).recentFoods.prefix(12)
        if !recipes.isEmpty {
            section("My recipes")
            ForEach(recipes.prefix(5).map(\.item)) { row($0) }
        }
        if !favourites.isEmpty {
            section("Favourites")
            ForEach(favourites) { row($0) }
        }
        if !recent.isEmpty {
            section("Recent")
            ForEach(Array(recent)) { food in
                Button {
                    if let item = FoodDatabase.item(food.foodID) {
                        withAnimation(.snappy) { step = .portion(item) }
                    } else {
                        FoodLog.again(food, meal: meal, on: day, in: context)
                        Toasts.shared.info("Added to \(meal.title.lowercased())", food.name)
                        dismiss()
                    }
                } label: {
                    line(food.name, detail: [food.portion, "\(FoodText.kcal(food.nutrients.calories)) kcal"].filter { !$0.isEmpty }.joined(separator: " · "))
                }
                .buttonStyle(.plain)
            }
        }
        section("Everyday foods")
        ForEach(Self.popular.compactMap { FoodDatabase.item($0) }) { row($0) }
    }

    /// Your own recipes whose names have the search's words.
    private var matchingRecipes: [FoodItem] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        return recipes.filter { recipe in words.allSatisfy { recipe.name.lowercased().contains($0) } }.map(\.item)
    }

    private var recipeList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.snappy) { step = .newRecipe }
                } label: {
                    Label("New recipe", systemImage: "plus")
                        .font(Typography.subtext)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .adaptiveGlass(radius: 18, shadow: false)
                }
                .buttonStyle(CardButtonStyle())
                .padding(.bottom, 8)
                ForEach(recipes) { recipe in
                    row(recipe.item)
                        .contextMenu {
                            Button("Delete recipe", systemImage: "trash", role: .destructive) {
                                withAnimation(.snappy) {
                                    context.delete(recipe)
                                    try? context.save()
                                }
                            }
                        }
                }
                Text("Long-press a recipe to delete it. Your logs of it stay.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .padding(.top, 12)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }

    private func section(_ title: String) -> some View {
        Eyebrow(title, color: photoTheme?.tone ?? FitnessStyle.deep)
            .padding(.top, 16)
            .padding(.bottom, 4)
    }

    private func row(_ item: FoodItem) -> some View {
        Button {
            searchFocused = false
            withAnimation(.snappy) { step = .portion(item) }
        } label: {
            let serving = item.defaultServing
            line(item.name, detail: "\(serving.label) · \(FoodText.kcal(item.nutrients(grams: serving.grams).calories)) kcal" + (item.origin == .recipe ? " · recipe estimate" : ""))
        }
        .buttonStyle(.plain)
    }

    private func line(_ name: String, detail: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(Typography.subtext)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            Spacer(minLength: 8)
            Image(systemName: "plus.circle.fill")
                .font(Typography.button)
                .foregroundStyle(photoTheme == nil ? FitnessStyle.accent : FitnessStyle.light)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

// MARK: - Portion

/// How much of a food: its usual portions or grams, how many, and what that adds up to.
struct FoodPortionView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let item: FoodItem
    let meal: MealSlot
    let day: Date
    @Binding var favourites: String
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var serving: Int = 0
    @State private var count: Double = 1
    @State private var gramsText = "100"
    /// The dish's cooking fat: 0 none, 0.5 less, 1 as the recipe, 1.5 more.
    @State private var oil: Double = 1

    /// The usual portions, then "grams" last.
    private var choices: [FoodItem.Serving] { item.servings }
    private var usesGrams: Bool { serving >= choices.count }

    private var grams: Double {
        if usesGrams { return max(0, Double(gramsText.replacingOccurrences(of: ",", with: ".")) ?? 0) }
        return choices[serving].grams * count
    }

    private var portionText: String {
        let oilText = oil == 1 ? "" : oil == 0 ? " · no oil" : oil < 1 ? " · less oil" : " · more oil"
        if usesGrams { return "\(FoodText.grams(grams)) g" + oilText }
        let label = choices[serving].label
        return (count == 1 ? label : "\(count.formatted(.number.precision(.fractionLength(0...1)))) × \(label)") + oilText
    }

    var body: some View {
        let n = item.nutrients(grams: grams, oil: oil)
        let isFavourite = FoodFavourites.decode(favourites).contains(item.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name)
                            .font(Typography.button)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(item.origin.credit)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    Spacer()
                    if !item.id.hasPrefix("off:") && !item.id.hasPrefix("mine:") {
                        Button {
                            var list = FoodFavourites.decode(favourites)
                            if isFavourite { list.removeAll { $0 == item.id } } else { list.insert(item.id, at: 0) }
                            favourites = FoodFavourites.encode(list)
                        } label: {
                            Image(systemName: isFavourite ? "star.fill" : "star")
                                .font(Typography.button)
                                .foregroundStyle(isFavourite ? Theme.Metric.yellow : (photoTheme?.soft ?? Theme.subtle))
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isFavourite ? "Remove from favourites" : "Add to favourites")
                    }
                }

                FlowLayout(spacing: 8) {
                    ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                        pill(choice.label, on: serving == index) { serving = index }
                    }
                    pill("Grams", on: usesGrams) {
                        gramsText = FoodText.grams(choices.isEmpty ? 100 : choices[min(serving, choices.count - 1)].grams * count)
                        serving = choices.count
                    }
                }

                if usesGrams {
                    HStack {
                        TextField("Grams", text: $gramsText)
                            .keyboardType(.decimalPad)
                            .font(Typography.button)
                        Text("g")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    .padding(16)
                    .adaptiveGlass(radius: 20, shadow: false)
                } else {
                    HStack {
                        Text("How many")
                            .font(Typography.subtext)
                        Spacer()
                        Stepper(value: $count, in: 0.5...20, step: 0.5) {
                            Text(count.formatted(.number.precision(.fractionLength(0...1))))
                                .font(Typography.button)
                                .monospacedDigit()
                        }
                        .fixedSize()
                    }
                    .padding(16)
                    .adaptiveGlass(radius: 20, shadow: false)
                }

                if item.addedFat100 > 0 {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Oil and ghee")
                                .font(Typography.subtext)
                            Spacer()
                            Text("\(FoodText.grams(item.addedFat100 * grams / 100 * oil)) g in this")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        HStack(spacing: 8) {
                            ForEach([(0.0, "None"), (0.5, "Less"), (1.0, "Usual"), (1.5, "More")], id: \.0) { level, title in
                                pill(title, on: oil == level) { oil = level }
                            }
                        }
                        Text("Cooking fat is the biggest difference between kitchens. Usual is a standard home recipe.")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .adaptiveGlass(radius: 20, shadow: false)
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(FoodText.kcal(n.calories))
                            .font(Typography.numeral(40))
                            .contentTransition(.numericText())
                        Text("kcal")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        Spacer()
                        Text("\(FoodText.grams(grams)) g")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    HStack(spacing: 14) {
                        macro("Protein", n.protein, FitnessStyle.protein)
                        macro("Carbs", n.carbs, FitnessStyle.carbs)
                        macro("Fat", n.fat, FitnessStyle.fat)
                    }
                    Text("Fibre \(FoodText.grams(n.fibre)) g · sugar \(FoodText.grams(n.sugar)) g · sodium \(Int(n.sodium)) mg · saturated fat \(FoodText.grams(n.satFat)) g")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .adaptiveGlass(radius: 24)
                .animation(.snappy, value: grams)

                if let problem = FitnessLimits.problem(grams: grams) {
                    Text(problem)
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Metric.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                AsyncButton(label: "Add to \(meal.title.lowercased())", leadingSymbol: "plus", tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false) {
                    guard grams > 0, FitnessLimits.problem(grams: grams) == nil else { return }
                    let source: FoodSource = item.origin == .openFoodFacts ? .barcode : item.origin == .photo ? .photo : .database
                    FoodLog.add(FoodEntry(day: day, meal: meal, name: item.name, foodID: item.id, grams: grams, portion: portionText, nutrients: n, source: source), in: context)
                    Toasts.shared.info("Added to \(meal.title.lowercased())", "\(item.name), \(FoodText.kcal(n.calories)) kcal")
                    onDone()
                }
                .disabled(grams <= 0 || FitnessLimits.problem(grams: grams) != nil)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private func pill(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Text(title)
                .font(Typography.caption)
                .foregroundStyle(on ? (photoTheme?.deep ?? .white) : (photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(on ? (photoTheme?.cream ?? Theme.ink) : (photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func macro(_ title: String, _ value: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(FoodText.grams(value)) g")
                .font(Typography.subtext)
                .monospacedDigit()
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(title)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Barcode

/// A packaged food by its barcode: the camera (on iPhones that can), or typed in.
private struct BarcodeStep: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let onFound: (FoodItem) -> Void

    @State private var code = ""
    @State private var looking = false
    @State private var problem: String?

    private var canScan: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if canScan {
                BarcodeScanner { found in
                    guard !looking else { return }
                    code = found
                    lookUp()
                }
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .accessibilityLabel("Camera: point it at the barcode")
            }
            Text(canScan ? "Point the camera at the barcode, or type the number." : "Type the number under the barcode.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            HStack(spacing: 10) {
                TextField("8901234567890", text: $code)
                    .keyboardType(.numberPad)
                    .font(Typography.button)
                    .padding(14)
                    .adaptiveGlass(radius: 18, shadow: false)
                AsyncButton(label: looking ? "Looking…" : "Find", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false, compact: true) {
                    lookUp()
                }
                .disabled(code.filter(\.isNumber).count < 8 || looking)
            }
            if let problem {
                Text(problem)
                    .font(Typography.caption)
                    .foregroundStyle(Theme.Metric.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Looked up on Open Food Facts, the open database of packaged foods. Only the barcode is sent.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func lookUp() {
        let number = code.filter(\.isNumber)
        guard number.count >= 8 else {
            problem = "A barcode has 8 to 13 digits. Check the number, or scan it again."
            return
        }
        looking = true
        problem = nil
        Task { @MainActor in
            let result = await OpenFoodFacts.lookup(barcode: number)
            looking = false
            switch result {
            case let .found(item): onFound(item)
            case let .problem(reason): problem = reason
            }
        }
    }
}

/// VisionKit's live barcode scanner.
private struct BarcodeScanner: UIViewControllerRepresentable {
    let onFound: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onFound: (String) -> Void
        private var last = ""

        init(onFound: @escaping (String) -> Void) {
            self.onFound = onFound
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case let .barcode(barcode) = item, let value = barcode.payloadStringValue, value != last {
                    last = value
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    onFound(value)
                    return
                }
            }
        }
    }
}

// MARK: - Photo

/// A photo of the plate: read on the iPhone, or by Veya Health's server for mixed plates; each food
/// shown with its portion to check before it's logged.
private struct MealPhotoStep: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let meal: MealSlot
    let day: Date
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var pick: PhotosPickerItem?
    @State private var camera = false
    @State private var image: UIImage?
    @State private var reading = false
    @State private var result: MealPhotoReader.Reading?
    @State private var items: [MealGuess] = []

    private var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 200)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .accessibilityLabel("Your meal photo")
                }
                HStack(spacing: 8) {
                    if hasCamera {
                        Button { camera = true } label: {
                            Label("Take a photo", systemImage: "camera.fill")
                                .font(Typography.subtext)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .adaptiveGlass(radius: 18, shadow: false)
                        }
                        .buttonStyle(CardButtonStyle())
                    }
                    PhotosPicker(selection: $pick, matching: .images) {
                        Label("Choose a photo", systemImage: "photo.on.rectangle")
                            .font(Typography.subtext)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.6)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))

                if reading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Reading your plate…")
                            .font(Typography.subtext)
                    }
                    .padding(.top, 4)
                } else if let result {
                    Text(result.note)
                        .font(Typography.caption)
                        .foregroundStyle(result.items.isEmpty ? Theme.Metric.orange : (photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }

                ForEach($items) { $item in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Food", text: $item.name)
                                .font(Typography.subtext)
                            Button {
                                withAnimation(.snappy) { items.removeAll { $0.id == item.id } }
                            } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(item.name)")
                        }
                        HStack {
                            Stepper(value: $item.grams, in: 5...1500, step: 10) {
                                Text("\(Int(item.grams)) g")
                                    .font(Typography.subtext)
                                    .monospacedDigit()
                            }
                        }
                        Text("\(FoodText.kcal(item.nutrients.calories)) kcal · \(FoodText.grams(item.nutrients.protein)) g protein · \(FoodText.grams(item.nutrients.carbs)) g carbs · \(FoodText.grams(item.nutrients.fat)) g fat")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    .padding(14)
                    .adaptiveGlass(radius: 20, shadow: false)
                }

                if !items.isEmpty {
                    let total = items.reduce(Nutrients.zero) { $0 + $1.nutrients }
                    AsyncButton(label: "Log \(items.count) food\(items.count == 1 ? "" : "s") · \(FoodText.kcal(total.calories)) kcal", leadingSymbol: "checkmark", tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false) {
                        for item in items {
                            FoodLog.add(FoodEntry(day: day, meal: meal, name: item.name, foodID: item.foodID, grams: item.grams, portion: "\(Int(item.grams)) g",
                                                  nutrients: item.nutrients, source: .photo), in: context)
                        }
                        Toasts.shared.info("Added to \(meal.title.lowercased())", "\(items.count) food\(items.count == 1 ? "" : "s") from your photo")
                        onDone()
                    }
                }

                Text("Your photo is read on your iPhone first. If it needs more (a mixed plate, a dish it doesn't know), it's sent to Veya Health's server to be read and isn't kept there. Portions from a photo are estimates.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .fullScreenCover(isPresented: $camera) {
            CameraCapture { taken in
                camera = false
                if let taken { read(taken) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pick) { _, new in
            guard let new else { return }
            Task { @MainActor in
                if let data = try? await new.loadTransferable(type: Data.self), let picked = UIImage(data: data) {
                    read(picked)
                }
            }
        }
    }

    private func read(_ picked: UIImage) {
        image = picked
        reading = true
        result = nil
        items = []
        Task { @MainActor in
            let reading = await MealPhotoReader.read(picked)
            self.reading = false
            result = reading
            withAnimation(.snappy) { items = reading.items }
        }
    }
}

/// The camera, for a photo of the plate.
private struct CameraCapture: UIViewControllerRepresentable {
    let onImage: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage) }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: (UIImage?) -> Void

        init(onImage: @escaping (UIImage?) -> Void) {
            self.onImage = onImage
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onImage(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onImage(nil)
        }
    }
}

// MARK: - Quick add

/// Calories (and macros, if known) typed in: a restaurant meal, a label's numbers.
private struct QuickAddStep: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let meal: MealSlot
    let day: Date
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var calories = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""

    private func number(_ text: String) -> Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                field("What was it? (optional)", text: $name, keyboard: .default)
                field("Calories (kcal)", text: $calories, keyboard: .numberPad)
                HStack(spacing: 8) {
                    field("Protein g", text: $protein, keyboard: .decimalPad)
                    field("Carbs g", text: $carbs, keyboard: .decimalPad)
                    field("Fat g", text: $fat, keyboard: .decimalPad)
                }
                if let problem = FitnessLimits.problem(quickCalories: number(calories), macros: [number(protein), number(carbs), number(fat)]) {
                    Text(problem)
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Metric.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                AsyncButton(label: "Add to \(meal.title.lowercased())", leadingSymbol: "plus", tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false) {
                    let kcal = number(calories)
                    guard kcal > 0, FitnessLimits.problem(quickCalories: kcal, macros: [number(protein), number(carbs), number(fat)]) == nil else { return }
                    let n = Nutrients(calories: kcal, protein: number(protein), carbs: number(carbs), fat: number(fat))
                    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    FoodLog.add(FoodEntry(day: day, meal: meal, name: title.isEmpty ? "Quick add" : title, nutrients: n, source: .quick), in: context)
                    Toasts.shared.info("Added to \(meal.title.lowercased())", "\(Int(kcal)) kcal")
                    onDone()
                }
                .disabled(number(calories) <= 0 || FitnessLimits.problem(quickCalories: number(calories), macros: [number(protein), number(carbs), number(fat)]) != nil)
                .padding(.top, 6)
            }
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func field(_ title: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        TextField(title, text: text)
            .keyboardType(keyboard)
            .font(Typography.subtext)
            .padding(14)
            .adaptiveGlass(radius: 18, shadow: false)
    }
}
