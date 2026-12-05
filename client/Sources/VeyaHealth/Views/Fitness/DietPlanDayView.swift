import SwiftData
import SwiftUI

// Construct Design · mise, made Veya Health's as Today's plan. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=mise
//
// The design's cooking mode becomes the plan's day, one meal at a time, made to be read at a glance: the plan's
// plate at the top in its room (still steaming), then the meal you're on set big and heavy, its ring and the
// foods it needs. The ring is the meal's calories: it fills as the foods are ticked (each tick logs that food to
// the food diary, with its real nutrients; untick takes it out again), and tapping it logs the rest. Press and
// hold a food to swap it for another the diet allows. Back and Next walk the day; the meal slides in.
//
// Veya Health's version: the app's background, type and ink instead of the design's saffron field and Archivo,
// the plan's colour for the ring, the app's back arrow. Reduced motion: no steam, meals swap without sliding.
// See DESIGN.md › My Fitness › Diet plans.

struct DietPlanDayView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var onChangePlan: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage(DietSettings.key) private var planJSON = ""
    @AppStorage(DietDayState.key) private var dayJSON = ""
    @Query private var foods: [FoodEntry]

    @State private var step = 0
    @State private var forward = true
    @State private var opened = false
    @State private var completed = 0
    @State private var removing = false

    var body: some View {
        Group {
            if let settings = DietSettings.load(planJSON) {
                let state = DietDayState.load(dayJSON)
                let meals = DietPlanner.day(settings, swaps: state.swaps)
                let live = Set(foods.map(\.syncID))
                content(settings, meals: meals, state: state, live: live)
                    .onAppear { openAt(meals, state: state, live: live) }
            } else {
                empty
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: The screen

    private func content(_ settings: DietSettings, meals: [PlannedMeal], state: DietDayState, live: Set<String>) -> some View {
        let i = min(step, meals.count - 1)
        let meal = meals[i]
        let logged = { (item: PlannedItem) in state.logged[item.id].map(live.contains) ?? false }
        let day = meals.reduce(Nutrients.zero) { $0 + $1.total }
        return VStack(spacing: 0) {
            top(settings, day: day)

            VStack(alignment: .leading, spacing: 0) {
                progress(meals, current: i, logged: logged)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Meal \(i + 1)").foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Text("of \(meals.count) · \(meal.meal.title)")
                    Spacer()
                    Text(meal.time).monospacedDigit()
                }
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .padding(.top, 14)

                Text(meal.sentence)
                    .font(Typography.cardTitle)
                    .lineLimit(3)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                    .padding(.top, 8)
                    .id(meal.meal)
                    .transition(slide)
                    .accessibilityAddTraits(.isHeader)
                    .gesture(swipe(meals.count))

                HStack(alignment: .top, spacing: 18) {
                    ring(meal, kind: settings.kind, logged: logged)
                    items(meal, logged: logged)
                }
                .padding(.top, 14)
                .id("work-\(meal.meal.rawValue)")
                .transition(slide)

                Text("\(Int(day.calories.rounded()).formatted()) kcal · \(Int(day.protein.rounded())) g protein today · hold a food to swap it")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)

                Spacer(minLength: 12)
                nav(meals, current: i)
                    .padding(.bottom, 8)
            }
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 16)
        }
        .adaptiveGround()
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .sensoryFeedback(.success, trigger: completed)
    }

    private var slide: AnyTransition {
        reduced ? .opacity : .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity)
    }

    /// The plan's plate in its room, with the header over it.
    private func top(_ settings: DietSettings, day: Nutrients) -> some View {
        ZStack(alignment: .top) {
            // 5 Dec: 32pt lower, so there is clear space between the plan pill and the plate (it sat right under the pill).
            DietPlateStage(kind: settings.kind, live: !reduced, grow: 1, width: 196)
                .padding(.top, 68)
            HStack(spacing: 10) {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(settings.kind.title)
                    Text("· \(settings.calories.formatted()) kcal").opacity(0.8)
                }
                .font(Typography.subtext)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.2)), in: Capsule())
                .overlay(Capsule().strokeBorder((photoTheme?.cream ?? .white).opacity(photoTheme == nil ? 0.3 : 0.16), lineWidth: 0.5))
                Spacer(minLength: 0)
                Menu {
                    Button("Change plan", systemImage: "arrow.left.arrow.right", action: onChangePlan)
                    Button("Remove plan", systemImage: "trash", role: .destructive) { removing = true }
                } label: {
                    Image(systemName: "menucard")
                        .font(Typography.button)
                        .frame(width: 44, height: 44)
                        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.2)), in: Circle())
                        .overlay(Circle().strokeBorder((photoTheme?.cream ?? .white).opacity(photoTheme == nil ? 0.3 : 0.16), lineWidth: 0.5))
                }
                .accessibilityLabel("Plan options")
                .confirmationDialog("Remove \(settings.kind.title)?", isPresented: $removing, titleVisibility: .visible) {
                    Button("Remove plan", role: .destructive, action: remove)
                    Button("Keep it", role: .cancel) {}
                } message: {
                    Text("Food you've already logged stays in your diary. You can choose a plan again any time.")
                }
            }
            .foregroundStyle(photoTheme?.cream ?? .white)
            .padding(.horizontal, ScreenLayout.margin)
        }
        .frame(height: 282)
        .clipped()
        // The room runs up under the status bar and the Dynamic Island, to the top edge.
        .background(alignment: .top) {
            // On a photograph the plate floats on it, full screen (5 Dec: no coloured room at the top).
            if photoTheme == nil {
                DietRoom(kind: settings.kind)
                    .ignoresSafeArea(edges: .top)
            }
        }
    }

    /// One segment a meal: ink when every food is logged; the current one fills as its foods are.
    private func progress(_ meals: [PlannedMeal], current: Int, logged: @escaping (PlannedItem) -> Bool) -> some View {
        HStack(spacing: 5) {
            ForEach(Array(meals.enumerated()), id: \.element.meal) { n, meal in
                let share = Self.share(meal, logged: logged)
                Capsule()
                    .fill((photoTheme?.cream ?? Theme.ink).opacity(0.14))
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule()
                                .fill((photoTheme?.cream ?? Theme.ink))
                                .frame(width: g.size.width * share)
                        }
                    }
                    .frame(height: 4)
                    .overlay {
                        if n == current {
                            Capsule().strokeBorder((photoTheme?.cream ?? Theme.ink).opacity(0.5), lineWidth: 0.5)
                        }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.6), value: meals.map { Self.share($0, logged: logged) })
        .accessibilityHidden(true)
    }

    private static func share(_ meal: PlannedMeal, logged: (PlannedItem) -> Bool) -> Double {
        let planned = meal.total.calories
        guard planned > 0 else { return 0 }
        return min(1, meal.items.filter(logged).reduce(0) { $0 + $1.nutrients.calories } / planned)
    }

    /// The meal's ring: its calories, filling as its foods are logged; tap it to log the rest.
    private func ring(_ meal: PlannedMeal, kind: DietPlanKind, logged: @escaping (PlannedItem) -> Bool) -> some View {
        let share = Self.share(meal, logged: logged)
        let all = !meal.items.isEmpty && meal.items.allSatisfy(logged)
        return Button { logAll(meal, logged: logged) } label: {
            ZStack {
                Circle().stroke((photoTheme?.cream ?? Theme.ink).opacity(0.12), lineWidth: 12)
                Circle()
                    .trim(from: 0, to: share)
                    .stroke(kind.tint.base, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.6), value: share)
                VStack(spacing: 0) {
                    Text(Int(meal.total.calories.rounded()).formatted())
                        .font(Typography.numeral(28))
                        .contentTransition(.numericText(value: meal.total.calories))
                    Text("kcal")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                .offset(y: -8)
                Label(all ? "Logged" : "Log all", systemImage: all ? "checkmark" : "plus")
                    .font(Typography.caption)
                    .foregroundStyle(all ? kind.tint.base : (photoTheme?.soft ?? Theme.subtle))
                    .offset(y: 36)
            }
            .frame(width: 138, height: 138)
            .contentShape(Circle())
        }
        .buttonStyle(CardButtonStyle())
        .disabled(all)
        .accessibilityLabel(all ? "\(meal.meal.title) logged" : "Log all of \(meal.meal.title), \(Int(meal.total.calories)) kilocalories")
    }

    /// The meal's foods: tap to log one (it strikes through), hold to swap it.
    private func items(_ meal: PlannedMeal, logged: @escaping (PlannedItem) -> Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(meal.items.enumerated()), id: \.element.id) { n, item in
                let on = logged(item)
                Button { toggle(item, meal: meal, on: on) } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder((photoTheme?.cream ?? Theme.ink), lineWidth: 2)
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill((photoTheme?.cream ?? Theme.ink))
                                .opacity(on ? 1 : 0)
                            TickShape()
                                .trim(from: 0, to: on ? 1 : 0)
                                .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                                .frame(width: 13, height: 13)
                                .animation(.easeOut(duration: 0.28).delay(0.05), value: on)
                        }
                        .frame(width: 22, height: 22)
                        .scaleEffect(on && !reduced ? 1.06 : 1)
                        .animation(reduced ? nil : .spring(response: 0.3, dampingFraction: 0.5), value: on)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.choice.label)
                                .font(Typography.subtext)
                                .strikethrough(on, color: (photoTheme?.cream ?? Theme.ink).opacity(0.5))
                                .foregroundStyle(on ? (photoTheme?.soft ?? Theme.subtle) : (photoTheme?.cream ?? Theme.ink))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Text("\(item.portion) · \(Int(item.nutrients.calories.rounded())) kcal")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .lineLimit(1)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 42)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if item.alternatives.isEmpty {
                        Text("Nothing to swap it for on your diet")
                    } else {
                        Section("Swap for") {
                            ForEach(item.alternatives, id: \.index) { alt in
                                Button(alt.choice.label) { swap(item, to: alt.index, on: on) }
                            }
                        }
                    }
                }
                .sensoryFeedback(.selection, trigger: on)
                .accessibilityLabel("\(item.choice.label), \(item.portion), \(Int(item.nutrients.calories)) kilocalories")
                .accessibilityValue(on ? "Logged" : "Not logged")
                .accessibilityHint("Double-tap to \(on ? "take it out of" : "log it to") your food diary")
                .accessibilityActions {
                    ForEach(item.alternatives, id: \.index) { alt in
                        Button("Swap for \(alt.choice.label)") { swap(item, to: alt.index, on: on) }
                    }
                }
                if n < meal.items.count - 1 {
                    Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.12)).frame(height: 1)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func nav(_ meals: [PlannedMeal], current: Int) -> some View {
        let next = current + 1 < meals.count ? meals[current + 1] : nil
        return HStack(spacing: 10) {
            Button { go(-1, count: meals.count) } label: {
                Image(systemName: "chevron.left")
                    .font(Typography.button)
                    .frame(width: 60, height: 60)
                    .overlay(Circle().strokeBorder((photoTheme?.cream ?? Theme.ink), lineWidth: 2))
                    .contentShape(Circle())
            }
            .buttonStyle(CardButtonStyle())
            .disabled(current == 0)
            .opacity(current == 0 ? 0.3 : 1)
            .accessibilityLabel("Previous meal")
            Button { next == nil ? go(-(meals.count - 1), count: meals.count) : go(1, count: meals.count) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(next == nil ? "Done" : "Next")
                            .font(Typography.caption)
                            .opacity(0.72)
                        Text(next.map { "\($0.meal.title) · \($0.time)" } ?? "Back to \(meals.first?.meal.title.lowercased() ?? "the start")")
                            .font(Typography.subtext)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(Typography.button)
                }
                .foregroundStyle((photoTheme?.deep ?? .white))
                .padding(.leading, 26)
                .padding(.trailing, 22)
                .frame(height: 60)
                .frame(maxWidth: .infinity)
                .background((photoTheme?.cream ?? Theme.ink), in: Capsule())
            }
            .buttonStyle(CardButtonStyle())
        }
    }

    private var empty: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .frame(width: 44, height: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
            }
            .padding(.horizontal, ScreenLayout.margin)
            Spacer()
            Image(DietPlanKind.forYou.first?.art ?? "DietThali")
                .resizable()
                .scaledToFit()
                .frame(width: 200)
            Text("No plan yet")
                .font(Typography.cardTitle)
                .padding(.top, 18)
            Text("Pick a diet plan made for your goal, calories and diet.")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            Button(action: onChangePlan) {
                Text("Choose a plan")
                    .font(Typography.button)
                    .foregroundStyle((photoTheme?.deep ?? .white))
                    .padding(.horizontal, 28)
                    .frame(height: 56)
                    .background((photoTheme?.cream ?? Theme.ink), in: Capsule())
            }
            .buttonStyle(CardButtonStyle())
            .padding(.top, 22)
            Spacer()
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .skyBackground(.workouts)
    }

    // MARK: Moving

    private func swipe(_ count: Int) -> some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { g in
                if g.translation.width < -60 { go(1, count: count) }
                if g.translation.width > 60 { go(-1, count: count) }
            }
    }

    private func go(_ by: Int, count: Int) {
        let to = min(count - 1, max(0, step + by))
        guard to != step else { return }
        forward = by > 0
        withAnimation(reduced ? .easeInOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.25)) { step = to }
    }

    /// Opens on the meal that's due: the first not fully logged whose time (and 90 minutes after) hasn't passed.
    private func openAt(_ meals: [PlannedMeal], state: DietDayState, live: Set<String>) {
        guard !opened else { return }
        opened = true
        let now = Calendar.current.dateComponents([.hour, .minute], from: .now)
        let minute = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        let logged = { (item: PlannedItem) in state.logged[item.id].map(live.contains) ?? false }
        step = meals.firstIndex { meal in meal.minute + 90 > minute && !meal.items.allSatisfy(logged) }
            ?? meals.firstIndex { !$0.items.allSatisfy(logged) } ?? 0
    }

    /// Takes the plan away (and today's swaps); what was logged from it stays in the food diary.
    private func remove() {
        BoardSound.play(.deckClose)
        dismiss()
        // Cleared once the screen has gone, so it doesn't flash "No plan yet" on its way out.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.45))
            UserDefaults.standard.removeObject(forKey: DietSettings.key)
            UserDefaults.standard.removeObject(forKey: DietDayState.key)
        }
    }

    // MARK: Logging

    private func toggle(_ item: PlannedItem, meal: PlannedMeal, on: Bool) {
        var state = DietDayState.load(dayJSON)
        if on, let id = state.logged[item.id] {
            if let entry = foods.first(where: { $0.syncID == id }) { FoodLog.delete(entry, in: context) }
            state.logged[item.id] = nil
        } else {
            state.logged[item.id] = log(item, meal: meal)
            BoardSound.play(.deckPick)
        }
        dayJSON = state.json
        if meal.items.allSatisfy({ state.logged[$0.id] != nil }) { completed += 1 }
    }

    private func logAll(_ meal: PlannedMeal, logged: (PlannedItem) -> Bool) {
        var state = DietDayState.load(dayJSON)
        for item in meal.items where !logged(item) {
            state.logged[item.id] = log(item, meal: meal)
        }
        dayJSON = state.json
        BoardSound.play(.asyncSaved)
        completed += 1
    }

    private func log(_ item: PlannedItem, meal: PlannedMeal) -> String {
        let entry = FoodEntry(day: .now, meal: meal.meal.slot, name: item.food.name, foodID: item.food.id, grams: item.grams,
                              portion: item.portion, nutrients: item.nutrients, source: .database)
        FoodLog.add(entry, in: context)
        return entry.syncID
    }

    private func swap(_ item: PlannedItem, to index: Int, on: Bool) {
        var state = DietDayState.load(dayJSON)
        if on, let id = state.logged[item.id], let entry = foods.first(where: { $0.syncID == id }) {
            FoodLog.delete(entry, in: context)
        }
        state.logged[item.id] = nil
        state.swaps[item.id] = index
        withAnimation(.snappy) { dayJSON = state.json }
    }
}

/// A tick drawn from its short arm.
private struct TickShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.04))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.36, y: r.maxY - r.height * 0.1))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.12))
        return p
    }
}

extension DietChoice {
    /// The food as a list shows it: "Besan chillas", "Curd", "Apple".
    var label: String {
        var word = dish
        for article in ["a ", "an "] where word.hasPrefix(article) { word.removeFirst(article.count) }
        return word.prefix(1).uppercased() + word.dropFirst()
    }
}
