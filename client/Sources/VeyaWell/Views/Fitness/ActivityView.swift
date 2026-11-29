import Charts
import Inject
import SwiftUI

/// Activity (My Fitness): today's movement from the watch (steps, the rings, workouts), the week's
/// steps, and how ready the body looks to train from resting heart rate and sleep. It reads Daily
/// Metrics' numbers; Daily Metrics has the full detail. See DESIGN.md › My Fitness › Activity.
struct ActivityView: View {
    var onOpenDailyMetrics: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openCare) private var openCare
    @AppStorage(ProfileKeys.watchConnected) private var watchConnected = false

    var body: some View {
        let data = MetricsData.shared.snapshot
        let ready = FitnessReadiness.today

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
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Activity", color: FitnessStyle.deep)
                    SplitHeading(watchConnected ? "\((FitnessActivity.stepsToday ?? 0).formatted()) steps\n\(ready.title)" : "Activity\nConnect your watch")
                        .padding(.top, 6)

                    if watchConnected {
                        readiness(ready)
                            .padding(.top, 18)
                        rings(data.activityRings)
                            .padding(.top, 14)
                        if !data.weekSteps.isEmpty {
                            weekSteps(data.weekSteps)
                                .padding(.top, 24)
                        }
                        workouts(data.workouts)
                            .padding(.top, 24)

                        AsyncButton(label: "Open Daily Metrics", leadingSymbol: "waveform.path.ecg", tone: .white.opacity(0.75), ink: Theme.ink, instant: true, showsLine: false) {
                            onOpenDailyMetrics()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 26)
                    } else {
                        Text("Turn on Apple Health and watch in Profile › Health data. Steps, active calories, workouts, resting heart rate and sleep then show here, and your calorie target follows what you actually burn.")
                            .font(Typography.subtext)
                            .foregroundStyle(Theme.subtle)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(18)
                            .glassCard(radius: 24)
                            .padding(.top, 18)
                    }

                    AsyncButton(label: "Ask Care+ about training", leadingSymbol: "sparkles", tone: Theme.ink, instant: true, showsLine: false) {
                        openCare(.fitness(summary: FitnessCache.summary.careText(targets: FitnessTargets.today, person: .current) + "; readiness today: \(ready.title.lowercased()) (\(ready.detail))", focus: .training))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 36)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.workouts)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
        .enableInjection()
    }

    private func readiness(_ ready: FitnessReadiness.Today) -> some View {
        let color: Color = switch ready.read {
        case .train: Theme.good
        case .steady: FitnessStyle.carbs
        case .easy: Theme.Metric.orange
        case .unknown: Theme.subtle
        }
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: ready.read == .easy ? "leaf.fill" : ready.read == .train ? "bolt.heart.fill" : "figure.walk")
                .font(Typography.cardTitle)
                .foregroundStyle(color)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(ready.title)
                    .font(Typography.button)
                Text(ready.detail)
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 24)
        .accessibilityElement(children: .combine)
    }

    private func rings(_ rings: [MetricsDetailData.Ring]) -> some View {
        HStack(spacing: 10) {
            ForEach(rings, id: \.name) { ring in
                let color = MetricsDetailData.color(ring.color)
                VStack(spacing: 8) {
                    ZStack {
                        ProgressRing(progress: Double(ring.value) / Double(max(ring.goal, 1)), lineWidth: 8, color: color, track: color.opacity(0.16))
                            .frame(width: 70, height: 70)
                        Text("\(Int((Double(ring.value) / Double(max(ring.goal, 1)) * 100).rounded()))%")
                            .font(Typography.caption)
                            .fontWeight(.semibold)
                    }
                    Text(ring.name)
                        .font(Typography.caption)
                    Text("\(ring.value.formatted()) / \(ring.goal.formatted()) \(ring.unit)")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .glassCard(radius: 24)
    }

    private func weekSteps(_ steps: [Int]) -> some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let days = steps.enumerated().map { index, value in
            (day: calendar.date(byAdding: .day, value: index - (steps.count - 1), to: today) ?? today, steps: value)
        }
        let average = steps.reduce(0, +) / max(steps.count, 1)
        return VStack(alignment: .leading, spacing: 12) {
            Eyebrow("Steps this week · \(average.formatted()) a day", color: FitnessStyle.deep)
            Chart {
                ForEach(days, id: \.day) { point in
                    BarMark(x: .value("Day", point.day, unit: .day), y: .value("Steps", point.steps))
                        .foregroundStyle(point.steps >= 8000 ? Theme.good : FitnessStyle.accent.opacity(0.6))
                        .cornerRadius(5)
                }
                RuleMark(y: .value("8,000", 8000))
                    .foregroundStyle(Theme.subtle.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                }
            }
            .frame(height: 140)
            .padding(16)
            .glassCard(radius: 24)
            .accessibilityLabel("Steps each day this week")
        }
    }

    private func workouts(_ list: [MetricsDetailData.Workout]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("Workouts today", color: FitnessStyle.deep)
            if list.isEmpty {
                Text("No workouts recorded yet today.")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.offset) { index, workout in
                        HStack(spacing: 12) {
                            Image(systemName: workout.symbol)
                                .foregroundStyle(MetricsDetailData.color(workout.color))
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(workout.name)
                                    .font(Typography.subtext)
                                Text(workout.detail)
                                    .font(Typography.caption)
                                    .foregroundStyle(Theme.subtle)
                            }
                            Spacer()
                            Text(workout.time)
                                .font(Typography.caption)
                                .foregroundStyle(Theme.subtle)
                        }
                        .padding(.vertical, 10)
                        .accessibilityElement(children: .combine)
                        if index < list.count - 1 { Divider().opacity(0.5) }
                    }
                }
                .padding(.horizontal, 16)
                .glassCard(radius: 24)
            }
        }
    }
}
