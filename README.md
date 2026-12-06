# Morrow — Craft Studio, milestone 1: Craft Animation Engine
Working name only, not trademark checked. Native SwiftUI app for iOS 17+, no third-party dependencies. It covers one technique, the three-strand flat braid, as a schematic of crossing order. It is not a released product or a physically validated lesson.

## Run
- **App:** open `Morrow.xcodeproj` in Xcode 15 or newer, choose an iOS simulator and Run. The app links `CraftCore` and `CraftRendering` from the local Swift package at the repository root. For a device, set your team and a unique bundle identifier; `com.example.morrow.prototype` is a placeholder.
- **Tests:** run `swift test` at the repository root. These tests cover the domain and rendering geometry without the UI.
- **Screenshots:** Debug builds accept `-progress <value>` at launch, for example `xcrun simctl launch <device> com.example.morrow.prototype -progress 1.5`, to open at an exact fractional crossing.

## Boundaries
| Layer | Location | Owns | Must not |
|---|---|---|---|
| Domain IR | `Sources/CraftCore/CraftIR.swift` | Versioned technique, strand identity, lanes, anchor, crossing operations with pre/post state and dependency, physical validation status and evidence | Depend on UI or rendering |
| Procedural compiler | `Sources/CraftCore/FlatBraidCompiler.swift` | `FlatBraidParameters` → validated `CraftRecipe`, deterministic | Compute lengths, tension or material quantities (no measurements exist) |
| Validator | `Sources/CraftCore/RecipeValidator.swift` | Technique rules and IR consistency; fails closed with a specific `RecipeError` | Claim anything about real cord |
| Instructions | `Sources/CraftCore/Instructions.swift` | Text derived only from an operation, so words and diagram agree | Add steps that are not in the IR |
| Rendering engine | `Sources/CraftRendering/BraidScene.swift` | Deterministic schematic geometry per progress value: one continuous path per strand, then one overpass per crossing reached, back to front | Change or reinterpret the recipe |
| App | `App/` | SwiftUI canvas styling, playback, seek, pace, repeat, palette, accessibility | Decide geometry or crossing order |
| Agent harness | not built | Future: may only propose `FlatBraidParameters` and read recipes and errors | Construct operations or mark a recipe physically reviewed without evidence |

A `CraftRecipe` can only be created by the compiler or by decoding. Both paths run the validator, so an invalid recipe never reaches the renderer. `physicalValidation` is `.notPerformed` for every compiled recipe. `.reviewed` needs at least one complete evidence record.

## Computational vs physical validation
**Checked by computer** (`swift test`, 12 tests):
- Every supported crossing count (1–24) produces a continuous sequence; the expected arrangements were worked out by hand.
- 17 malformed recipe variants are rejected with the specific error. These cover unknown schema, technique or version, counts out of range, a skipped operation, broken dependencies, discontinuous state, wrong side, a swapped over/under strand, a wrong post-state and a physical review without evidence. Structurally invalid JSON is rejected too.
- At fractions 0, 0.1, 0.25, 0.49, 0.5, 0.51, 0.75, 0.9 and 1 of every crossing, in 6-, 7- and 24-crossing recipes, the renderer test asks which strand is drawn on top at each crossing point. It must be the IR's over strand. The under strand must also be present, and nothing may be drawn at a crossing before it is reached. Reversing the draw order breaks this test (checked by mutation).
- Each strand is one unbroken path from the anchor to its free end and ends in the lane the IR records.

**Not yet checked with real cord.** Nobody has braided this sequence physically and compared the result to the IR, and no craft reviewer has looked at it; there are no photographs. The schematic shows crossing order only, not hand motion, tension, cord length, anchoring or finishing. The instruction text is the conventional outer-over-centre flat braid wording generated from the IR, not a tested lesson. Not for load-bearing use.

## Verified on macOS
On Xcode 27 with the iOS 27.2 simulator (iPhone 17):
- the app builds in Debug and Release without compiler warnings;
- the canvas was inspected at progress 0, 0.4, 0.5, 0.7, 1, 1.5, 3.25 and 6;
- autoplay advances crossing by crossing and stops at the end;
- with Reduce Motion on, autoplay changes step without animation;
- at accessibility XXL Dynamic Type, text wraps without clipping.

Not yet done: a physical device, VoiceOver walkthrough, iPad layout review.

## Known limitations
- One technique and one anchor; a crossing count above 24 or any other variant is rejected rather than approximated.
- Pausing finishes the crossing that is currently animating before playback stops.
- No app icon, localisation, persistence, backend, commerce or AI harness.
- Next gate (AGENTS.md): physically reproduce the sequence and record photographs, a reviewer and a comparison to the IR in `PhysicalEvidence`. Only then can the lesson text be treated as tested.
