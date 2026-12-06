# Morrow — Craft Studio, milestone 0.1
Working name only, not trademark checked. Native SwiftUI prototype for iOS 17+; no third-party dependencies. This is a technical spike, not a released product.

## Run
On a Mac with Xcode 15 or newer, open `Morrow.xcodeproj`, choose an iOS simulator and Run. For a physical device select your development team and a unique bundle identifier in Signing & Capabilities. The identifier in the project is a placeholder. Run `swift test` at repository root to verify the pure Swift domain model independently of UI.

## Scope
One three-strand flat braid crossing sequence, generated from structured state transitions. The canvas is a schematic braid timeline with animated progress, color customization and text derived from the same crossing record. It is not a continuous simulation of hand or rope motion, a finished wristlet tutorial, or a physically validated recipe. There is no backend, AI agent, supplier integration, checkout or community yet. iOS UI compilation and simulator execution have not been verified in this Linux environment; the core tests were run. Inspect physical crossing fidelity with real cord and a qualified craft reviewer before public instruction. No load-bearing accessories.

## Layout
- `Sources/CraftCore`: pure domain IR, generator, validator, instructions.
- `Tests/CraftCoreTests`: five deterministic tests.
- `App`: SwiftUI screen and Canvas renderer.
- `AGENTS.md`: scoped implementation brief and commercial roadmap.

The Xcode target includes the core source directly for this spike; SwiftPM provides separate core tests. Do not fork the core source. Later use a local Swift package dependency when justified.
