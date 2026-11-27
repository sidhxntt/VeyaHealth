import Inject
import SwiftData
import SwiftUI

/// Women's Health, from My Health (and Home): one warm place for the life stage
/// you're in. A cycle wheel (or pregnancy, postpartum or menopause ring) with a
/// kind word for the day, a log button, the month, what the Health Profile
/// connects for you, female lab ranges, screenings, and privacy. See DESIGN.md ›
/// Women's health.
struct WomensHealthView: View {
    var onOpenMedicines: () -> Void = {}
    var onOpenLabs: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openCare) private var openCare
    @Query(sort: \CycleEntry.day) private var entries: [CycleEntry]
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]
    @Query private var medications: [Medication]
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @AppStorage(ProfileKeys.name) private var name = ""
    private let profileWatch = ProfileWatch()

    @State private var logging: Date?
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var opened: CrossInsight?
    @State private var appeared = false
    @State private var moodAnswers: [Int] = [-1, -1]

    private let rose = CyclePhase.menstrual.color

    private var details: HealthDetails { UserProfile.resolvedDetails(detailsJSON, gender: genderRaw) }
    private var person: UserProfile { UserProfile.current }

    private func update(_ change: (inout HealthDetails) -> Void) {
        var copy = details
        change(&copy)
        detailsJSON = copy.json
    }

    var body: some View {
        let _ = profileWatch.stamp
        let days = entries.map(\.snapshot)
        let cycle = CycleSummary.build(days)
        let person = person
        let stage = person.stage ?? .periods

        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle(Theme.ink)
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
                ScoreAvatar()
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Women's health", color: Sky.labs.eyebrow)
                    // "Hi Sid," on one line as the heading; the question under it.
                    SplitHeading(greeting(stage: stage, cycle: cycle))
                        .padding(.top, 6)

                    stagePicker(stage)
                        .padding(.top, 16)

                    hero(stage: stage, cycle: cycle)
                        .padding(.top, 18)
                        .opacity(appeared ? 1 : 0)
                        .scaleEffect(appeared ? 1 : 0.94)

                    logButton(stage: stage, days: days)
                        .padding(.top, 14)

                    if stage.tracksCycle {
                        calendar(cycle: cycle, days: days, trying: stage == .trying)
                            .padding(.top, 14)
                        cycleStats(cycle)
                            .padding(.top, 14)
                        if let irregular = cycle.irregular {
                            note(symbol: "exclamationmark.circle.fill", tint: Theme.Metric.orange, title: irregular, text: "Cycles change with stress, travel, weight and illness. If it keeps happening, it's worth mentioning to your doctor: thyroid and PCOS can both cause it.")
                                .padding(.top, 14)
                        }
                    }

                    switch stage {
                    case .pregnant: pregnancySections
                    case .postpartum: postpartumSections
                    case .perimenopause, .menopause: menopauseSections(days: days)
                    default: EmptyView()
                    }

                    connections
                    labsSection(pregnant: stage == .pregnant)
                    screeningsSection
                    if stage == .periods || stage == .trying { contraceptionSection }
                    privacySection

                    AsyncButton(label: "Ask Care+", leadingSymbol: "sparkles", tone: Theme.ink, instant: true, showsLine: false) {
                        openCare(.womensHealth(stage: person.stage, summary: [stage.title, cycle.careText].filter { !$0.isEmpty }.joined(separator: ". ")))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 26)
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 36)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.labs)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
        .sheet(item: Binding(get: { logging.map { LogDay(day: $0) } }, set: { logging = $0?.day })) { item in
            CycleLogSheet(day: item.day, stage: person.stage)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(item: $opened) { insight in
            ConnectionDetailView(insight: insight, profile: CrossProfile.build(notes: notes, documents: documents)) { topic in
                opened = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    openCare(topic)
                }
            }
        }
        .onAppear {
            CycleCache.refresh(in: context)
            withAnimation(.spring(duration: 0.8, bounce: 0.25).delay(0.1)) { appeared = true }
        }
        .enableInjection()
    }

    private struct LogDay: Identifiable { let day: Date; var id: Date { day } }

    // MARK: Header

    private func greeting(stage: LifeStage, cycle: CycleSummary) -> String {
        let first = name.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        let hello = first.isEmpty ? "Hello" : "Hi \(first)"
        switch stage {
        case .pregnant: return "\(hello),\nhow are you both?"
        case .postpartum: return "\(hello),\nhow are you doing?"
        case .perimenopause, .menopause: return "\(hello),\nhow are you feeling?"
        default:
            if let phase = cycle.phase { return "\(hello),\n\(phase == .menstrual ? "take it easy today" : "how are you today?")" }
            return "\(hello),\nwelcome"
        }
    }

    /// The ink-drop chips (`GlidePicker`), as on Lab Reports and Prescriptions; the drop in rose.
    private func stagePicker(_ current: LifeStage) -> some View {
        GlidePicker(LifeStage.allCases.filter { $0 != .notApplicable }, selected: current) { stage in
            if let stage { update { $0.lifeStage = stage } }
        } chip: { stage in
            .plain(stage.title, color: rose, symbol: stage.symbol)
        }
    }

    // MARK: Hero

    @ViewBuilder
    private func hero(stage: LifeStage, cycle: CycleSummary) -> some View {
        switch stage {
        case .pregnant: pregnancyHero
        case .postpartum: postpartumHero
        case .menopause: menopauseHero
        default: cycleHero(cycle, trying: stage == .trying)
        }
    }

    private func cycleHero(_ cycle: CycleSummary, trying: Bool) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 12) {
            ZStack {
                CycleWheel(cycle: cycle)
                    .frame(width: 236, height: 236)
                VStack(spacing: 2) {
                    if let day = cycle.cycleDay {
                        Text("Day")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.subtle)
                        Text("\(day)")
                            .font(Typography.numeral(56))
                            .contentTransition(.numericText())
                        Text(cycle.phase?.title ?? "")
                            .font(Typography.subtext)
                            .fontWeight(.semibold)
                            .foregroundStyle(cycle.phase?.color ?? rose)
                    } else {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(rose)
                        Text("Log your period\nto begin")
                            .font(Typography.subtext)
                            .fontWeight(.semibold)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            CyclePhaseLegend(current: cycle.phase)
            }
            if let next = cycle.nextStart {
                Text(cycle.lateBy > 0 ? "Period \(cycle.lateBy) day\(cycle.lateBy == 1 ? "" : "s") late" : nextLine(next))
                    .font(Typography.button)
                    .foregroundStyle(cycle.lateBy > 0 ? Theme.Metric.orange : Theme.ink)
            }
            if trying, let fertile = cycle.fertile, fertile.upperBound >= Calendar.current.startOfDay(for: .now) {
                Label("Fertile window \(fertile.lowerBound.formatted(.dateTime.day().month(.abbreviated))) – \(fertile.upperBound.formatted(.dateTime.day().month(.abbreviated)))", systemImage: "sparkle")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(CyclePhase.ovulation.color)
            }
            if let phase = cycle.phase {
                Text(cycle.lateBy > 0 ? "Stress, travel and illness can delay a period. If it might be pregnancy, a home test can tell you." : phase.message)
                    .font(Typography.subtext)
                    .foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .glassCard(radius: 32)
    }

    private func nextLine(_ date: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: date).day ?? 0
        return days <= 0 ? "Period expected today" : days == 1 ? "Period expected tomorrow" : "Period in \(days) days"
    }

    private var pregnancyHero: some View {
        VStack(spacing: 14) {
            if let due = details.dueDate, let progress = PregnancyGuide.progress(due: due) {
                ZStack {
                    Circle().stroke(rose.opacity(0.15), lineWidth: 16)
                    Circle()
                        .trim(from: 0, to: CGFloat(min(progress.week, 40)) / 40)
                        .stroke(AngularGradient(colors: [rose.opacity(0.6), rose], center: .center), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text("Week")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.subtle)
                        Text("\(progress.week)")
                            .font(Typography.numeral(56))
                        Text("+\(progress.day) day\(progress.day == 1 ? "" : "s") · trimester \(progress.trimester)")
                            .font(Typography.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(rose)
                    }
                }
                .frame(width: 220, height: 220)
                if let size = PregnancyGuide.size(week: progress.week) {
                    Text("Your baby is about the size of \(size)")
                        .font(Typography.button)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Due \(due.formatted(.dateTime.weekday(.wide).day().month(.wide))) · \(max(0, 40 - progress.week)) weeks to go")
                    .font(Typography.subtext)
                    .foregroundStyle(Theme.subtle)
            } else {
                dateAsk(title: "When's your baby due?", symbol: "calendar.badge.clock", range: Date.now...(Calendar.current.date(byAdding: .day, value: 290, to: .now) ?? .now)) { date in
                    update { $0.dueDate = date }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .glassCard(radius: 32)
    }

    private var postpartumHero: some View {
        VStack(spacing: 14) {
            if let born = details.babyBorn {
                let weeks = (Calendar.current.dateComponents([.day], from: born, to: .now).day ?? 0) / 7
                ZStack {
                    Circle().stroke(rose.opacity(0.15), lineWidth: 16)
                    Circle()
                        .trim(from: 0, to: CGFloat(min(weeks, 12)) / 12)
                        .stroke(rose, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text("\(weeks)")
                            .font(Typography.numeral(56))
                        Text("week\(weeks == 1 ? "" : "s") since birth")
                            .font(Typography.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(rose)
                    }
                }
                .frame(width: 210, height: 210)
                Text(weeks < 6 ? "Recovery takes time. Rest when you can, and accept help." : weeks < 12 ? "Your 6-week check is a good time to talk about how you really feel." : "Be proud of how far you've come.")
                    .font(Typography.subtext)
                    .foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                dateAsk(title: "When was your baby born?", symbol: "calendar", range: (Calendar.current.date(byAdding: .year, value: -2, to: .now) ?? .now)...Date.now) { date in
                    update { $0.babyBorn = date }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .glassCard(radius: 32)
    }

    private var menopauseHero: some View {
        let lastPeriod = entries.last { $0.flow.isPeriod }?.day
        let months = lastPeriod.map { Calendar.current.dateComponents([.month], from: $0, to: .now).month ?? 0 }
        return VStack(spacing: 10) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 34))
                .foregroundStyle(Color(hex: 0x6FB98F))
            Text(months.map { "\($0) month\($0 == 1 ? "" : "s") since your last period" } ?? "Menopause")
                .font(Typography.cardTitle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("A new chapter. Strong bones, good sleep and a steady heart matter most now, and they're all in your hands.")
                .font(Typography.subtext)
                .foregroundStyle(Theme.subtle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .glassCard(radius: 32)
    }

    private func dateAsk(title: String, symbol: String, range: ClosedRange<Date>, onSave: @escaping (Date) -> Void) -> some View {
        DateAskCard(title: title, symbol: symbol, range: range, tint: rose, onSave: onSave)
    }

    // MARK: Log

    private func logButton(stage: LifeStage, days: [CycleDay]) -> some View {
        let today = days.first { Calendar.current.isDateInToday($0.day) }
        return Button { logging = Calendar.current.startOfDay(for: .now) } label: {
            HStack(spacing: 14) {
                Image(systemName: today == nil ? "plus" : "checkmark")
                    .font(Typography.subtext)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(rose, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(today == nil ? (stage.tracksCycle ? "Log today" : "How's your body today?") : "Logged today")
                        .font(Typography.button)
                    Text(today.map(logged) ?? (stage.tracksCycle ? "Bleeding, how you feel, a note" : "Symptoms and a note"))
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.subtle.opacity(0.7))
            }
            .foregroundStyle(Theme.ink)
            .padding(14)
            .glassCard(radius: 24, shadow: false)
        }
        .buttonStyle(CardButtonStyle())
    }

    /// "Medium · Cramps · Tired", or "Nothing to note".
    private func logged(_ day: CycleDay) -> String {
        var parts: [String] = []
        if day.flow != .dry { parts.append(day.flow.title) }
        parts += day.symptoms.prefix(3).map(\.title)
        return parts.isEmpty ? "Nothing to note" : parts.joined(separator: " · ")
    }

    // MARK: Calendar

    private func calendar(cycle: CycleSummary, days: [CycleDay], trying: Bool) -> some View {
        let calendar = Calendar.current
        let logged = Dictionary(days.map { (calendar.startOfDay(for: $0.day), $0) }, uniquingKeysWith: { $1 })
        let predicted = cycle.predictedPeriodDays()
        let today = calendar.startOfDay(for: .now)

        // The dot month (Construct Design): rose for a period day, ink for a day with something logged, the
        // ovulation tint for a fertile day, a dashed rose ring for an expected one, a small mark for symptoms;
        // today in the accent, breathing. A past day opens its log; a future one can't be picked.
        return VStack(spacing: 16) {
            DotMonth(
                month: month,
                selected: nil,
                accent: Sky.myHealth.eyebrow,
                look: { date in
                    let day = calendar.startOfDay(for: date)
                    let entry = logged[day]
                    let isPeriod = entry?.flow.isPeriod == true
                    let isPredicted = !isPeriod && predicted.contains(day)
                    let isFertile = trying && (cycle.fertile?.contains(day) ?? false)
                    let fill: Color? = isPeriod ? rose : (entry != nil ? Theme.ink : (isFertile ? CyclePhase.ovulation.color.opacity(0.45) : nil))
                    let mark: Color? = (entry?.symptoms.isEmpty == false) ? (isPeriod ? rose : Theme.ink) : nil
                    // On the pale fertile tint the number stays ink.
                    let number: Color? = !isPeriod && entry == nil && isFertile ? Theme.ink : nil
                    return DotLook(fill: fill, dashed: isPredicted ? rose.opacity(0.75) : nil, mark: mark, number: number)
                },
                isOpen: { calendar.startOfDay(for: $0) <= today },
                onPick: { logging = calendar.startOfDay(for: $0) },
                onMonth: { shiftMonth($0) }
            )

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    legend(fill: rose, text: "Period")
                    legend(dashed: true, text: "Expected")
                    if trying { legend(fill: CyclePhase.ovulation.color.opacity(0.4), text: "Fertile") }
                    legend(fill: Theme.ink, text: "Logged")
                    legend(dot: true, text: "Symptoms")
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 14) {
                        legend(fill: rose, text: "Period")
                        legend(dashed: true, text: "Expected")
                        if trying { legend(fill: CyclePhase.ovulation.color.opacity(0.4), text: "Fertile") }
                    }
                    HStack(spacing: 14) {
                        legend(fill: Theme.ink, text: "Logged")
                        legend(dot: true, text: "Symptoms")
                    }
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.subtle)
        }
        .padding(16)
        .glassCard(radius: 26, shadow: false)
        .animation(.snappy, value: month)
    }

    private func legend(fill: Color? = nil, dashed: Bool = false, dot: Bool = false, text: String) -> some View {
        HStack(spacing: 5) {
            if let fill {
                Circle().fill(fill).frame(width: 10, height: 10)
            } else if dashed {
                Circle().strokeBorder(rose.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [2, 2])).frame(width: 10, height: 10)
            } else if dot {
                Circle().fill(Theme.ink).frame(width: 5, height: 5)
            }
            Text(text)
        }
    }

    private func shiftMonth(_ by: Int) {
        month = Calendar.current.date(byAdding: .month, value: by, to: month) ?? month
    }

    private func cycleStats(_ cycle: CycleSummary) -> some View {
        HStack(spacing: 0) {
            stat("\(cycle.averageCycle)", label: cycle.cycleLengths.isEmpty ? "Cycle (typical)" : "Avg cycle, days")
            Rectangle().fill(Theme.ink.opacity(0.08)).frame(width: 1, height: 36)
            stat("\(cycle.averagePeriod)", label: cycle.periodLengths.isEmpty ? "Period (typical)" : "Avg period, days")
            Rectangle().fill(Theme.ink.opacity(0.08)).frame(width: 1, height: 36)
            stat("\(cycle.starts.count)", label: "Periods logged")
        }
        .padding(.vertical, 14)
        .glassCard(radius: 22, shadow: false)
    }

    private func stat(_ value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(Typography.numeral(24))
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Theme.subtle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Stage sections

    @ViewBuilder
    private var pregnancySections: some View {
        if let due = details.dueDate, let progress = PregnancyGuide.progress(due: due) {
            section("Visits and scans", symbol: "stethoscope") {
                ForEach(PregnancyGuide.visits) { visit in
                    let done = details.visitsDone?.contains(visit.id) ?? false
                    let now = visit.weeks.contains(progress.week)
                    let past = progress.week > visit.weeks.upperBound
                    Button {
                        update { d in
                            var list = d.visitsDone ?? []
                            if done { list.removeAll { $0 == visit.id } } else { list.append(visit.id) }
                            d.visitsDone = list
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .font(Typography.button)
                                .foregroundStyle(done ? Theme.good : (now ? rose : Theme.subtle.opacity(0.6)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(visit.title)
                                    .font(Typography.subtext)
                                    .fontWeight(.semibold)
                                    .strikethrough(done)
                                Text("Weeks \(visit.weeks.lowerBound)–\(visit.weeks.upperBound) · \(visit.detail)")
                                    .font(Typography.caption)
                                    .foregroundStyle(Theme.subtle)
                            }
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if now && !done {
                                Text("Now")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .frame(height: 22)
                                    .background(rose, in: Capsule())
                            }
                        }
                        .foregroundStyle(Theme.ink)
                        .opacity(past && !done ? 0.6 : 1)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        dangerSigns
        prenatalVitamin
    }

    private var dangerSigns: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Call your doctor or go to hospital if you have", systemImage: "phone.fill")
                .font(Typography.subtext)
                .fontWeight(.bold)
                .foregroundStyle(Theme.Metric.red)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(PregnancyGuide.dangerSigns, id: \.self) { sign in
                HStack(alignment: .top, spacing: 8) {
                    Circle().fill(Theme.Metric.red).frame(width: 6, height: 6).padding(.top, 7)
                    Text(sign)
                        .font(Typography.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22, shadow: false)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.Metric.red.opacity(0.35), lineWidth: 1.5))
        .padding(.top, 14)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var prenatalVitamin: some View {
        let words = ["folic", "prenatal", "folate", "iron"]
        let has = medications.contains { medication in
            let name = medication.name.lowercased()
            return words.contains { name.contains($0) }
        }
        if !has {
            Button(action: onOpenMedicines) {
                note(symbol: "pills.fill", tint: Theme.Card.medicines, title: "Add your prenatal vitamin", text: "Folic acid (and iron if your doctor advises) every day. Add it to Medicines for a daily reminder.")
            }
            .buttonStyle(CardButtonStyle())
            .padding(.top, 14)
        }
    }

    @ViewBuilder
    private var postpartumSections: some View {
        section("How have you been feeling?", symbol: "heart.text.square.fill") {
            Text("Over the last two weeks, how often have you been bothered by…")
                .font(Typography.caption)
                .foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(0..<2, id: \.self) { index in
                VStack(alignment: .leading, spacing: 8) {
                    Text(index == 0 ? "Little interest or pleasure in doing things" : "Feeling down, low or hopeless")
                        .font(Typography.subtext)
                        .fontWeight(.semibold)
                        .fixedSize(horizontal: false, vertical: true)
                    GlidePicker(Array(0..<4), selected: moodAnswers[index] >= 0 ? moodAnswers[index] : nil, margin: 0) { score in
                        if let score { moodAnswers[index] = score }
                    } chip: { score in
                        .plain(["Not at all", "Several days", "More than half the days", "Nearly every day"][score], color: rose)
                    }
                }
                .padding(.top, 8)
            }
            if !moodAnswers.contains(-1) {
                let total = moodAnswers.reduce(0, +)
                Text(total >= 3
                     ? "Thank you for being honest. Feeling this way after a baby is common and treatable: please talk to your doctor or midwife soon. You don't have to wait for your 6-week check."
                     : "That sounds like you're coping. Keep checking in with yourself, and reach out if it changes.")
                    .font(Typography.subtext)
                    .foregroundStyle(total >= 3 ? rose : Theme.good)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                    .transition(.opacity)
            }
            Text("These two questions are a common screen used by doctors (PHQ-2). They aren't a diagnosis, and nothing is saved.")
                .font(Typography.caption)
                .foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
        note(symbol: "figure.cooldown", tint: Color(hex: 0x6FB98F), title: "Gentle recovery", text: "Pelvic floor exercises from day one, walking first, and your doctor's OK before running or lifting. Your workout plan already starts gently.")
            .padding(.top, 14)
    }

    @ViewBuilder
    private func menopauseSections(days: [CycleDay]) -> some View {
        let since = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
        let recent = days.filter { $0.day >= since }
        let counts = [BodySymptom.hotFlush, .nightSweats, .poorSleep, .moodSwings].map { symptom in (symptom, recent.filter { $0.symptoms.contains(symptom) }.count) }
        section("Last 30 days", symbol: "chart.bar.fill") {
            HStack(spacing: 8) {
                ForEach(Array(counts.enumerated()), id: \.offset) { _, pair in
                    let symptom = pair.0
                    let count = pair.1
                    VStack(spacing: 4) {
                        Image(systemName: symptom.symbol)
                            .font(Typography.subtext)
                            .foregroundStyle(rose)
                        Text("\(count)")
                            .font(Typography.numeral(22))
                        Text(symptom.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.subtle)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
        note(symbol: "figure.strengthtraining.traditional", tint: Color(hex: 0x6FB98F), title: "Look after your bones", text: "Calcium and vitamin D every day, and strength training twice a week keep bones strong after menopause.")
            .padding(.top, 14)
        note(symbol: "wind", tint: Theme.Card.metrics, title: "For hot flushes", text: "Layers, a cool bedroom, less caffeine and alcohol, and slow breathing when one starts. If they disrupt your life, your doctor has options.")
            .padding(.top, 10)
    }

    // MARK: Connections, labs, screenings

    @ViewBuilder
    private var connections: some View {
        let profile = CrossProfile.build(notes: notes, documents: documents)
        let mine = profile.insights.filter { $0.id.hasPrefix("you-her-") }
        if !mine.isEmpty {
            section("What your Health Profile sees", symbol: "point.3.connected.trianglepath.dotted") {
                ForEach(mine) { insight in
                    Button { opened = insight } label: {
                        ConnectionLinkRow(insight: insight, showsSources: true)
                    }
                    .buttonStyle(CardButtonStyle())
                }
            }
        }
    }

    private func labsSection(pregnant: Bool) -> some View {
        let labs = RecordTrends.labs(in: documents)
        let all = labs.trends + labs.singles
        return section("Labs for women", symbol: "testtube.2", action: ("Lab Reports", onOpenLabs)) {
            ForEach(FemaleLabs.keys, id: \.self) { key in
                if let range = FemaleLabs.range(for: key, pregnant: pregnant) {
                    let test = all.first { $0.key == key }
                    let value = test?.last.value
                    let low = value.map { v in range.low.map { v < $0 } ?? false } ?? false
                    let high = value.map { v in range.high.map { v > $0 } ?? false } ?? false
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(test?.test ?? key.capitalized)
                                .font(Typography.subtext)
                                .fontWeight(.semibold)
                            Text("Women: \(rangeText(range)) \(range.unit) · \(range.why)")
                                .font(Typography.caption)
                                .foregroundStyle(Theme.subtle)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(value.map { "\($0.formatted(.number.precision(.fractionLength(0...1))))" } ?? "No result")
                            .font(Typography.caption)
                            .fontWeight(.bold)
                            .foregroundStyle(value == nil ? Theme.subtle : (low || high ? Color.white : Theme.good))
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(value == nil ? Theme.ink.opacity(0.06) : (low || high ? Theme.Metric.orange : Theme.good.opacity(0.14)), in: Capsule())
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func rangeText(_ range: FemaleLabs.Range) -> String {
        switch (range.low, range.high) {
        case let (low?, high?): "\(low.formatted())–\(high.formatted())"
        case let (low?, nil): "\(low.formatted()) or more"
        case let (nil, high?): "under \(high.formatted())"
        default: ""
        }
    }

    private var screeningsSection: some View {
        let items = Screening.applying(to: person)
        return section("Screenings", symbol: "checklist") {
            if items.isEmpty {
                Text("Add your date of birth in Edit profile to see the screenings for your age.")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
            }
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.due ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(Typography.subtext)
                        .foregroundStyle(item.due ? rose : Theme.good)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.screening.title)
                            .font(Typography.subtext)
                            .fontWeight(.semibold)
                        Text(item.screening.detail)
                            .font(Typography.caption)
                            .foregroundStyle(Theme.subtle)
                        Text(item.last.map { "Last: \($0.formatted(.dateTime.day().month(.abbreviated).year()))" } ?? "Not recorded yet")
                            .font(Typography.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(item.due ? rose : Theme.subtle)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Button {
                        update { d in
                            var map = d.screenings ?? [:]
                            map[item.screening.id] = .now
                            d.screenings = map
                        }
                    } label: {
                        Text("Done today")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(item.due ? rose : Theme.ink.opacity(0.3), in: Capsule())
                    }
                    .buttonStyle(CardButtonStyle())
                }
                .padding(.vertical, 6)
            }
        }
    }

    private var contraceptionSection: some View {
        section("Contraception", symbol: "shield.lefthalf.filled") {
            GlidePicker(Contraception.allCases, selected: details.contraception, margin: 0, again: .clear) { option in
                update { $0.contraception = option }
            } chip: { option in
                .plain(option.title, color: rose)
            }
            if details.contraception == .pill {
                Text("Add your pill to Medicines for a daily reminder at the same time.")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var privacySection: some View {
        section("Your privacy", symbol: "lock.fill") {
            Text("Your cycle and body logs are private to your account and encrypted. Notifications about them never say what they're about on the lock screen.")
                .font(Typography.caption)
                .foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: Binding(get: { details.cycleInReports ?? false }, set: { value in update { $0.cycleInReports = value } })) {
                Text("Include cycle details in doctor PDFs")
                    .font(Typography.subtext)
            }
            .tint(Theme.good)
        }
    }

    // MARK: Pieces

    private func section<Content: View>(_ title: String, symbol: String, action: (String, () -> Void)? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(rose, in: Circle())
                Text(title)
                    .font(Typography.button)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                if let action {
                    Button(action.0, action: action.1)
                        .font(Typography.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(Sky.labs.eyebrow)
                }
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 24, shadow: false)
        .padding(.top, 14)
    }

    private func note(symbol: String, tint: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(Typography.subtext)
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Typography.subtext)
                    .fontWeight(.semibold)
                Text(text)
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22, shadow: false)
    }
}

/// Asks for a date once (a due date, a birth date).
private struct DateAskCard: View {
    let title: String
    let symbol: String
    let range: ClosedRange<Date>
    let tint: Color
    let onSave: (Date) -> Void

    @State private var date = Date.now
    @State private var picked = false

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 30))
                .foregroundStyle(tint)
            Text(title)
                .font(Typography.cardTitle)
                .multilineTextAlignment(.center)
            DotDatePicker(selection: $date, in: range, accent: tint, showsSelection: picked) { _ in picked = true }
                .padding(.vertical, 4)
            AsyncButton(label: "Save", symbol: "checkmark", tone: tint, instant: true, showsLine: false, compact: true) {
                onSave(date)
            }
            .missingInput(picked ? nil : "Pick the date first.")
        }
        .onAppear { date = min(max(date, range.lowerBound), range.upperBound) }
    }
}

/// What the ring's colours mean: a dot and name per phase, the current phase
/// in its colour and bold. One row when it fits, otherwise two rows of two.
struct CyclePhaseLegend: View {
    var current: CyclePhase? = nil

    private let phases: [CyclePhase] = [.menstrual, .follicular, .ovulation, .luteal]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { ForEach(phases, id: \.self, content: item) }
            VStack(spacing: 6) {
                HStack(spacing: 14) { ForEach(phases.prefix(2), id: \.self, content: item) }
                HStack(spacing: 14) { ForEach(phases.suffix(2), id: \.self, content: item) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ring colours: " + phases.map(\.title).joined(separator: ", "))
    }

    private func item(_ phase: CyclePhase) -> some View {
        let isNow = phase == current
        return HStack(spacing: 6) {
            Circle().fill(phase.color).frame(width: 9, height: 9)
            Text(phase.title)
                .font(Typography.caption)
                .fontWeight(isNow ? .bold : .medium)
                .foregroundStyle(isNow ? phase.color : Theme.subtle)
        }
        .fixedSize()
    }
}

/// The cycle as a ring: the period, the follicular days, the ovulation window
/// and the luteal days in their colours, with today as a white dot.
struct CycleWheel: View {
    let cycle: CycleSummary
    /// Ring thickness; by default about 8% of the wheel (18pt on the 236pt hero).
    var line: CGFloat? = nil

    var body: some View {
        let length = Double(max(cycle.averageCycle, cycle.cycleDay ?? 0, 21))
        let period = Double(cycle.averagePeriod)
        let ovulation = Double(max(cycle.averageCycle - 14, cycle.averagePeriod + 2))
        let segments: [(CyclePhase, Double, Double)] = [
            (.menstrual, 0, period),
            (.follicular, period, ovulation - 2),
            (.ovulation, ovulation - 2, ovulation + 1),
            (.luteal, ovulation + 1, length),
        ]
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let line = self.line ?? max(8, (size * 0.076).rounded())
            // Room for the today marker, which is wider than the ring.
            let marker = line + max(6, line * 0.35)
            let radius = (size - marker) / 2
            // The same gap between phases at any size (about 3pt).
            let gap = Double(1.5 / (2 * .pi * max(radius, 1)))
            ZStack {
                Circle()
                    .stroke(Theme.ink.opacity(0.06), lineWidth: line)
                    .frame(width: radius * 2, height: radius * 2)
                // Butt ends with a gap, so neighbouring phases never overlap
                // (overlapping round ends made dark blobs at each join).
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    Circle()
                        .trim(from: CGFloat(segment.1 / length + gap), to: CGFloat(max(segment.1 / length + gap, segment.2 / length - gap)))
                        .stroke(segment.0.color.opacity(cycle.phase == segment.0 ? 1 : 0.4), style: StrokeStyle(lineWidth: line, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                        .frame(width: radius * 2, height: radius * 2)
                }
                if let day = cycle.cycleDay {
                    let angle = (Double(min(day, Int(length))) - 0.5) / length * 2 * .pi - .pi / 2
                    Circle()
                        .fill(Color.white)
                        .frame(width: marker, height: marker)
                        .overlay(Circle().strokeBorder(cycle.phase?.color ?? .pink, lineWidth: max(2.5, line * 0.2)))
                        .shadow(color: Theme.ink.opacity(line >= 14 ? 0.15 : 0), radius: 6, y: 3)
                        .position(x: size / 2 + radius * cos(angle), y: size / 2 + radius * sin(angle))
                }
            }
            .frame(width: size, height: size)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cycle.cycleDay.map { "Cycle day \($0), \(cycle.phase?.title ?? "")" } ?? "No cycle logged yet")
    }
}

