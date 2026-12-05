import ImageIO
import SwiftUI

/// The exercise demos: a sculpted clay figure (male or female, from the user's gender) doing the movement on its
/// equipment, the working muscle in red, rendered in Blender (`client/scripts/exercises/`) as a looping animated WebP
/// on black, shown on a black panel. `Resources/Exercises/<slug>-<male|female>.webp`, 450 x 600, 24 frames a second.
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

    /// By the exercise's name as the plans write it (case and spacing don't matter).
    static let all: [String: Demo] = {
        var m: [String: Demo] = [
            "biceps curl (cable)": d("biceps-curl-cable", ["Biceps", "Forearms"], [
                "Stand facing a low pulley with a straight bar, feet hip-width apart.",
                "Take the bar underhand, hands shoulder-width, arms long.",
                "Keep your elbows pinned to your sides and curl the bar to your shoulders.",
                "Squeeze for a moment, then lower it slowly until your arms are straight.",
            ]),
            "bodyweight squat": d("bodyweight-squat", ["Quads", "Glutes", "Adductors"], [
                "Stand with your feet a little wider than your hips, toes turned slightly out.",
                "Sit your hips back and down, chest up, arms reaching forward for balance.",
                "Go down until your thighs are about level, knees in line with your toes.",
                "Push through your whole foot to stand back up.",
            ]),
            "box squat to a bench": d("box-squat-to-a-bench", ["Quads", "Glutes", "Adductors"], [
                "Stand just in front of a bench, feet a little wider than your hips.",
                "Sit your hips back and down until they lightly touch the bench.",
                "Pause without relaxing onto it.",
                "Drive through your feet to stand up tall.",
            ]),
            "goblet squat": d("goblet-squat", ["Quads", "Glutes", "Adductors"], [
                "Hold one dumbbell upright against your chest, elbows pointing down.",
                "Feet a little wider than your hips, toes slightly out.",
                "Squat down between your knees, keeping your chest tall.",
                "Stand back up, pushing through your whole foot.",
            ]),
            "leg press": d("leg-press", ["Quads", "Glutes"], [
                "Sit with your back flat against the pad, feet hip-width in the middle of the platform.",
                "Release the safety and lower the platform until your knees bend to about 90 degrees.",
                "Press it away until your legs are straight, without locking your knees.",
                "Keep your lower back on the pad the whole time.",
            ]),
            "glute bridge": d("glute-bridge", ["Glutes", "Hamstrings"], [
                "Lie on your back, knees bent, feet flat and hip-width apart.",
                "Squeeze your glutes and lift your hips until knees, hips and shoulders are in a line.",
                "Pause at the top.",
                "Lower slowly back to the floor.",
            ]),
            "romanian deadlift": d("romanian-deadlift", ["Hamstrings", "Glutes", "Lower back"], [
                "Stand tall holding the dumbbells in front of your thighs, knees soft.",
                "Push your hips back and hinge forward with a flat back.",
                "Let the weights slide down close to your legs to about mid-shin.",
                "Drive your hips forward to stand back up.",
            ]),
            "hip thrust": d("hip-thrust", ["Glutes", "Hamstrings"], [
                "Sit with your upper back against the edge of a bench, a dumbbell across your hips.",
                "Feet flat and hip-width, knees bent.",
                "Drive through your heels and lift your hips until your body is level from knees to shoulders.",
                "Keep your chin tucked, pause, then lower slowly.",
            ]),
            "incline push-up": d("incline-push-up", ["Chest", "Triceps", "Shoulders"], [
                "Put your hands on a bench, a little wider than your shoulders.",
                "Walk your feet back until your body is in one straight line.",
                "Lower your chest towards the bench edge, elbows about 45 degrees from your body.",
                "Press back up.",
            ]),
            "push-up": d("push-up", ["Chest", "Triceps", "Shoulders"], [
                "Hands on the floor a little wider than your shoulders, body in one straight line.",
                "Lower your chest to just above the floor, elbows about 45 degrees from your body.",
                "Keep your hips in line with your shoulders.",
                "Press back up until your arms are straight.",
            ]),
            "dumbbell floor press": d("dumbbell-floor-press", ["Chest", "Triceps", "Shoulders"], [
                "Lie on your back with your knees bent, a dumbbell in each hand.",
                "Rest your upper arms on the floor at about 45 degrees, forearms pointing up.",
                "Press the dumbbells up over your chest until your arms are straight.",
                "Lower until your elbows touch the floor.",
            ]),
            "chest press machine": d("chest-press-machine", ["Chest", "Triceps", "Shoulders"], [
                "Set the seat so the handles are level with the middle of your chest.",
                "Sit with your back against the pad and hold the handles.",
                "Press forward until your arms are straight but not locked.",
                "Let the handles come back slowly.",
            ]),
            "prone y-t raise": d("prone-y-t-raise", ["Upper back", "Rear shoulders"], [
                "Lie face down, forehead just off the floor, arms overhead.",
                "Thumbs up, lift your straight arms into a Y and lower them.",
                "Then lift them out to the sides into a T and lower.",
                "Squeeze your shoulder blades together on each lift.",
            ]),
            "band pull-apart": d("band-pull-apart", ["Rear shoulders", "Upper back"], [
                "Hold a light band in front of you at shoulder height, arms straight.",
                "Pull the band apart until it touches your chest.",
                "Squeeze your shoulder blades together.",
                "Return slowly, keeping some tension in the band.",
            ]),
            "one-arm dumbbell row": d("one-arm-dumbbell-row", ["Lats", "Upper back", "Rear shoulders"], [
                "Put one knee and the same-side hand on a bench, back flat.",
                "Hold the dumbbell with the other arm hanging long.",
                "Pull it up towards your hip, elbow close to your body.",
                "Lower until your arm is straight. Do the same on the other side.",
            ]),
            "seated cable row": d("seated-cable-row", ["Lats", "Upper back", "Rear shoulders"], [
                "Sit tall with your feet on the footplate and knees soft.",
                "Hold the handle at arm's length.",
                "Pull it to your lower ribs, elbows close, shoulder blades squeezing.",
                "Reach forward until your arms are long, back still straight.",
            ]),
            "lat pulldown": d("lat-pulldown", ["Lats", "Biceps", "Rear shoulders"], [
                "Sit with your thighs under the pads, hands wider than your shoulders on the bar.",
                "Lean back slightly and pull the bar to the top of your chest.",
                "Drive your elbows down and back.",
                "Let the bar rise slowly until your arms are long.",
            ]),
            "reverse lunge": d("reverse-lunge", ["Quads", "Glutes"], [
                "Stand tall, feet hip-width apart.",
                "Step one foot back and lower until your back knee is just above the floor.",
                "Keep your front knee over your ankle.",
                "Push through your front heel to step back up. Do the same on the other side.",
            ]),
            "step-up onto a low step": d("step-up-onto-a-low-step", ["Quads", "Glutes"], [
                "Put one foot flat on a low step.",
                "Push through that heel to stand up tall on the step.",
                "Bring the other foot up beside it.",
                "Step down with the same leg first. Do the same on the other side.",
            ]),
            "standing side bend": d("standing-side-bend", ["Obliques"], [
                "Stand with your feet hip-width apart, one arm reaching overhead.",
                "Bend sideways from your waist, sliding the other hand down the outside of your leg.",
                "Keep your hips still.",
                "Come back up and switch sides.",
            ]),
            "plank": d("plank", ["Abs", "Obliques"], [
                "Forearms on the floor, elbows under your shoulders.",
                "Lift your body into one straight line from head to heels.",
                "Brace your abs and keep your hips level.",
                "Hold and keep breathing.",
            ]),
            "bird dog": d("bird-dog", ["Lower back", "Glutes", "Abs"], [
                "Start on your hands and knees, hands under shoulders, knees under hips.",
                "Reach one arm forward and the opposite leg back until both are level with your body.",
                "Keep your hips square and your back still.",
                "Return and switch sides.",
            ]),
            "dead bug": d("dead-bug", ["Abs"], [
                "Lie on your back, arms straight up, hips and knees bent to 90 degrees.",
                "Lower one arm overhead and the opposite leg out long.",
                "Keep your lower back on the floor.",
                "Return and switch sides.",
            ]),
            "pallof press": d("pallof-press", ["Obliques", "Abs"], [
                "Stand side-on to a cable at chest height, handle held at the middle of your chest.",
                "Press the handle straight out in front of you.",
                "Don't let your body twist towards the cable.",
                "Bring it back to your chest. Do the same facing the other way.",
            ]),
            "wall angel": d("wall-angel", ["Upper back", "Rear shoulders"], [
                "Stand with your back, head and hips against a wall.",
                "Raise your arms into a goalpost shape, backs of your arms on the wall.",
                "Slide your arms up overhead, keeping contact with the wall.",
                "Slide them back down.",
            ]),
            "lateral raise": d("lateral-raise", ["Side shoulders"], [
                "Stand with a dumbbell at each side, elbows slightly bent.",
                "Raise your arms out to the sides to shoulder height, leading with your elbows.",
                "Pause briefly.",
                "Lower slowly.",
            ]),
            "dumbbell shoulder press": d("dumbbell-shoulder-press", ["Shoulders", "Triceps"], [
                "Hold the dumbbells at shoulder height, palms forward, elbows under your wrists.",
                "Press straight up until your arms are long overhead.",
                "Keep your ribs down; don't arch your back.",
                "Lower back to your shoulders.",
            ]),
            "march in place": d("march-in-place", ["Hip flexors", "Quads", "Calves"], [
                "Stand tall.",
                "March in place, lifting each knee to about hip height.",
                "Swing the opposite arm forward with each step.",
                "Keep an easy, steady rhythm.",
            ]),
            "arm circles and leg swings": d("arm-circles-and-leg-swings", ["Shoulders", "Hips"], [
                "Hold your arms out to the sides and make small circles, then bigger ones.",
                "Then stand on one leg, holding something steady if you need to.",
                "Swing the other leg forward and back, relaxed, in a comfortable range.",
                "Do the same with the other leg.",
            ]),
            "cat–cow": d("cat-cow", ["Spine", "Lower back", "Abs"], [
                "Start on your hands and knees.",
                "Breathe out and round your back up towards the ceiling, head dropping.",
                "Breathe in and let your belly sink, chest forward, eyes slightly up.",
                "Move slowly between the two.",
            ]),
            "child's pose": d("childs-pose", ["Back", "Lats", "Hips"], [
                "Kneel and sit back towards your heels.",
                "Fold forward and reach your arms long on the floor.",
                "Rest your forehead down.",
                "Breathe slowly into your back.",
            ]),
            "cat–cow and child's pose": d("cat-cow-and-childs-pose", ["Spine", "Back", "Hips"], [
                "On your hands and knees, breathe out and round your back up.",
                "Breathe in and let your belly sink, chest forward.",
                "Repeat slowly a few times.",
                "Then sit back towards your heels and rest with your arms long in front.",
            ]),
            "thoracic rotation": d("thoracic-rotation", ["Upper back", "Obliques"], [
                "Start on your hands and knees, one hand behind your head.",
                "Turn your chest open, elbow towards the ceiling, eyes following.",
                "Turn back down, elbow towards your other wrist.",
                "Do the same on the other side.",
            ]),
            "hip flexor stretch": d("hip-flexor-stretch", ["Hip flexors", "Quads"], [
                "Kneel on one knee, the other foot flat in front, knee over the ankle.",
                "Tuck your pelvis under and ease your hips forward.",
                "Reach the arm on the kneeling side up overhead.",
                "Hold, breathing, then switch sides.",
            ]),
            "hamstring and hip flexor stretch": d("hamstring-and-hip-flexor-stretch", ["Hamstrings", "Hip flexors"], [
                "Put one heel forward on the floor, toes up, knee straight.",
                "Soften the back knee and hinge forward from your hips with a flat back.",
                "Then kneel on one knee and ease your hips forward for the front of the hip.",
                "Hold each, breathing, and do both sides.",
            ]),
            "side-lying clam": d("side-lying-clam", ["Glutes", "Outer hips"], [
                "Lie on one side, head on your lower arm, hips and knees bent, feet together.",
                "Keeping your feet touching and hips stacked, lift your top knee.",
                "Pause at the top.",
                "Lower slowly. Do the same on the other side.",
            ]),
        ]
        m["glute bridge, slow"] = m["glute bridge"]
        return m
    }()

    static func demo(for name: String) -> Demo? {
        all[name.lowercased().trimmingCharacters(in: .whitespaces)]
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

/// An exercise's card (AHEAD-style, in Veya's look): its name, the demo standing on the photograph's glass,
/// what it works, and how to do it, step by step.
struct ExerciseDemoSheet: View {
    let name: String
    let demo: ExerciseDemos.Demo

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
                Eyebrow("How to", color: photoTheme?.tone ?? Theme.subtle)
                    .padding(.top, 22)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(demo.steps.enumerated()), id: \.offset) { i, step in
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
            .padding(24)
        }
        .scrollIndicators(.hidden)
        .photoSheet(photoTheme)
    }
}
