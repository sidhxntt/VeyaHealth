import SwiftUI

/// What a lab report tests, or what a prescription treats. Each kind has its own
/// list (`options(for:)`) covering the common cases, with Other for the rest.
/// Stored in `MedicalDocument.categoryID` by raw value.
enum DocumentCategory: String, CaseIterable, Identifiable {
    // Lab reports
    case bloodCount, heart, diabetes, thyroid, liver, kidney, vitamins, hormones, urine, infection, imaging
    // Prescriptions (heart, diabetes and infection are shared)
    case general, bloodPressure, ent, eyes, skin, bones, stomach, mind, womensHealth, dental, allergy
    case other

    var id: Self { self }

    static func options(for kind: DocumentKind) -> [DocumentCategory] {
        switch kind {
        case .labReport:
            [.bloodCount, .heart, .diabetes, .thyroid, .liver, .kidney, .vitamins, .hormones, .urine, .infection, .imaging, .other]
        case .prescription:
            [.general, .infection, .bloodPressure, .heart, .diabetes, .ent, .eyes, .skin, .bones, .stomach, .mind, .womensHealth, .dental, .allergy, .other]
        }
    }

    var title: String {
        switch self {
        case .bloodCount: "Blood count"
        case .heart: "Heart & cholesterol"
        case .diabetes: "Diabetes"
        case .thyroid: "Thyroid"
        case .liver: "Liver"
        case .kidney: "Kidney"
        case .vitamins: "Vitamins"
        case .hormones: "Hormones"
        case .urine: "Urine"
        case .infection: "Infection"
        case .imaging: "Scans & X-rays"
        case .general: "General"
        case .bloodPressure: "Blood pressure"
        case .ent: "ENT"
        case .eyes: "Eyes"
        case .skin: "Skin"
        case .bones: "Bones & joints"
        case .stomach: "Stomach"
        case .mind: "Mental health"
        case .womensHealth: "Women's health"
        case .dental: "Dental"
        case .allergy: "Allergy"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .bloodCount: "drop.fill"
        case .heart: "heart.fill"
        case .diabetes: "chart.line.uptrend.xyaxis"
        case .thyroid: "bolt.heart.fill"
        case .liver: "cross.vial.fill"
        case .kidney: "testtube.2"
        case .vitamins: "sun.max.fill"
        case .hormones: "waveform.path.ecg"
        case .urine: "flask.fill"
        case .infection: "allergens.fill"
        case .imaging: "viewfinder"
        case .general: "stethoscope"
        case .bloodPressure: "gauge.with.dots.needle.67percent"
        case .ent: "ear.fill"
        case .eyes: "eye.fill"
        case .skin: "hand.raised.fill"
        case .bones: "figure.walk"
        case .stomach: "fork.knife"
        case .mind: "brain.head.profile"
        case .womensHealth: "figure.dress.line.vertical.figure"
        case .dental: "mouth.fill"
        case .allergy: "leaf.fill"
        case .other: "square.grid.2x2.fill"
        }
    }

    var color: Color {
        switch self {
        case .bloodCount, .heart, .bloodPressure: Theme.Metric.red
        case .diabetes, .stomach: Theme.Metric.orange
        case .thyroid, .hormones, .mind, .womensHealth: Theme.Metric.purple
        case .liver, .kidney, .urine: Color(hex: 0xC9A227)
        case .vitamins, .allergy: Theme.Card.symptoms
        case .infection, .ent: Theme.Card.labs
        case .imaging, .eyes, .general: Theme.Metric.blue
        case .skin, .dental, .bones: Theme.Card.medicines
        case .other: Theme.subtle
        }
    }

    /// The stored value read for `kind`. Older documents used the symptom
    /// categories (ENT, General, Ortho, Eyes); those map onto the closest one.
    static func resolve(_ raw: String, kind: DocumentKind) -> DocumentCategory {
        let legacy: [String: DocumentCategory] = ["ortho": .bones]
        let value = DocumentCategory(rawValue: raw) ?? legacy[raw] ?? .other
        return options(for: kind).contains(value) ? value : .other
    }

    /// The option for `kind` whose title matches `text` (any case), or Other.
    static func matching(_ text: String, kind: DocumentKind) -> DocumentCategory {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return options(for: kind).first { $0.title.lowercased() == wanted } ?? .other
    }
}

extension DocumentKind {
    /// The kind's own colour: Lab Reports pink, Prescriptions orange.
    var color: Color { self == .prescription ? Theme.Card.prescriptions : Theme.Card.labs }
    var depth: DepthTint { self == .prescription ? Theme.Depth.prescriptions : Theme.Depth.labs }
    var sky: Sky { self == .prescription ? .prescriptions : .labs }
    var symbol: String { self == .prescription ? "pills.fill" : "testtube.2" }
}
