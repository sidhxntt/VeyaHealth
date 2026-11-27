# VeyaWell

- Follow `DESIGN.md` for all UI. Typography is fixed app-wide: use the `Typography` tokens (`title`, `heading`, `subtext`, `button`, `cardTitle`, `display`, `caption`, `numeral(_:)`, `eyebrow`) and never set font sizes directly in views.
- VeyaWell 2.0 surfaces: every screen gets a `.skyBackground(_:)`; information goes on `.glassCard()`, places you can go on `.depthCard(_:)`. See DESIGN.md › VeyaWell 2.0.
- Illustrations are Lottie files in `client/Sources/VeyaWell/Resources/Lottie/`, shown with `LottieArt("Name")`. Convert new animated SVGs with `client/scripts/lottie/` (see DESIGN.md › Illustrations).
- Setup, commands and project notes are in `README.md`.

## Editing and building
- Re-read each file right before writing it: files can change between edits (another session or a hand fix). Never write a file back from an older copy.
- Keep these build fixes:
  1. Any `Animatable` view: `nonisolated var animatableData: Double` (Animatable's requirement isn't main-actor; Swift 6 won't build without it). This was `CountingFigure` in `Design/BottleFill.swift`, since deleted.
  2. `Design/CardArc.swift`: `private static var step: Double { 14 }`, not `static let` (a generic type can't hold a stored static).
- Porting Construct designs: in an `@Observable` class, one property per line; give long number-literal math explicit types (`let x: Double = …`, `CGFloat(…)`), so it type-checks quickly; a global `let` must hold a `Sendable` type (a struct with a closure needs `: Sendable` and a `@Sendable` closure).
- Check with `make build` from the repo root.
