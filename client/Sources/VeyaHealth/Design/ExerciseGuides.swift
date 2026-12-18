import Foundation

/// How to do the exercises that have no 3D demo (warm-ups, cool-downs, mobility, cardio, pelvic floor): what each is
/// for and a few plain steps, shown in the exercise's drawer under "How to" in place of the figure
/// (`ExerciseDemoSheet`). Looked up by the exercise's name as the planner writes it (`WorkoutPlanner`); cardio
/// names are made from the activity ("Steady run", "Cycle intervals", "Long steady swim"), so those are matched
/// by their shape.
///
/// Every exercise gets one (7 Dec): no drawer is ever left with only its name. After the names and shapes come an
/// exercise's demo steps (when its loop isn't in the app), then its kind from words in the name (a walk, a stretch,
/// a squat…), then a general one for anything else, such as a name from an older plan or the demo account's.
enum ExerciseGuides {
    struct Guide: Hashable {
        /// What it does, in a short line: "Warms your legs, hips and heart".
        let purpose: String
        /// How to do it, a line a step.
        let steps: [String]
    }

    static func guide(for name: String) -> Guide {
        let key = name.lowercased().trimmingCharacters(in: .whitespaces)
        if let guide = named[key] { return guide }
        if let same = aliases[key], let guide = named[same] { return guide }
        if key.hasSuffix(" intervals") { return intervals(activity(in: key)) }
        if key.hasPrefix("long steady ") { return long(activity(in: key)) }
        if key.hasPrefix("steady ") || key.hasPrefix("brisk ") { return steady(activity(in: key)) }
        if let demo = ExerciseDemos.all[key] {
            return Guide(purpose: "Works " + demo.muscles.joined(separator: ", ").lowercased(), steps: demo.steps)
        }
        return byKind(key)
    }

    /// The same exercise under another name (the demo account's plan, older plans).
    private static let aliases: [String: String] = [
        "marching on the spot": "march in place",
        "march on the spot": "march in place",
        "marching in place": "march in place",
        "hamstring and hip stretch": "hamstring and hip flexor stretch",
        "leg swings": "arm circles and leg swings",
        "glute bridge": "glute bridge, slow",
        "clamshell": "side-lying clam",
        "clam": "side-lying clam",
        "cat-cow": "cat–cow",
        "cat cow": "cat–cow",
        "kegels": "pelvic floor squeezes",
        "pelvic floor exercises": "pelvic floor squeezes",
        "slow breathing, lying down": "slow breathing",
        "slow breathing, seated": "slow breathing",
        "breathing": "slow breathing",
    ]

    /// An exercise with no guide of its own, from words in its name; a general one for anything else.
    private static func byKind(_ key: String) -> Guide {
        // Whole words, by how they start: "running" is a run, "crunch" isn't; "spine" isn't a spin.
        let words = key.split { !$0.isLetter }.map(String.init)
        func has(_ starts: String...) -> Bool { words.contains { word in starts.contains { word.hasPrefix($0) } } }
        if has("breath") { return named["slow breathing"]! }
        if has("march") { return named["march in place"]! }
        if has("circle", "swing") { return named["arm circles"]! }
        if has("stretch") { return stretch }
        if has("swim") { return steady(.swim) }
        if has("run", "jog") { return steady(.run) }
        if has("cycl", "bike", "biking") || words.contains("spin") { return steady(.cycle) }
        if has("walk") { return steady(.walk) }
        if has("squat") { return squat }
        if has("lunge") { return lunge }
        if key.contains("push-up") || key.contains("push up") || has("pushup") { return pushUp }
        if has("plank") { return plank }
        if has("bridge") { return named["glute bridge, slow"]! }
        return general
    }

    private static let stretch = Guide(purpose: "Eases tight muscles after you've moved", steps: [
        "Move into the stretch slowly until you feel a gentle pull, never pain.",
        "Hold it still for 20 to 30 seconds and breathe slowly; don't bounce.",
        "Ease out of it as slowly as you went in.",
        "Do both sides when it's one side at a time.",
    ])

    private static let squat = Guide(purpose: "Strengthens your thighs and glutes", steps: [
        "Stand with your feet shoulder-width apart, toes turned out a little.",
        "Sit your hips back and down as if onto a chair, chest up, knees following your toes.",
        "Go as low as is comfortable with your heels flat.",
        "Push through your whole foot to stand up tall.",
    ])

    private static let lunge = Guide(purpose: "Strengthens your legs and balance", steps: [
        "Stand tall, then take a long step forwards.",
        "Bend both knees until the back knee is just above the floor, front knee over your ankle.",
        "Keep your chest up and your weight in your front heel.",
        "Push back to standing, then the other leg. Hold a wall for balance if you need to.",
    ])

    private static let pushUp = Guide(purpose: "Strengthens your chest, shoulders and arms", steps: [
        "Hands a little wider than your shoulders, body in a straight line from head to heels (or knees, for an easier one).",
        "Lower your chest towards the floor with your elbows angled back, not flared out.",
        "Keep your hips in line: don't let them sag or lift.",
        "Push back up until your arms are straight.",
    ])

    private static let plank = Guide(purpose: "Steadies your core", steps: [
        "Rest on your forearms, elbows under your shoulders.",
        "Step your feet back so your body is a straight line from head to heels (or to your knees, for an easier one).",
        "Gently brace your stomach and squeeze your glutes; don't let your hips sag.",
        "Breathe steadily and hold for the time, stopping before your shape breaks.",
    ])

    /// For any exercise nothing else knows: how to do something new safely.
    private static let general = Guide(purpose: "Go at your own pace", steps: [
        "Start with the easiest version and a small range of movement.",
        "Move slowly and smoothly, breathing out as you push or lift.",
        "Keep good posture: chest up, back long, stomach gently braced.",
        "Stop if anything hurts, and ask a trainer or your doctor if you're unsure how to do it.",
    ])

    private enum Activity { case walk, run, cycle, swim }

    private static func activity(in key: String) -> Activity {
        if key.contains("run") { return .run }
        if key.contains("cycle") || key.contains("bike") { return .cycle }
        if key.contains("swim") { return .swim }
        return .walk
    }

    private static let named: [String: Guide] = [
        // Warm-up
        "march in place": Guide(purpose: "Warms your legs, hips and heart", steps: [
            "Stand tall with your feet hip-width apart and your arms relaxed.",
            "Lift one knee towards hip height, then the other, swinging the opposite arm.",
            "Start slowly, then pick up the pace until you're breathing a little faster.",
            "Keep your chest up and land softly on the balls of your feet.",
        ]),
        "easy walk or spin": Guide(purpose: "Warms you up for cardio", steps: [
            "Walk at an easy pace, or pedal a bike with light resistance.",
            "Start slower than you think you need to.",
            "Build a little over the time, so you're warm but still breathing easily.",
        ]),
        "arm circles": Guide(purpose: "Loosens your shoulders", steps: [
            "Stand tall and hold your arms straight out to the sides at shoulder height.",
            "Make small circles forwards, letting them grow bigger, about 10.",
            "Then 10 backwards, from big back down to small.",
            "Keep your shoulders down away from your ears and your breathing easy.",
        ]),
        "arm circles and leg swings": Guide(purpose: "Loosens your shoulders and hips", steps: [
            "Hold your arms out to the sides and make 10 small circles forwards, growing bigger, then 10 backwards.",
            "Hold a wall or a rail and swing one leg forwards and back, relaxed, 10 times; then the other leg.",
            "Swing each leg across your body and out to the side, 10 times.",
            "Keep every swing smooth and easy. Never force the range.",
        ]),
        "faster walk": Guide(purpose: "Raises your heart rate a little more", steps: [
            "Pick up your pace from your usual walk, swinging your arms.",
            "Aim to be a little out of breath but still able to talk.",
            "Take quicker steps rather than longer ones.",
            "Ease back if you feel light-headed or unwell.",
        ]),
        "walk or cycle": Guide(purpose: "Steady cardio, your choice of walking or a bike", steps: [
            "Walk briskly, or ride a bike at a moderate resistance.",
            "Aim to be a little out of breath but still able to talk.",
            "Keep the pace steady for the whole time.",
            "Slow down if you feel light-headed or unwell.",
        ]),
        // Cool-down
        "slow breathing": Guide(purpose: "Calms your body after the session", steps: [
            "Sit or lie comfortably, one hand on your stomach.",
            "Breathe in slowly through your nose for a count of 4, feeling your stomach rise.",
            "Breathe out gently through your mouth for a count of 6.",
            "Keep going for the time, letting your shoulders and jaw relax.",
        ]),
        "easy walk": Guide(purpose: "Lets your breathing and heart rate settle", steps: [
            "Walk at a gentle pace.",
            "Let your shoulders drop and breathe slowly, in through your nose.",
            "Keep going until your breathing feels normal again.",
        ]),
        "hamstring and hip flexor stretch": Guide(purpose: "Eases the back of your thighs and the front of your hips", steps: [
            "Hamstring: rest one heel on a low step, leg straight. Hinge forwards from your hips with a straight back until you feel the back of your thigh. Hold.",
            "Hip flexor: kneel on one knee with the other foot in front. Tuck your hips under and ease forwards until the front of the kneeling hip stretches. Hold.",
            "Do both sides. Breathe slowly: a gentle stretch, never pain.",
        ]),
        "cat–cow and child's pose": Guide(purpose: "Gently moves your back and lets it rest", steps: [
            "Start on hands and knees, hands under your shoulders, knees under your hips.",
            "Breathe in: let your belly drop and lift your chest (cow).",
            "Breathe out: round your back up towards the ceiling, chin to chest (cat). Go slowly, 6 to 8 times.",
            "Then sit your hips back towards your heels, arms forwards, forehead down (child's pose), and breathe.",
        ]),
        // Mobility
        "cat–cow": Guide(purpose: "Moves your whole spine, gently", steps: [
            "Start on hands and knees, hands under your shoulders, knees under your hips.",
            "Breathe in: let your belly drop and lift your chest and tailbone.",
            "Breathe out: round your back up towards the ceiling, chin to chest.",
            "Move slowly with your breath, only as far as is comfortable.",
        ]),
        "thoracic rotation": Guide(purpose: "Frees up your upper back", steps: [
            "Start on hands and knees and put one hand behind your head.",
            "Turn that elbow down towards your other wrist.",
            "Then turn it up and open towards the ceiling, following it with your eyes.",
            "Keep your hips still over your knees: only your upper back turns. Then the other side.",
        ]),
        "hip flexor stretch": Guide(purpose: "Opens the front of your hips, tight from sitting", steps: [
            "Kneel on one knee (on a cushion if it's hard) with the other foot flat in front.",
            "Tuck your hips under, as if pointing your tailbone down.",
            "Ease your weight forwards until you feel the front of the kneeling hip stretch. Hold.",
            "Keep your back tall. Then the other side.",
        ]),
        "glute bridge, slow": Guide(purpose: "Wakes up your glutes and supports your lower back", steps: [
            "Lie on your back, knees bent, feet flat and hip-width apart.",
            "Squeeze your glutes and lift your hips until shoulders, hips and knees are in a line.",
            "Hold for a second at the top without arching your lower back.",
            "Lower slowly, counting to three.",
        ]),
        "side-lying clam": Guide(purpose: "Strengthens the side of your hip", steps: [
            "Lie on your side, hips and knees bent, heels together, head resting on your arm.",
            "Keeping your feet together, lift your top knee.",
            "Don't let your hips roll back: only the knee moves.",
            "Pause, then lower slowly. Then the other side.",
        ]),
        "bird dog": Guide(purpose: "Steadies your core and back", steps: [
            "Start on hands and knees, hands under your shoulders, knees under your hips.",
            "Reach one arm forwards and the opposite leg back until they're in line with your body.",
            "Keep your hips level and your back flat, as if balancing a glass on it.",
            "Hold for two seconds, come back, and switch sides.",
        ]),
        "child's pose": Guide(purpose: "Rests your back and slows your breathing", steps: [
            "Kneel with your big toes together and your knees apart.",
            "Sit your hips back towards your heels.",
            "Walk your hands forwards and rest your forehead on the floor or a cushion.",
            "Breathe slowly, feeling your back widen with each breath.",
        ]),
        "pelvic floor squeezes": Guide(purpose: "Strengthens the muscles that support your bladder", steps: [
            "Sit or lie comfortably and breathe normally.",
            "Squeeze and lift, as if stopping yourself weeing and holding in wind.",
            "Hold for 5 seconds and keep breathing. Don't squeeze your buttocks or thighs.",
            "Fully let go and rest for 5 seconds before the next one.",
        ]),
        // The easy cardio that ends a long strength session.
        "steady bike or incline walk": Guide(purpose: "Easy cardio to finish, good for your heart and recovery", steps: [
            "Get on a bike, or a treadmill set to a gentle incline.",
            "Go at an easy pace: you can still talk in full sentences.",
            "Keep it steady for the whole time rather than pushing.",
        ]),
    ]

    private static func steady(_ activity: Activity) -> Guide {
        switch activity {
        case .walk: Guide(purpose: "Steady cardio for your heart and blood sugar", steps: [
            "Walk faster than usual, swinging your arms.",
            "Aim to be a little out of breath but still able to talk.",
            "Take short, quick steps and push off from your toes.",
            "Slow down if you feel light-headed or unwell.",
        ])
        case .run: Guide(purpose: "Steady cardio that builds your fitness", steps: [
            "Start with a few minutes of easy jogging.",
            "Take short, quick strides, landing under your hips.",
            "Keep your shoulders relaxed and your arms bent at about a right angle.",
            "Hold a pace where you can still say a sentence.",
        ])
        case .cycle: Guide(purpose: "Steady cardio that's easy on your joints", steps: [
            "Set the seat so your knee is slightly bent at the bottom of each pedal stroke.",
            "Choose a moderate resistance and pedal smoothly.",
            "Keep your upper body relaxed and your back long.",
            "Raise or lower the resistance to stay a little out of breath.",
        ])
        case .swim: Guide(purpose: "Whole-body cardio with no impact", steps: [
            "Swim any stroke you're comfortable with.",
            "Keep the lengths steady and rest at the wall when you need to.",
            "Breathe out steadily under the water.",
            "Smooth, not fast: you should finish feeling you could do more.",
        ])
        }
    }

    private static func long(_ activity: Activity) -> Guide {
        let what: String = switch activity {
        case .walk: "Walk"
        case .run: "Run"
        case .cycle: "Ride"
        case .swim: "Swim"
        }
        return Guide(purpose: "Builds endurance at an easy effort", steps: [
            "\(what) at an easy pace you could keep up while chatting the whole way.",
            "Start slower than feels necessary; the second half should feel as easy as the first.",
            "Sip water along the way if it's longer than an hour or warm out.",
            "Slow down rather than stop if it gets hard.",
        ])
    }

    private static func intervals(_ activity: Activity) -> Guide {
        let hard: String = switch activity {
        case .walk: "walk as fast as you can, or up a slope"
        case .run: "run fast"
        case .cycle: "pedal hard, against more resistance"
        case .swim: "swim fast"
        }
        return Guide(purpose: "Short hard efforts that build fitness quickly", steps: [
            "Warm up first, so you're already moving easily.",
            "For 1 minute, \(hard): breathing hard, able to say only a few words.",
            "Then 2 minutes easy, until your breathing settles.",
            "Repeat for the time. Stop if you feel dizzy, faint or have chest pain.",
        ])
    }
}
