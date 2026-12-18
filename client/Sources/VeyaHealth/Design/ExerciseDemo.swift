import ImageIO
import SwiftUI

/// The exercise demos: a sculpted clay figure (male or female, from the user's gender) doing the movement on its
/// equipment, the working muscle in red, rendered in Blender (`client/scripts/exercises/`) as a looping animated WebP
/// on black, shown on a black panel. `Resources/Exercises/<slug>-<male|female>.webp`, 900 x 1200 (the drawer's
/// panel is 945 x 1260 pixels on a 3x phone; the loops were 450 x 600 until 7 Dec), 24 frames a second.
enum ExerciseDemos {
    struct Demo: Hashable {
        /// The loop's name in Resources/Exercises, without the figure: `<slug>-male.webp`, `<slug>-female.webp`.
        let slug: String
        /// What it works, in the order they work.
        let muscles: [String]
        /// How to do it, a line a step.
        let steps: [String]

        /// The loop for the user's figure; the male one if there's no female loop (yet).
        func file(for gender: Gender) -> String {
            let own = "\(slug)-\(gender.rawValue)"
            if Bundle.main.url(forResource: own, withExtension: "webp") != nil { return own }
            return "\(slug)-male"
        }
    }

    private static func d(_ slug: String, _ muscles: [String], _ steps: [String]) -> Demo {
        Demo(slug: slug, muscles: muscles, steps: steps)
    }

    /// By the exercise's name (case and spacing don't matter). The gym set (6 Dec): 23 machine, cable and Smith
    /// machine exercises, each made from a reference video of its form. A plan's exercise shows a demo when its
    /// name is one of these.
    static let all: [String: Demo] = [
        // Chest
        "smith machine bench press": d("smith-bench-press", ["Chest", "Front shoulders", "Triceps"], [
            "Lie with your eyes under the bar, feet flat, shoulders pulled down and back.",
            "Grip a little wider than your shoulders, wrists straight over your elbows.",
            "Lower the bar to your lower chest with your elbows tucked, not flared.",
            "Press up until your arms are long, without your shoulders lifting off the bench.",
        ]),
        "smith machine incline press": d("smith-incline-press", ["Upper chest", "Front shoulders", "Triceps"], [
            "Set the bench to a low incline and sit back with your shoulders down against the pad.",
            "Wrap your thumbs round the bar and keep your wrists straight over your elbows.",
            "Lower the bar to your upper chest with your elbows a little tucked.",
            "Press straight up until your arms are long, then lower under control.",
        ]),
        "pec deck": d("pec-deck", ["Chest", "Front shoulders"], [
            "Sit tall with your back on the pad and your shoulders down and back.",
            "Hold the handles with your arms out to the sides and a soft bend in your elbows.",
            "Bring your hands together in front of your chest in a wide arc and squeeze.",
            "Open slowly until your hands are level with your chest, no further.",
        ]),
        // Back
        "lat pulldown": d("lat-pulldown", ["Lats", "Biceps", "Rear shoulders"], [
            "Sit with your thighs locked under the pad and take a wide overhand grip.",
            "Start with your arms long, then pull your shoulders down first.",
            "Drive your elbows down until the bar reaches the top of your chest, leaning back only slightly.",
            "Let the bar rise under control until your arms are long again.",
        ]),
        "seated cable row": d("seated-cable-row", ["Lats", "Traps", "Rear shoulders"], [
            "Sit tall with your feet on the plate and a soft bend in your knees.",
            "Reach forward from the shoulders with your back straight.",
            "Pull the handle to your stomach, elbows close, squeezing your shoulder blades together.",
            "Let your arms go long again without rounding or rocking your back.",
        ]),
        "back extension": d("back-extension", ["Lower back", "Glutes", "Hamstrings"], [
            "Set the pad just below your hips, heels under the rollers, hands by your head.",
            "Hinge forward at the hips with your back flat.",
            "Squeeze your glutes and rise until your body is one straight line.",
            "Stop there: don't arch past straight. Lower slowly.",
        ]),
        // Shoulders
        "machine shoulder press": d("shoulder-press-machine", ["Front shoulders", "Side shoulders", "Triceps"], [
            "Sit with your back on the pad and the handles at ear height.",
            "Keep your wrists straight, forearms upright and elbows a little in front of you.",
            "Press up until your arms are long but not locked, shoulders staying down.",
            "Lower under control to ear height.",
        ]),
        "cable lateral raise": d("cable-lateral-raise", ["Side shoulders"], [
            "Set the pulley at hand height and stand side-on, the cable crossing in front of you to your far hand.",
            "Keep a soft elbow and your shoulder down.",
            "Raise your arm out to the side, a little in front of your body, until your hand is level with your shoulder.",
            "Lower slowly, then repeat on the other side.",
        ]),
        "reverse pec deck": d("reverse-pec-deck", ["Rear shoulders"], [
            "Sit facing the machine with your chest on the pad and the handles at shoulder height.",
            "Start with your arms long in front of you and a soft bend in your elbows.",
            "Sweep your arms out wide and back until they are in line with your shoulders.",
            "Return slowly without shrugging.",
        ]),
        // Arms
        "cable biceps curl": d("cable-biceps-curl", ["Biceps", "Brachialis"], [
            "Stand close to the low pulley and hold the bar underhand, hands shoulder-width.",
            "Keep your shoulders down and your upper arms locked by your sides.",
            "Curl the bar up to the front of your shoulders.",
            "Lower all the way until your arms are long.",
        ]),
        "rope hammer curl": d("rope-hammer-curl", ["Brachialis", "Forearms", "Biceps"], [
            "Hold the rope on the low pulley with your palms facing each other, thumbs up.",
            "Stand tall with your elbows by your sides.",
            "Curl until your hands are in front of your chest, elbows staying put.",
            "Lower until your arms are nearly straight.",
        ]),
        "machine preacher curl": d("preacher-curl-machine", ["Biceps", "Brachialis"], [
            "Sit with your chest against the pad and the backs of your upper arms flat on it.",
            "Hold the handles underhand, elbows in line with your shoulders, wrists straight.",
            "Curl up until your forearms are upright and squeeze.",
            "Lower slowly until your arms are almost long.",
        ]),
        "cable triceps pushdown": d("cable-triceps-pushdown", ["Triceps"], [
            "Hold the bar on the high pulley overhand and lean forward slightly from the hips.",
            "Pin your elbows by your sides, shoulders down, wrists straight.",
            "Press down until your arms are straight: only your forearms move.",
            "Let the bar rise until your forearms are just above level.",
        ]),
        "overhead cable triceps extension": d("overhead-cable-triceps-extension", ["Triceps"], [
            "Face away from the pulley in a split stance, leaning forward with a straight back.",
            "Hold the rope behind your head with your elbows tucked in and pointing forward.",
            "Straighten your arms overhead without your elbows flaring.",
            "Lower the rope behind your head again for a full stretch.",
        ]),
        // Legs
        "leg press": d("leg-press", ["Quads", "Glutes"], [
            "Sit back with your hips, back and head on the pads and your hands on the handles.",
            "Place your feet shoulder-width in the middle of the plate, toes a little out.",
            "Lower until your knees are bent just past a right angle, hips staying on the seat.",
            "Press until your legs are long but not locked.",
        ]),
        "leg extension": d("leg-extension", ["Quads"], [
            "Sit back against the pad with your knees at the edge of the seat, in line with the pivot.",
            "Rest the roller on the front of your shins just above the ankles and hold the handles.",
            "Straighten your knees until your legs are long, and pause.",
            "Lower under control to a right angle.",
        ]),
        "smith machine romanian deadlift": d("smith-romanian-deadlift", ["Hamstrings", "Glutes", "Lower back"], [
            "Stand with your feet hip-width under the bar and hold it just outside your legs.",
            "Keep your knees soft and your back flat.",
            "Push your hips straight back, the bar close to your legs, until it is below your knees.",
            "Drive your hips forward to stand tall.",
        ]),
        "lying leg curl": d("lying-leg-curl", ["Hamstrings"], [
            "Lie face down with your knees just past the edge of the pad, in line with the pivot.",
            "Rest the roller on the back of your legs just above the heels and hold the handles.",
            "Curl your heels up towards your hips without your hips lifting.",
            "Lower slowly until your legs are long.",
        ]),
        "hip abduction machine": d("hip-abduction-machine", ["Glutes", "Outer hips"], [
            "Sit with the pads on the outside of your knees and your feet on the rests.",
            "Hold the handles and tip forward a little from the hips with a flat back.",
            "Press your knees apart as far as your hips allow, and pause.",
            "Bring them back slowly without letting the weights drop.",
        ]),
        "cable glute kickback": d("cable-glute-kickback", ["Glutes"], [
            "Strap the low cable to one ankle, face the machine and hold on.",
            "Hinge forward from the hips with a flat back and a soft standing knee.",
            "Drive the strapped leg back and up from the hip, squeezing the glute, without arching your lower back.",
            "Bring it forward slowly, then repeat on the other side.",
        ]),
        "seated calf raise": d("seated-calf-raise", ["Calves"], [
            "Sit with your knees under the pads and the balls of your feet on the bar, heels free.",
            "Let your heels sink for a full stretch.",
            "Rise as high as you can onto the balls of your feet, and pause.",
            "Lower slowly: the whole range, every rep.",
        ]),
        // Core
        "cable crunch": d("cable-crunch", ["Abs"], [
            "Kneel under the high pulley and hold the rope by your head.",
            "Keep your hips stacked over your knees: they don't sit back.",
            "Curl your ribs down towards your hips by rounding your spine, elbows towards your knees.",
            "Uncurl until you are tall again, without pulling with your arms.",
        ]),
        "captain's chair knee raise": d("captains-chair-knee-raise", ["Abs", "Hip flexors"], [
            "Rest your forearms on the pads, hold the handles and keep your back against the pad.",
            "Press your shoulders down so you hang tall.",
            "Raise your knees to hip height or a little higher without swinging, and pause.",
            "Lower your legs slowly until they hang long.",
        ]),
    ]

    /// The demo for a plan's exercise, if its loop is in the app (an entry whose loop hasn't been added yet shows
    /// no play button rather than an empty panel).
    static func demo(for name: String) -> Demo? {
        guard let demo = all[name.lowercased().trimmingCharacters(in: .whitespaces)],
              Bundle.main.url(forResource: "\(demo.slug)-male", withExtension: "webp") != nil else { return nil }
        return demo
    }
}

/// Plays a demo: the WebP's frames in a loop at 24 a second, decoded one at a time (never the whole film in
/// memory). Reduce Motion: one still frame at the top of the movement. Off screen: paused.
struct ExerciseDemoPlayer: View {
    let file: String

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var source: ExerciseFrames?
    @State private var shown = false

    var body: some View {
        Group {
            if let source {
                TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduce || !shown)) { timeline in
                    let index = reduce ? source.count / 3 : Int(timeline.date.timeIntervalSinceReferenceDate * 24) % max(source.count, 1)
                    if let frame = source.frame(index) {
                        Image(decorative: frame, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                    }
                }
            } else {
                Color.clear
            }
        }
        .accessibilityHidden(true)
        .onAppear {
            shown = true
            if source == nil { source = ExerciseFrames(file: file) }
        }
        .onDisappear { shown = false }
    }
}

/// The WebP's frames, decoded on demand; the last frame kept so a redraw at the same moment costs nothing.
@MainActor
final class ExerciseFrames {
    private let source: CGImageSource
    let count: Int
    private var lastIndex = -1
    private var lastFrame: CGImage?

    init?(file: String) {
        guard let url = Bundle.main.url(forResource: file, withExtension: "webp"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        self.source = source
        count = CGImageSourceGetCount(source)
    }

    func frame(_ index: Int) -> CGImage? {
        if index == lastIndex { return lastFrame }
        lastIndex = index
        lastFrame = CGImageSourceCreateImageAtIndex(source, index, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        return lastFrame
    }
}

/// An exercise's drawer (AHEAD-style, in Veya's look), up from the bottom when its row's arrow is tapped: its
/// name, this week's sets and the plan's note, then its demo on a black panel, what it works and how to do it,
/// step by step. An exercise with no demo gets what it's for and how to do it in words (`ExerciseGuides`, which has
/// one for every exercise), at half height and pulled up for more.
struct ExerciseDemoSheet: View {
    let name: String
    /// This week's sets, reps or time, as on the row.
    var detail: String? = nil
    /// The plan's note for it (an easier version, a cue).
    var note: String? = nil
    /// Its demo, if one is in the app.
    let demo: ExerciseDemos.Demo?

    @Environment(\.photoTheme) private var photoTheme
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Text(name)
                        .font(Typography.heading)
                        .foregroundStyle(photoTheme?.cream ?? Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 12)
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(Typography.subtext)
                            .foregroundStyle(photoTheme?.cream ?? Theme.ink)
                            .frame(width: 40, height: 40)
                            .background((photoTheme?.cream ?? Theme.ink).opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                if let detail {
                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle(photoTheme?.tone ?? Theme.subtle)
                        .padding(.top, 6)
                }
                if let note {
                    Text(note)
                        .font(Typography.subtext)
                        .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
                if let demo {
                    // The loop is rendered on black; the panel is that black, so it reads as one picture.
                    ExerciseDemoPlayer(file: demo.file(for: Gender(rawValue: genderRaw) ?? .male))
                        .aspectRatio(3 / 4, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 420)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .padding(.top, 12)
                    HStack(spacing: 8) {
                        Circle().fill(Color(red: 0.86, green: 0.22, blue: 0.16)).frame(width: 7, height: 7)   // the figure's red
                        Text("Works " + demo.muscles.joined(separator: " · ").lowercased())
                            .font(Typography.caption)
                            .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                    }
                    .padding(.top, 10)
                    howTo(demo.steps)
                } else {
                    // No figure for this one: what it's for and how to do it, in words.
                    let guide = ExerciseGuides.guide(for: name)
                    Text(guide.purpose)
                        .font(Typography.caption)
                        .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                    howTo(guide.steps)
                }
            }
            .padding(24)
        }
        .scrollIndicators(.hidden)
        .photoSheet(photoTheme)
        .presentationDetents(demo != nil ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// "How to" and its numbered steps.
    @ViewBuilder private func howTo(_ steps: [String]) -> some View {
        Eyebrow("How to", color: photoTheme?.tone ?? Theme.subtle)
            .padding(.top, 22)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(i + 1)")
                        .font(Typography.caption)
                        .foregroundStyle(photoTheme?.deep ?? .white)
                        .frame(width: 22, height: 22)
                        .background(photoTheme?.cream ?? Theme.ink, in: Circle())
                    Text(step)
                        .font(Typography.subtext)
                        .foregroundStyle(photoTheme?.cream ?? Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.top, 10)
    }
}
