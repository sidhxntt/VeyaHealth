# Veya Health

- Follow `DESIGN.md` for all UI. Typography is fixed app-wide: every piece of text is SF Compact through the `Typography` tokens (`title`, `wordmark`, `heading`, `subtext`, `button`, `cardTitle`, `display`, `caption`, `numeral(_:)`, `eyebrow`; `drawn(_:_:)` only for exported artwork). Never set font sizes directly in views, and never add `.fontWeight`, `.bold()` or `.italic()` to text.
- Veya Health 2.0 surfaces: every screen gets a `.skyBackground(_:)`; information goes on `.glassCard()`, places you can go on `.depthCard(_:)`. See DESIGN.md › Veya Health 2.0.
- Illustrations are Lottie files in `client/Sources/VeyaHealth/Resources/Lottie/`, shown with `LottieArt("Name")`. Convert new animated SVGs with `client/scripts/lottie/` (see DESIGN.md › Illustrations).
- People see "Veya Health"; the project, targets and scheme are VeyaHealth, the bundle ID is `in.veyastudio.veyahealth`. `checklist.md` tracks what's left before TestFlight.
- Setup, commands and project notes are in `README.md`.
- The Health Profile and Care+ (`docs/`): rules decide, Care+ explains. A new or changed rule goes in `docs/profile-rules.md`, `ProfileRule.all` and `ProfileRulesTests`. A medical fact goes in `docs/medical-knowledge.md` with its source before it goes in code, and a fact about a medicine comes from an official label, never from memory (`docs/data-sources.md`). Wording about health follows `docs/disclaimers.md`. A change to one Care+ prompt is made in the other too (`docs/care-plus.md`). `docs/profile-questions.md` is the acceptance list.

## Editing and building
- Re-read each file right before writing it: files can change between edits (another session or a hand fix). Never write a file back from an older copy.
- Keep these build fixes:
  1. Any `Animatable` view: `nonisolated var animatableData: Double` (Animatable's requirement isn't main-actor; Swift 6 won't build without it). This was `CountingFigure` in `Design/BottleFill.swift`, since deleted.
  2. `Design/CardArc.swift`: `private static var step: Double { 14 }`, not `static let` (a generic type can't hold a stored static).
- Porting Construct designs: in an `@Observable` class, one property per line; give long number-literal math explicit types (`let x: Double = …`, `CGFloat(…)`), so it type-checks quickly; a global `let` must hold a `Sendable` type (a struct with a closure needs `: Sendable` and a `@Sendable` closure).
- Check with `make build` from the repo root.
- Home, My Health, My Fitness and every screen they open stand on a photograph (DESIGN.md › Home › On the photograph): read `@Environment(\.photoTheme)` for colours (`photoTheme?.cream ?? Theme.ink`, `.adaptiveGlass`, `.adaptiveDepthCard`, `.adaptiveGround()`), and never put a glow or a block of colour on it.
