import Foundation

/// What a My Fitness chat with Care+ starts from.
enum FitnessFocus: String, Hashable, Sendable {
    case general, food, weight, training
}

extension CareTopic {
    /// My Fitness: food, training and weight, read with the Health Profile (labs, medicines,
    /// conditions), so Care+ can say what to change next. See DESIGN.md › My Fitness › Care+.
    static func fitness(summary: String, focus: FitnessFocus) -> CareTopic {
        let questions: [String] = switch focus {
        case .food: ["How do I hit my protein target?", "What should I eat before a workout?", "Is my salt or sugar too high?", "What's a good Indian dinner for my goal?"]
        case .weight: ["Why isn't my weight moving?", "Is my pace safe?", "How do I keep muscle while losing fat?", "Is my waist in a healthy range?"]
        case .training: ["Should I train hard today?", "How many rest days do I need?", "How do I start strength training?", "What's zone 2 cardio?"]
        case .general: ["What should I change first?", "Is my calorie target right for me?", "How do my labs fit my training?", "What would help my energy?"]
        }
        let take: String = switch focus {
        case .food: "Your food is read with your goal, your lab results and your medicines. Ask what to change at your next meal."
        case .weight: "Your weigh-ins are read as a trend, with your food and training. Ask about your pace, plateaus or body shape."
        case .training: "Your activity, resting heart rate and sleep are read together. Ask how hard to train or how to recover."
        case .general: "Food, training and weight are read with the rest of your records. Ask what your body needs next."
        }
        return CareTopic(
            id: "fitness:\(focus.rawValue)",
            source: .metrics,
            title: focus == .food ? "Food and calories" : focus == .weight ? "Weight and body" : focus == .training ? "Training" : "My Fitness",
            summary: summary.isEmpty ? "Nothing logged in My Fitness yet." : summary,
            take: take,
            questions: questions
        )
    }
}
