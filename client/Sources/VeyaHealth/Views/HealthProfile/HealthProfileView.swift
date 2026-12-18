import Inject
import SwiftData
import SwiftUI

/// Overall Health Profile: cross-source analysis of Daily Metrics, Lab Reports,
/// Prescriptions and Symptoms. Only links between two or more sources live here;
/// single-source insights stay on their own screens. The score is built from
/// these links alone. Medicines (dose logs) and goals are left out.
/// See DESIGN.md › Overall Health Profile.
struct HealthProfileView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]
    @State private var appeared = false
    private let profileWatch = ProfileWatch()
    @State private var filter: Filter = .all
    /// Opens on Watch: what needs a look comes first.
    @State private var effect: EffectFilter = .all
    @State private var opened: CrossInsight?
    /// The screen's two views of the same connections: the overview (the map and the list) or the digital twin.
    @State private var pane: Pane = .overview
    /// The "how it's built" sheet: the score, a source, a pair or you.
    @State private var explaining: ProfileExplainView.Subject?
    @State private var editingProfile: ProfileEditSheet.Tab?
    @Environment(\.openCare) private var openCare
    @Environment(\.openProfile) private var openProfile
    @Environment(\.openMagazine) private var openMagazine
    // The magazine's kept issue, for "In this week's Health Edit".
    @AppStorage(MagazineIssue.key) private var magazineIssue: Data?

    /// Overview: the map, you and the connections. Twin: the same connections on the body (`DigitalTwinView`).
    enum Pane: Hashable { case overview, twin }

    /// Which sources the list shows.
    enum Filter: Hashable {
        case all
        case source(HealthSource)
        case pair(HealthSource, HealthSource)

        func includes(_ insight: CrossInsight) -> Bool {
            switch self {
            case .all: true
            case let .source(source): insight.touches(source)
            case let .pair(a, b): insight.touches(a) && insight.touches(b)
            }
        }
    }

    /// Which kind of connection the list shows.
    enum EffectFilter: String, CaseIterable, Hashable {
        case all, watch, helping, context

        var title: String {
            switch self {
            case .all: "All"
            case .watch: "Watch"
            case .helping: "Helping"
            case .context: "Context"
            }
        }

        /// The carousel's page dots.
        var tint: Color {
            switch self {
            case .all: Theme.ink
            case .watch: Theme.Metric.orange
            case .helping: Theme.good
            case .context: Theme.Metric.purple
            }
        }

        var effect: CrossInsight.Effect? {
            switch self {
            case .all: nil
            case .watch: .watch
            case .helping: .helping
            case .context: .neutral
            }
        }
    }


    var body: some View {
        let _ = profileWatch.stamp
        let profile = CrossProfile.build(notes: notes, documents: documents)
        let bySource = profile.insights.filter { filter.includes($0) }

        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle(pane == .twin ? (photoTheme ?? DigitalTwinView.theme).cream : (photoTheme?.cream ?? Theme.ink))
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
                ScoreAvatar()
            }
            .padding(.horizontal, ScreenLayout.margin)

            if pane == .overview {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Eyebrow("Cross-source analysis", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
                            Text("Health Profile")
                                .font(Typography.heading)
                                .lineLimit(1)
                                .minimumScaleFactor(0.4)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 6)
                                .accessibilityAddTraits(.isHeader)
                                .reveal(appeared, delay: 0.02)
                            Text("How your daily metrics, lab reports, prescriptions, symptoms and what you've told us about yourself affect each other.")
                                .font(Typography.subtext)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 8)
                                .reveal(appeared, delay: 0.05)

                            ProfileMap(profile: profile, filter: $filter, onShow: { chosen in
                                withAnimation(.snappy) { effect = chosen }
                                withAnimation(.snappy) { proxy.scrollTo("connections", anchor: .top) }
                            }, onExplain: { subject in
                                explaining = subject
                            })
                            .padding(.top, 20)
                            .reveal(appeared, delay: 0.1)

                            youCard(profile)
                                .padding(.top, 14)
                                .reveal(appeared, delay: 0.12)

                            connections(profile: profile, bySource: bySource, proxy: proxy)
                                .id("connections")
                                .padding(.top, 30)

                            magazineCard()
                                .padding(.top, 28)

                            careCard(profile)
                                .padding(.top, 28)

                            Label("Sleep, steps and heart rate are sample data until a watch or Apple Health is connected. Lab results, prescriptions and symptoms are your own records, read alongside your profile: conditions, allergies, family history, sleep times and lifestyle. Medicines you log and goals aren't part of it.", systemImage: "info.circle")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 18)
                        }
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .padding(.horizontal, ScreenLayout.margin)
                        .padding(.bottom, 36)
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: filter) { _, new in
                        guard new != .all else { return }
                        withAnimation(.snappy) { proxy.scrollTo("connections", anchor: .top) }
                    }
                }
            } else {
                // The twin fills the screen behind the header (see the background below).
                Spacer(minLength: 0)
            }
        }
        .background {
            // Full screen, edge to edge, under the header and the bar; touches reach it wherever nothing is over it.
            if pane == .twin {
                DigitalTwinView(profile: profile, documents: documents, onOpen: { opened = $0 })
                    .transition(.opacity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ProfileNavBar(selection: $pane, photo: pane == .twin ? (photoTheme ?? DigitalTwinView.theme) : photoTheme)
        }
        .skyBackground(.myHealth, entrance: .none)
        .sheet(item: $explaining) { subject in
            ProfileExplainView(
                subject: subject,
                profile: profile,
                onOpen: { insight in after { opened = insight } },
                onShowInList: { chosen in
                    after {
                        effect = .all
                        withAnimation(.snappy) { filter = chosen }
                    }
                },
                onEditProfile: { after { editingProfile = .about } },
                onAskCare: { topic in after { openCare(topic) } }
            )
        }
        .sheet(item: $editingProfile) { tab in
            ProfileEditSheet(tab: tab)
                .presentationDetents([.large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(item: $opened) { insight in
            // Care+ opens on the main stack, so the sheet closes first.
            ConnectionDetailView(insight: insight, profile: profile) { topic in
                opened = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    openCare(topic)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme == nil && pane == .overview ? .light : .dark)
        .onAppear {
            if reduceMotion { appeared = true } else { withAnimation { appeared = true } }
        }
        .enableInjection()
    }

    // MARK: Connections

    @ViewBuilder
    private func connections(profile: CrossProfile, bySource: [CrossInsight], proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Connections")
                    .font(Typography.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(bySource.count) found")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }

            let tally = counts(bySource)
            SubTabs(selection: $effect, tabs: EffectFilter.allCases.map { SubTab(value: $0, title: $0.title, count: tally[$0]) })

            if filter != .all {
                activeFilter
            }

            if profile.insights.isEmpty {
                emptyCard
            } else {
                // One kind at a time (All is one flat list, strongest first).
                let shown = effect.effect.map { chosen in bySource.filter { $0.effect == chosen } } ?? bySource
                if shown.isEmpty {
                    nothingHere
                } else {
                    Group {
                        if effect == .all {
                            cards(shown, in: profile, proxy: proxy)
                        } else {
                            // Watch, Helping and Context: one card at a time, swiped sideways.
                            ConnectionCarousel(
                                items: shown,
                                tint: effect.tint,
                                linked: { insight in insight.linked.compactMap { id in profile.insights.first { $0.id == id } } },
                                onOpen: { opened = $0 }
                            )
                        }
                    }
                    .id(effect)
                    .transition(.opacity)
                }
            }
        }
        .animation(.snappy, value: effect)
    }

    private func counts(_ insights: [CrossInsight]) -> [EffectFilter: Int] {
        var result: [EffectFilter: Int] = [.all: insights.count]
        for option in EffectFilter.allCases {
            if let chosen = option.effect { result[option] = insights.filter { $0.effect == chosen }.count }
        }
        return result
    }

    private func cards(_ items: [CrossInsight], in profile: CrossProfile, proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 10) {
            ForEach(items) { insight in
                ConnectionCard(
                    insight: insight,
                    linked: insight.linked.compactMap { id in profile.insights.first { $0.id == id } },
                    onOpen: { opened = $0 }
                )
                .id(insight.id)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
    }

    /// The source or pair the map is filtering by, with a way out.
    private var activeFilter: some View {
        let sources: [HealthSource]
        switch filter {
        case let .source(source): sources = [source]
        case let .pair(a, b): sources = [a, b]
        case .all: sources = []
        }
        return Button {
            withAnimation(.snappy) { filter = .all }
        } label: {
            HStack(spacing: 8) {
                SourceStack(sources: sources, size: 22)
                Text(sources.count == 1 ? "Everything touching \(sources[0].title)" : sources.map(\.title).joined(separator: " + "))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            .font(Typography.caption)
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.leading, 8)
            .padding(.trailing, 12)
            .frame(height: 40)
            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.8)), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filtered to \(sources.map(\.title).joined(separator: " and ")). Clear filter")
    }

    private var nothingHere: some View {
        Text("Nothing here for this filter yet.")
            .font(Typography.subtext)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.45)), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: Empty and Care+

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(Typography.cardTitle)
                .foregroundStyle(Theme.Metric.purple)
            Text("No connections yet")
                .font(Typography.cardTitle)
            Text("Add a lab report, a prescription or a symptom note. Connections show up once two of your sources have something to say about each other.")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 28, shadow: false)
    }

    /// Closes the explainer, then does the next thing once it's gone.
    private func after(_ next: @escaping @MainActor () -> Void) {
        explaining = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            next()
        }
    }

    /// You, under the map: how many connections use Edit profile and how much
    /// of it is filled in. Opens how you're read into the profile.
    private func youCard(_ profile: CrossProfile) -> some View {
        let person = UserProfile.current
        let count = profile.insights.filter(\.fromProfile).count
        let complete = person.answered == person.checklist.count
        return Button { explaining = .you } label: {
            HStack(spacing: 14) {
                ZStack {
                    ProgressRing(progress: person.completeness, lineWidth: 4, color: (photoTheme?.tone ?? Sky.myHealth.eyebrow), track: .white.opacity(0.7))
                    UserAvatar(size: 38)
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(count == 0 ? "You" : "You · \(count) connection\(count == 1 ? "" : "s")")
                        .font(Typography.subtext)
                    Text(complete
                         ? "Your conditions, allergies, family history and lifestyle are read against your records."
                         : "\(person.answered) of \(person.checklist.count) details. Add conditions, allergies, family history and sleep times to find more connections.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.7))
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(16)
            .adaptiveGlass(radius: 24, shadow: false)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityHint("Shows how your profile is read into the Health Profile")
    }

    /// Care+ answers questions with this whole profile behind it.
    /// "In this week's Health Edit": up to two of this week's magazine stories that this profile's own records point
    /// to, each with the record ("Your LDL on 12 Aug"), opening the magazine there. Nothing when none do, when no
    /// issue is kept, or with the magazine off. Worked out on this iPhone (`MagazineMatch`).
    @ViewBuilder private func magazineCard() -> some View {
        if AppConfig.shared.magazine, let issue = magazineIssue.flatMap(MagazineIssue.decode(data:)) {
            let match = MagazineMatch(notes: notes, documents: documents)
            let mine = Array(issue.stories.indices.compactMap { index in match.reason(for: issue.stories[index]).map { (index, $0) } }.prefix(2))
            if !mine.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("In this week's Health Edit", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
                        .padding(.bottom, 6)
                    ForEach(Array(mine.enumerated()), id: \.element.0) { position, item in
                        Button { openMagazine(item.0) } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "newspaper")
                                    .font(Typography.subtext)
                                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(issue.stories[item.0].headline)
                                        .font(Typography.subtext)
                                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Label("For you · \(item.1.text)", systemImage: "sparkles")
                                        .font(Typography.caption)
                                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                    .padding(.top, 4)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if position < mine.count - 1 {
                            Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.12)).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .adaptiveGlass(radius: 24, shadow: false)
            }
        }
    }

    private func careCard(_ profile: CrossProfile) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(Typography.subtext)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Theme.Card.myHealth, in: Circle())
                Text("Care+")
                    .font(Typography.eyebrow)
                    .eyebrowStyle()
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                SourceStack(sources: HealthSource.allCases, size: 26, ring: (photoTheme?.cream ?? Theme.ink), you: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Ask why it's happening")
                    .font(Typography.cardTitle)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Care+ answers with this whole profile: what you've told us about yourself, your sleep and steps, lab results, prescriptions, other notes and the connections above. Every answer shows the records it used.")
                    .font(Typography.subtext)
                    .foregroundStyle(.white.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("“Why do I keep getting headaches?”")
                .font(Typography.subtext)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.1)), in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 6, bottomTrailingRadius: 18, topTrailingRadius: 18, style: .continuous))
                .accessibilityHidden(true)
            AsyncButton(label: "Ask Care+", symbol: "arrow.up.right", tone: .white, ink: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                openCare(.profile(profile))
            }
            .frame(maxWidth: .infinity)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Theme.ink), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

// MARK: - Shared pieces

/// How each kind of connection looks.
struct EffectStyle {
    let title: String
    let heading: String
    let advice: String
    let symbol: String
    let color: Color

    init(_ effect: CrossInsight.Effect) {
        switch effect {
        case .helping:
            title = "Helping"; heading = "Working for you"; advice = "Keep going"
            symbol = "arrow.up.right"; color = Theme.good
        case .watch:
            title = "Watch"; heading = "Worth a closer look"; advice = "Worth raising with your doctor"
            symbol = "eye.fill"; color = Theme.Metric.orange
        case .neutral:
            title = "Context"; heading = "Good to know"; advice = "Good to know"
            symbol = "lightbulb.fill"; color = Theme.Metric.purple
        }
    }
}

/// "Watch −6", "Helping +8", "Context".
struct EffectTag: View {
    let effect: CrossInsight.Effect
    let points: Int

    var body: some View {
        let style = EffectStyle(effect)
        HStack(spacing: 4) {
            Image(systemName: style.symbol)
            Text(points == 0 ? style.title : "\(style.title) \(points > 0 ? "+" : "−")\(abs(points))")
        }
        .font(Typography.caption)
        .foregroundStyle(style.color)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(style.color.opacity(0.12), in: Capsule())
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(points == 0 ? style.title : "\(style.title), \(points > 0 ? "adds" : "takes") \(abs(points)) points")
    }
}

/// A linked connection as a full-width row: its effect colour, the whole title
/// (it wraps, never truncates) and a chevron.
struct ConnectionLinkRow: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let insight: CrossInsight
    var showsSources = false

    var body: some View {
        let style = EffectStyle(insight.effect)
        HStack(alignment: .center, spacing: 12) {
            if showsSources {
                SourceStack(sources: insight.sources, size: 26, you: insight.fromProfile)
            } else {
                Circle()
                    .fill(style.color)
                    .frame(width: 8, height: 8)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(insight.title)
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if showsSources {
                    Text(style.title)
                        .font(Typography.caption)
                        .foregroundStyle(style.color)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(Typography.caption)
                .fontWeight(.semibold)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(showsSources ? (photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.72)) : (photoTheme?.cream ?? Theme.ink).opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Overlapping source icons; `you` adds the person icon in lilac, for
/// connections that use Edit profile.
struct SourceStack: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let sources: [HealthSource]
    var size: CGFloat = 26
    var ring: Color = .white
    var you = false

    var body: some View {
        HStack(spacing: -size * 0.28) {
            ForEach(sources) { source in
                icon(source.symbol, color: source.color)
            }
            if you {
                icon("person.fill", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
            }
        }
        .accessibilityHidden(true)
    }

    private func icon(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(Typography.caption)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .overlay(Circle().strokeBorder(ring, lineWidth: 2))
    }
}

extension CrossInsight {
    /// "Labs × You", "Metrics × Symptoms".
    var sourceLine: String { (sources.map(\.short) + (fromProfile ? ["You"] : [])).joined(separator: " × ") }
    /// "Lab Reports × Your profile".
    var sourceTitles: String { (sources.map(\.title) + (fromProfile ? ["Your profile"] : [])).joined(separator: " × ") }
}

// MARK: - Map

/// The hero: the four sources at the corners, a line for each of the six pairs
/// (thicker with more connections; green when they help on balance, orange when
/// there's something to watch, purple for context, dotted when there's none),
/// and the score at the centre where every line meets. A number on a line
/// filters to that pair; a source filters to everything it touches. Below,
/// the totals; tapping Helping or Watch jumps to them.
private struct ProfileMap: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let profile: CrossProfile
    @Binding var filter: HealthProfileView.Filter
    let onShow: (HealthProfileView.EffectFilter) -> Void
    let onExplain: (ProfileExplainView.Subject) -> Void
    @State private var visible = true

    private struct Pair: Identifiable {
        let a: HealthSource
        let b: HealthSource
        var id: String { a.rawValue + b.rawValue }
    }

    private static let mapHeight: CGFloat = 320
    /// Where the back and front sources stand, from the top of the map.
    private static let backRow: CGFloat = 58
    private static let frontRow: CGFloat = 248
    private static let node: CGFloat = 52
    private static let medallion: CGFloat = 128

    private var pairs: [Pair] {
        let all = HealthSource.allCases
        var out: [Pair] = []
        for i in all.indices {
            for j in all.indices where j > i { out.append(Pair(a: all[i], b: all[j])) }
        }
        return out
    }

    private var bandColor: Color { Theme.scoreColor(profile.score) }

    /// On a photograph the card is dark glass: the dots add up on it and take colours lifted towards white. On the
    /// light sky they're laid over each other in the colours as they are.
    private var onDark: Bool { photoTheme != nil }
    private func dots(_ color: Color) -> Color { onDark ? DotKit.lifted(color) : color }

    var body: some View {
        let helping = profile.insights.filter { $0.effect == .helping }.count
        let watch = profile.insights.filter { $0.effect == .watch }.count
        let context = profile.insights.filter { $0.effect == .neutral }.count

        VStack(spacing: 0) {
            // Clay pieces with no base under them: tilt sideways and they turn together, then spring back
            // (the quest's physics).
            GeometryReader { geo in
                let size = geo.size
                ClayTiltStage(
                    size: size,
                    pivot: center(in: size)
                ) {
                    ground(size: size)
                } above: { place in
                    ZStack {
                        medallionView
                            .position(place(center(in: size), 16))
                        ForEach(pairs) { pair in badge(pair, size: size, place: place) }
                        ForEach(HealthSource.allCases) { source in
                            nodeView(source, size: size, place: place)
                        }
                    }
                    .frame(width: size.width, height: size.height)
                }
            }
            .frame(height: Self.mapHeight)

            Text("Tap the score, a source or a number to see how it's built")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .padding(.top, 4)

            Divider()
                .overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                .padding(.vertical, 16)

            HStack(spacing: 0) {
                stat("\(profile.insights.count)", label: "Connections", color: (photoTheme?.cream ?? Theme.ink), action: { onShow(.all) })
                Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 40)
                stat("\(helping)", label: "Helping", color: Theme.good, action: { onShow(.helping) })
                Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 40)
                stat("\(watch)", label: "To watch", color: Theme.Metric.orange, action: { onShow(.watch) })
                Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 40)
                stat("\(context)", label: "Context", color: Theme.Metric.purple, action: { onShow(.context) })
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 18)
        // The card's own glass (a black ground was tried on 7 Dec and taken off the same day).
        .adaptiveGlass(radius: 32)
        // The dots' clocks stop while the map is off screen.
        .environment(\.dotsPaused, !visible)
        .onScrollVisibilityChange(threshold: 0.05) { visible = $0 }
    }

    private func stat(_ value: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(value)
                    .font(Typography.numeral(28))
                    .foregroundStyle(color)
                Text(label)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows them below")
    }

    // MARK: Geometry

    private func isLeft(_ source: HealthSource) -> Bool { source == .metrics || source == .prescriptions }
    private func isTop(_ source: HealthSource) -> Bool { source == .metrics || source == .labs }

    /// Metrics top left, Labs top right, Prescriptions bottom left, Symptoms bottom right.
    /// Labels sit outside the nodes (above the top ones, below the bottom ones) so no line crosses them.
    private func point(_ source: HealthSource, in size: CGSize) -> CGPoint {
        let inset = Self.node / 2 + 10
        return CGPoint(
            x: isLeft(source) ? inset : size.width - inset,
            y: isTop(source) ? Self.backRow : Self.frontRow
        )
    }

    /// Where the diagonals meet: the score.
    private func center(in size: CGSize) -> CGPoint {
        let a = point(.metrics, in: size), b = point(.symptoms, in: size)
        return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    private func color(for insights: [CrossInsight]) -> Color {
        if insights.isEmpty { return (photoTheme?.soft ?? Theme.subtle).opacity(0.35) }
        let net = insights.reduce(0) { $0 + $1.points }
        if net > 0.5 { return Theme.good }
        if net < -0.5 { return Theme.Metric.orange }
        return Theme.Metric.purple
    }

    private func isSelected(_ pair: Pair) -> Bool { filter == .pair(pair.a, pair.b) }

    private func isLit(_ pair: Pair) -> Bool {
        switch filter {
        case .all: true
        case let .source(source): pair.a == source || pair.b == source
        case .pair: isSelected(pair)
        }
    }

    private func isLit(_ source: HealthSource) -> Bool {
        switch filter {
        case .all: true
        case let .source(chosen): chosen == source
        case let .pair(a, b): a == source || b == source
        }
    }

    // MARK: Pieces

    /// The connections, as design A draws them (7 Dec, chosen from three; they were clay rods, then rows of dots):
    /// streams of fine dots drifting between the sources, thicker and denser with more connections, in the
    /// connection's colour; a pair with none is a thin, faint stream in the light. They tilt together.
    private func ground(size: CGSize) -> some View {
        DotStreams(streams: pairs.map { pair in
            let insights = profile.insights(between: pair.a, and: pair.b)
            return DotStreams.Stream(
                from: point(pair.a, in: size), to: point(pair.b, in: size),
                color: insights.isEmpty ? (photoTheme?.cream ?? Theme.subtle) : dots(color(for: insights)),
                count: insights.count,
                strength: (isLit(pair) ? 1 : 0.25) * (insights.isEmpty ? 0.5 : 1))
        }, center: center(in: size), adds: onDark)
    }

    /// Diagonals meet behind the score, so their numbers sit just clear of it,
    /// nearer the first source.
    private func badgePoint(_ pair: Pair, size: CGSize) -> CGPoint {
        let from = point(pair.a, in: size), to = point(pair.b, in: size)
        let diagonal = from.x != to.x && from.y != to.y
        let t: CGFloat = diagonal ? 0.22 : 0.5
        return CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
    }

    @ViewBuilder
    private func badge(_ pair: Pair, size: CGSize, place: @escaping (CGPoint, CGFloat) -> CGPoint) -> some View {
        let insights = profile.insights(between: pair.a, and: pair.b)
        if !insights.isEmpty {
            let tint = color(for: insights)
            let selected = isSelected(pair)
            Button {
                onExplain(.pair(pair.a, pair.b))
            } label: {
                // The number on a small plain disc that breaks the stream (it was a clay bead).
                Text("\(insights.count)")
                    .font(Typography.caption)
                    .monospacedDigit()
                    .foregroundStyle(selected ? (photoTheme?.deep ?? .white) : dots(tint))
                    .frame(width: 26, height: 26)
                    .background {
                        Circle().fill(selected ? dots(tint) : (photoTheme.map { $0.deep.mix(with: .black, by: 0.25) } ?? .white))
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(isLit(pair) ? 1 : 0.35)
            .position(place(badgePoint(pair, size: size), 9))
            .accessibilityLabel("\(insights.count) connection\(insights.count == 1 ? "" : "s") between \(pair.a.title) and \(pair.b.title)")
            .accessibilityHint("Shows how they're connected")
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private var medallionView: some View {
        Button { onExplain(.score) } label: { medallionFace }
            .buttonStyle(CardButtonStyle())
            .accessibilityHint("Shows how your score is built")
    }

    private var medallionFace: some View {
        ZStack {
            // Design A (7 Dec; it was a disc of white clay with a raised ring): no disc. The streams fade out before
            // they reach it, and the score is a band of fine dots circling the number, dense and bright as far round
            // as the score, sparse past it.
            DotBand(progress: Double(profile.score) / 100, color: dots(bandColor), adds: onDark)
            VStack(spacing: 0) {
                CountUpText(value: profile.score, size: 40)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                Text(profile.band)
                    .font(Typography.caption)
                    .foregroundStyle(dots(bandColor))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
            }
            .frame(width: Self.medallion - 44)
        }
        .frame(width: Self.medallion, height: Self.medallion)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Health score \(profile.score) out of 100, \(profile.band)")
    }

    private func nodeView(_ source: HealthSource, size: CGSize, place: @escaping (CGPoint, CGFloat) -> CGPoint) -> some View {
        let center = point(source, in: size)
        let selected = filter == .source(source)
        let count = profile.insights.filter { $0.touches(source) }.count
        let left = isLeft(source), top = isTop(source)
        let labelWidth: CGFloat = 150

        return ZStack {
            Button {
                onExplain(.source(source))
            } label: {
                Image(systemName: source.symbol)
                    .font(Typography.button)
                    .foregroundStyle(.white)
                    .shadow(color: clayShade(source.color, -0.4).opacity(0.6), radius: 0, y: 1.5)
                    .frame(width: Self.node, height: Self.node)
                    .background { DotSphere(color: dots(source.color), size: Self.node + 4, turn: Double(source.title.count), adds: onDark) }
                    .background {
                        if selected {
                            Circle().stroke(source.color.opacity(0.3), lineWidth: 6).padding(-7)
                        }
                    }
                    .scaleEffect(selected ? 1.06 : 1)
                    .opacity(isLit(source) ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .position(place(center, 12))
            .accessibilityLabel("\(source.title), \(count) connection\(count == 1 ? "" : "s")")
            .accessibilityHint("Shows what it reads and how it connects")
            .accessibilityAddTraits(selected ? .isSelected : [])

            // Label outside the node, aligned to its outer edge.
            HStack(spacing: 5) {
                Text(source.short)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                Text("\(count)")
                    .font(Typography.caption)
                    .monospacedDigit()
                    .foregroundStyle(source.color)
            }
            .lineLimit(1)
            .fixedSize()
            .frame(width: labelWidth, alignment: left ? .leading : .trailing)
            // Above the back sources, below the front ones (clear of the puck's side).
            .position(place(CGPoint(
                x: left ? center.x - Self.node / 2 + labelWidth / 2 : center.x + Self.node / 2 - labelWidth / 2,
                y: center.y + (top ? -(Self.node / 2 + 14) : Self.node / 2 + 20)
            ), 12))
            .opacity(isLit(source) ? 1 : 0.45)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Connection carousel

/// Watch, Helping and Context as a carousel: one whole card on screen at a time, at its full length;
/// swipe left or right for the next. Page dots in the kind's colour and "2 of 6" under it.
private struct ConnectionCarousel: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let items: [CrossInsight]
    let tint: Color
    let linked: (CrossInsight) -> [CrossInsight]
    let onOpen: (CrossInsight) -> Void

    @State private var current: CrossInsight.ID?
    /// Each card's own height, so the carousel is as tall as the card in view (no gap under a short one).
    @State private var heights: [CrossInsight.ID: CGFloat] = [:]

    init(items: [CrossInsight], tint: Color, linked: @escaping (CrossInsight) -> [CrossInsight], onOpen: @escaping (CrossInsight) -> Void) {
        self.items = items
        self.tint = tint
        self.linked = linked
        self.onOpen = onOpen
    }

    var body: some View {
        let shown = current ?? items.first?.id
        let index = items.firstIndex { $0.id == shown } ?? 0
        VStack(spacing: 12) {
            ScrollView(.horizontal) {
                // The carousel is exactly as wide as one card and clips, so the next card is never
                // on screen until you swipe.
                HStack(alignment: .top, spacing: 16) {
                    ForEach(items) { insight in
                        // One whole card on screen at a time, at its full length, exactly as on All.
                        ConnectionCard(insight: insight, linked: linked(insight), onOpen: onOpen)
                            .containerRelativeFrame(.horizontal)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[insight.id] = $0 }
                            .id(insight.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $current)
            .scrollIndicators(.hidden)
            // As tall as the card in view, so the dots sit right under it.
            .frame(height: shown.flatMap { heights[$0] }, alignment: .top)
            .clipped()
            .animation(.snappy, value: shown.flatMap { heights[$0] })
            .sensoryFeedback(.selection, trigger: current)

            if items.count > 1 {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(items) { insight in
                            Capsule()
                                .fill(insight.id == shown ? tint : Theme.Metric.track)
                                .frame(width: insight.id == shown ? 16 : 6, height: 6)
                        }
                    }
                    Text("\(index + 1) of \(items.count)")
                        .font(Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                .frame(maxWidth: .infinity)
                .animation(.snappy, value: shown)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Connection \(index + 1) of \(items.count)")
            }
        }
    }
}

// MARK: - Connection card

/// One connection: the sources it joins, whether it helps, needs watching or is
/// context (with the score points it moves), the finding and the numbers behind
/// it, then up to two linked connections as full rows. Tapping the card opens its
/// detail with charts; tapping a linked row opens that one.
private struct ConnectionCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let insight: CrossInsight
    let linked: [CrossInsight]
    let onOpen: (CrossInsight) -> Void
    /// In a carousel the cards all take the tallest one's height, with the footer at the bottom.
    var fills = false

    private static let linkedShown = 2

    var body: some View {
        let points = Int(insight.points.rounded())
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                SourceStack(sources: insight.sources, size: 28, you: insight.fromProfile)
                Text(insight.sourceLine)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                EffectTag(effect: insight.effect, points: points)
            }

            Text(insight.title)
                .font(Typography.button)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            Text(insight.detail)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            CareTakeView(topic: .connection(insight))
                .padding(.top, 14)

            if !linked.isEmpty {
                Rectangle()
                    .fill((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                    .frame(height: 1)
                    .padding(.top, 16)
                Label("Linked to", systemImage: "link")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .padding(.top, 14)
                VStack(spacing: 6) {
                    ForEach(linked.prefix(Self.linkedShown)) { other in
                        Button { onOpen(other) } label: {
                            ConnectionLinkRow(insight: other)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens that connection")
                    }
                }
                .padding(.top, 8)
            }

            if fills { Spacer(minLength: 0) }

            HStack(spacing: 6) {
                if insight.showsSampleLabel {
                    Label("Sample metrics", systemImage: "waveform.path.ecg")
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                Spacer(minLength: 4)
                Text(linked.count > Self.linkedShown ? "\(linked.count - Self.linkedShown) more linked · Details" : "Charts and details")
                Image(systemName: "chevron.right")
            }
            .font(Typography.caption)
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.top, 14)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.72)), in: shape)
        .contentShape(shape)
        .onTapGesture { onOpen(insight) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open details") { onOpen(insight) }
    }
}

/// The Health Profile's two places along the bottom: **Overview** (the map and the connections) and **Twin** (the
/// digital twin, full screen). The app's floating navbar, made as `AppNavBar` is: the place showing is a pill with
/// its icon and name, the other just its icon; the pill slides across with a spring and a selection haptic.
/// See DESIGN.md › Overall Health Profile › Overview | Twin.
private struct ProfileNavBar: View {
    @Binding var selection: HealthProfileView.Pane
    /// The photograph the screen stands on (or the twin's own dark ground): the bar is its smoked glass with a pill
    /// in its light. Nil: the white glass with the ink pill.
    var photo: PhotoTheme?

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 6) {
            item(.overview, "Overview", symbol: "point.3.connected.trianglepath.dotted")
            item(.twin, "Twin", symbol: "figure.stand")
        }
        .animation(.spring(duration: 0.42, bounce: 0.16), value: selection)
        .padding(.horizontal, 8)
        .frame(height: 64)
        .fixedSize(horizontal: true, vertical: false)
        .background {
            if let photo {
                Color.clear.photoGlassCapsule(photo)
            } else {
                Capsule()
                    .fill(.white.opacity(0.55))
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.75), lineWidth: 1))
                    .shadow(color: Theme.ink.opacity(0.16), radius: 20, y: 14)
            }
        }
        // Only as wide as its items, centred.
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Health Profile views")
    }

    private func item(_ value: HealthProfileView.Pane, _ title: String, symbol: String) -> some View {
        let on = selection == value
        return Button {
            guard !on else { return }
            withAnimation(.easeInOut(duration: 0.3)) { selection = value }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(Typography.subtext)
                if on {
                    Text(title)
                        .font(Typography.caption)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
                }
            }
            .foregroundStyle(photo.map { on ? $0.deep : $0.cream.opacity(0.72) } ?? (on ? .white : Theme.ink.opacity(0.55)))
            .padding(.horizontal, on ? 18 : 16)
            .frame(height: 48)
            .background {
                if on {
                    Capsule()
                        .fill(photo?.cream ?? Theme.ink)
                        .matchedGeometryEffect(id: "pill", in: namespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }
}
