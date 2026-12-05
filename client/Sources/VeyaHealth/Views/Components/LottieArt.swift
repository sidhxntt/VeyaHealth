import Lottie
import SwiftUI

/// An animated illustration from `Resources/Lottie/<name>.json`. Use it where an
/// `Image(...).resizable().scaledToFit()` would go: it keeps the animation's aspect
/// ratio and fits whatever frame it is given. See DESIGN.md › Illustrations.
///
/// Each composition is cropped to its visible art, so sizes match the old PNGs.
/// With Reduce Motion on (or `animates` false) it shows a still frame instead of playing.
struct LottieArt: View {
    let name: String
    var loops = true
    /// False shows a still frame, e.g. for locked rewards.
    var animates = true
    /// Where the still frame sits (0...1) when Reduce Motion is on.
    var stillProgress: AnimationProgressTime = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ name: String, loops: Bool = true, animates: Bool = true, stillProgress: AnimationProgressTime = 0) {
        self.name = name
        self.loops = loops
        self.animates = animates
        self.stillProgress = stillProgress
    }

    var body: some View {
        // `.named` goes through Lottie's shared cache, so each file is parsed once.
        let animation = LottieAnimation.named(name)
        let ratio = animation.map { $0.size.width / max($0.size.height, 1) } ?? 1

        Group {
            if reduceMotion || !animates {
                LottieView(animation: animation)
                    .resizable()
                    .currentProgress(stillProgress)
            } else {
                LottieView(animation: animation)
                    .resizable()
                    .playing(loopMode: loops ? .loop : .playOnce)
            }
        }
        .aspectRatio(ratio, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 24) {
        LottieArt("Bolt").frame(height: 160)
        LottieArt("Pogo").frame(height: 220)
    }
}
