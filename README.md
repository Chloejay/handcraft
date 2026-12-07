# Morrow — Craft Studio, milestone 1: Craft Animation Engine
Working name only, not trademark checked. Native SwiftUI app for iOS 17+, no third-party dependencies. It covers one technique, the three-strand flat braid, as an animation of crossing order in two styles: an illustrated 2D schematic and a 3D render (iOS 18+). It is not a released product or a physically validated lesson.

## Run
- **App:** open `Morrow.xcodeproj` in Xcode 15 or newer, choose an iOS simulator and Run. The app links `CraftCore` and `CraftRendering` from the local Swift package at the repository root. For a device, set your team and a unique bundle identifier; `com.example.morrow.prototype` is a placeholder.
- **Tests:** run `swift test` at the repository root. These tests cover the domain and rendering geometry without the UI.
- **Languages:** English, German and Simplified Chinese. The app follows the iPhone's language; to try one in the simulator, add `-AppleLanguages "(de)"` or `-AppleLanguages "(zh-Hans)"` to the launch command.
- **Screenshots:** Debug builds accept `-progress <value>` and `-style 3D` at launch, for example `xcrun simctl launch <device> com.example.morrow.prototype -progress 1.5 -style 3D`, to open at an exact fractional crossing and style.

## Boundaries
| Layer | Location | Owns | Must not |
|---|---|---|---|
| Domain IR | `Sources/CraftCore/CraftIR.swift` | Versioned technique, strand identity, lanes, anchor, crossing operations with pre/post state and dependency, physical validation status and evidence | Depend on UI or rendering |
| Procedural compiler | `Sources/CraftCore/FlatBraidCompiler.swift` | `FlatBraidParameters` → validated `CraftRecipe`, deterministic | Compute lengths, tension or material quantities (no measurements exist) |
| Validator | `Sources/CraftCore/RecipeValidator.swift` | Technique rules and IR consistency; fails closed with a specific `RecipeError` | Claim anything about real cord |
| Lesson text | `Sources/CraftCore/Instructions.swift` | Title, instructions, lane names and spoken strand order in English, German and Simplified Chinese, derived only from an operation so words and diagram agree in every language | Add steps that are not in the IR, or translate at run time |
| Rendering engine | `Sources/CraftRendering/BraidScene.swift` | Deterministic schematic geometry per progress value: one continuous path per strand, then one overpass per crossing reached, back to front; each point's height lifts the over strand and lowers the under strand at every crossing | Change or reinterpret the recipe |
| App | `App/` | Interface text in `Localizable.xcstrings` (de, zh-Hans); illustrated style (`BraidCanvas`, SwiftUI Canvas, uses drawing order), 3D style (`BraidModelView`, RealityKit, uses height), playback, seek, pace, repeat, palette, accessibility | Decide geometry or crossing order |
| Craft knowledge | `Sources/CraftKnowledge/Knowledge/*.json`, `Knowledge.swift`, `WeaveCompiler.swift` | Techniques and parts as data: a closed feature vocabulary, visual signatures, cords and roles, motifs written as generic moves (a cord moves across others, over or under, optionally through a loop), variants, written procedures, material status, safety. Checked on load; every body variant must compile. `WeaveCompiler` turns any body entry into steps; `WeaveValidator` checks any step sequence's topology | Hold a method it has not been given (recognised-only parts have no procedure) |
| Procedural operations | `Sources/CraftKnowledge/Procedure.swift` | Splits the unique moves of a recipe into hand operations (cross in front, lay over, cross behind, thread through loop, tighten) with acting hand, grasp/release, crossings, pre/post state and what a video must show; validated against the recipe | Describe a move the recipe does not contain |
| Schematic guide video | `Sources/CraftVideo/` | Generic spline layout of any validated weave (every drawn crossing comes from the recipe), photo-colour cords, atelier backdrop, MP4 export; teaches one repeat, then "repeat × n". A baseline and possible conditioning asset, not the target human-hand video | Pass as real hand motion |
| Generation boundary | `Sources/CraftGeneration/` | `VideoProvider` protocol and capabilities, clip prompts written from operations, `ClipVerifier` (verified by a person / consistent by model / inconsistent / ambiguous / unverifiable), `RecoveryPlanner` with attempt and cost budget. No provider adapter yet: needs credentials and budget approval | Name a provider outside an adapter, or report a model's judgement as proof |
| Agent harness | `Sources/CraftAgent/` | Perceive (an `Observation` of vocabulary features per region) → cognition (decompose into start, body and end parts and rank knowledge that explains each) → metacognition (confidence, ambiguity, unexplained evidence, unvalidated or unknown methods, missing tools; decide proceed, ask or decline) → action (compile through the validator, build an ordered plan). `swift run morrow-agent Examples/keychain-observation.json` prints the trace | Invent moves, pass a recipe that fails validation, or plan a video it has no renderer for |

A `CraftRecipe` can only be created by the compiler or by decoding. Both paths run the validator, so an invalid recipe never reaches the renderer. `physicalValidation` is `.notPerformed` for every compiled recipe. `.reviewed` needs at least one complete evidence record.

## Computational vs physical validation
**Checked by computer** (`swift test`, 14 tests):
- Every supported crossing count (1–24) produces a continuous sequence; the expected arrangements were worked out by hand.
- 17 malformed recipe variants are rejected with the specific error. These cover unknown schema, technique or version, counts out of range, a skipped operation, broken dependencies, discontinuous state, wrong side, a swapped over/under strand, a wrong post-state and a physical review without evidence. Structurally invalid JSON is rejected too.
- At fractions 0, 0.1, 0.25, 0.49, 0.5, 0.51, 0.75, 0.9 and 1 of every crossing, in 6-, 7- and 24-crossing recipes, the renderer test asks which strand is drawn on top at each crossing point. It must be the IR's over strand, which must also be the higher strand there (for the 3D style). The under strand must also be present, and nothing may be drawn at a crossing before it is reached. Reversing the draw order, or the heights, breaks this test (both checked by mutation).
- In all three languages, every one of 24 instructions names the IR's over strand before its under strand and the correct side; the expected word forms are written out in the test, not taken from the phrasing code.
- Each strand is one unbroken path from the anchor to its free end, with no jumps in position or height, and ends in the lane the IR records.

**Not yet checked with real cord.** Nobody has braided this sequence physically and compared the result to the IR, and no craft reviewer has looked at it; there are no photographs. The illustration and the 3D render show crossing order only, not hand motion, tension, cord length, anchoring or finishing. The 3D render is built from the recipe; it is not a photograph or a physical simulation. Its twisted-ply surface is decorative, not a measured cord construction. The instruction text is the conventional outer-over-centre flat braid wording generated from the IR, not a tested lesson. Not for load-bearing use.

## Verified on macOS
On Xcode 27 with the iOS 27.2 simulator (iPhone 17):
- the app builds in Debug and Release without compiler warnings;
- the illustrated canvas was inspected at progress 0, 0.4, 0.5, 0.7, 1, 1.5, 3.25 and 6, and the 3D render at 0, 0.5, 1.5, 3.5 and 6;
- autoplay advances crossing by crossing and stops at the end, in both styles;
- with Reduce Motion on, autoplay changes step without animation;
- at accessibility XXL Dynamic Type, text wraps without clipping.

Not yet done: a physical device (including 3D frame rate), VoiceOver walkthrough, iPad layout review.

## Known limitations
- One technique and one anchor; a crossing count above 24 or any other variant is rejected rather than approximated.
- Pausing finishes the crossing that is currently animating before playback stops.
- The 3D style needs iOS 18 (`RealityView`); on iOS 17 only the illustrated style is offered. It rebuilds the three cord meshes on every animation frame, which is fine in the simulator but not yet measured on a device. The camera follows the working crossing; there are no orbit or zoom gestures.
- German and Chinese wording was drafted by the developer agent, not a professional translator. A native speaker who braids should review it before customer testing. Chinese uses the cord-craft convention "A 线压过 B 线". Traditional Chinese is not supported and falls back to the next preferred language.
- No app icon, persistence, backend, commerce or AI harness.
- Next gate (AGENTS.md): physically reproduce the sequence and record photographs, a reviewer and a comparison to the IR in `PhysicalEvidence`. Only then can the lesson text be treated as tested.
