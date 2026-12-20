# the money app. — Design philosophy

**Version:** 0.1 · Proposed brand and interaction direction  
**Companion specification:** `spec.md` (repository root)  
**Platforms:** Android and iOS (Flutter); browser preview for development  
**Status:** Proposed, pending visual reference review, accessibility checks and prototype validation.

> Money, minus the noise.

> **Status against the current app (2026-12-05, added when committed).** This guide is the agreed *starting point* for the UI work, not a frozen decision. Where it differs from what is built or from `spec.md`:
> - **Platform:** `spec.md` is Android only (iOS deferred). iOS items here (icons, profiling, SMS alternatives) wait until iOS is in scope.
> - **Navigation:** the app has four tabs (Overview, Activity, Splits, Review); Ask exists as an Overview card and sheet; the receipt Vault is paused (T19, stashed). Four vs five destinations, and whether "Spaces" replaces Splits/groups, is open (§14).
> - **Palette and type:** the app today uses emerald on near-black (`lib/app/theme.dart`, `AppColors`), with Android resource colours kept equal by a test. Moving to pear/forest/paper/charcoal and Manrope + Geist is the intended direction, to be shown as previews (both themes) before it replaces the current tokens. Pear is a surface colour, never text on paper.
> - **Icon:** the current launcher icon (an emerald ₹) is a placeholder; the `m` monogram (§3) is the preferred direction. Earlier sketches: `docs/design/icon-*.html`.
> - **Architecture:** state is not managed with Riverpod (§11), and tokens live in `lib/app/theme.dart` / `surfaces.dart`, not separate design-system and motion-system packages. Extracting them is possible later and is not assumed.
> - **Scope beyond `spec.md`:** receipt OCR/scanner, Rive animations and Recap are later work; receipts first ship as attachments (T19).
> - **Research:** a lighter version of §10 (a few reference frames per screen via Mobbin, logged in `docs/design/references.md`).

## 1. Design intent

The money app should feel like a beautifully designed lifestyle application, not a bank portal, a spreadsheet or an AI chatbot with financial features attached.

Its purpose is to make personal finances understandable without making financial management another chore. The application quietly organizes transactions, receipts, repayments and spending context in the background. When the user opens it, the experience should feel calm, coherent, responsive and personal.

The product is useful even when it is not open. The interface should make people enjoy opening it anyway.

### Core principles

- **Clarity before decoration.** Amounts, dates, balances and actions must be immediately understandable. Visual personality should reinforce rather than obscure financial information.
- **Effortless by default.** Automate routine organization; bring ambiguous or meaningful decisions to the user through contextual quick actions and a review inbox.
- **Continuity through motion.** Nothing should flash in, jump or disappear unexpectedly. Transitions should explain what changed and preserve spatial context.
- **Human, not institutional.** Friendly language, expressive typography and thoughtful interactions. Never shame users for spending or manufacture urgency.
- **Privacy made tangible.** Communicate what is stored locally, which sources are connected and what the system has inferred. Do not imply unavailable or unverified privacy guarantees.
- **Consistency, not sameness.** Both platforms share one visual identity and reusable components while respecting native gestures, accessibility and system conventions.
- **Delight without friction.** Motion, illustrations and haptics should reward meaningful moments, never delay a routine task.

## 2. Brand identity

| Attribute | Direction |
|---|---|
| Product name | the money app |
| Display wordmark | `the money app.` (lowercase; trailing period is a stylistic choice) |
| Short in-app wordmark | `money.` |
| Primary tagline | Money, minus the noise. |
| Secondary tagline | Your money. Your business. |
| Supporting phrase | Private by design. Simple by nature. |
| Visual concept | Modern Organic / soft editorial fintech |
| Personality | Calm, approachable, intelligent, expressive, trustworthy |

Think of warm editorial layouts, a distinctive electric-green accent, modern typography, tactile motion and generous whitespace. Avoid default Material component aesthetics, corporate banking blue as the default identity, unnecessary gradients, excessive glassmorphism, neumorphism, heavy shadows and generic AI sparkle motifs everywhere.

The brand should remain currency-independent. INR is the initial locale, not the visual identity. Do not rely on a rupee or dollar symbol to make the app recognizable.

### The studio's signature

The app is made by **things in theory** (thingsintheory.com), and it says so, quietly. The app keeps its own identity: `money.`, Manrope and Geist, pear and forest. The studio's colours (slate, sage) and its body face (Jost) stay out. Its display face, Cormorant Garamond, comes in for one job only: the studio's own wordmark ("things *in theory*", 600, "in theory" italic) and the line above it. It is never app text. What carries over (`lib/app/studio.dart`):

- **The mark**: two soft, tilted shapes with the overlap cut out. In the app the first shape is the text colour and the second is `markAccent`, a sage in the app's organic tones. It is decoration only, never text, so it has no contrast floor. The ink shape carries it. From 24 px it is the wordmark's full stop; smaller, a plain sage dot.
- **The signature**: "*made with care by*" (muted, italic) over the wordmark: a signature, not a credit line. It is at the end of Settings (under `money.`, with the site in small type) and at the end of Overview, as a colophon: a hairline either side of the mark, then the signature. It opens thingsintheory.com, the only web page the app opens; the address is fixed in `Share.kt` (`openStudio`), and nothing is sent. Tapping the colophon's mark turns it a quarter with a spring (the brand's hover move; phones have no hover).
- **The loader** (`StudioLoader`): the mark in orbit, turning as one at an even pace, a turn every 2.4 s (`Motion.orbit`), the orbit from the brand kit. It is the loader for a sheet or page waiting on its data. It holds still, in its own pose, under reduced motion. Inline busy states in buttons and progress bars with a known fraction stay as they are: they report progress, not waiting. (The shapes never move apart: drifting apart and together read as two figures dancing.)
- **The finale** (`StudioFinale`, an easter egg on Overview): from the very end, pull on past the colophon and its mark gathers itself up with the finger: a quarter turn, half again its size, rising out of the line while the hairlines and signature step back. At 340 px it arms with a tick, and only letting go there plays it; slide back first, or let go early, and the mark springs back into the line (700 ms, with a little give). A swipe that runs into the end, a fling or momentum never counts. On release the app blurs into the page and the mark carries on from exactly where the finger left it to the middle, springing into its own pose, then settles into a slow orbit (a turn every 7.2 s; the shapes never part). The signature rises in line by line, its full stop lands last (a tick), then, a few seconds on, a quiet "tap to go back to the money app" over a finger pressing softly (it dips, a ring spreads from the fingertip, it rests; still under reduced motion). It waits for a tap, or Back: the signature fades, then the page lifts away onto the top of Overview. Under reduced motion: the still signature, and a tap closes it at once. The overlap is a true hole there, so the blur shows through it. The signature's tap area has no ripple or highlight; pressed, it only softens.

## 3. App icon and monogram

### Preferred concept: The Monogram

A custom lowercase `m` formed by two rounded arches, three vertical strokes and rounded terminals. Use dark ink on an electric pear background. The silhouette should be recognizable in a notification-sized glyph as well as a full app icon.

The monogram is preferred over the alternatives because it is simple, currency-neutral and naturally lends itself to a stroke-reveal animation. It is a proposed visual concept, not an approved trademark or final production asset.

### Construction reference

- Artboard: square, normalized to 140 × 140 units.
- Background: electric pear `#DDF58A`.
- Foreground: brand ink `#202A20`.
- Stroke: 13 units with round line caps and joins.
- Monogram extent including stroke: approximately x=27.5–112.5, y=36–101.5.
- Keep the foreground optically centered with sufficient safe space for platform masking.
- Do not include the full app name or a currency sign inside the icon.

The following SVG is a design reference that can be rendered or refined in a vector editor. Its square background is intentional: let each OS apply the appropriate icon mask.

```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 140 140">
  <rect width="140" height="140" fill="#DDF58A" />
  <path d="M34 95 V60 C34 37 67 37 70 60 V95
           M70 60 C73 37 106 37 106 60 V95"
        fill="none" stroke="#202A20" stroke-width="13"
        stroke-linecap="round" stroke-linejoin="round" />
</svg>
```

### Alternatives retained for exploration

| Concept | Description | Trade-off |
|---|---|---|
| The Banknote | Two overlapping notes in forest and pear | Playful and immediately financial, but more literal and less distinctive |
| The Flow | Two rounded, opposing arrows in forest on paper | Suggests reconciliation and money movement, but could resemble a sync app |

### Production assets and checks

- Master vector, app-store artwork (1024 × 1024), Android adaptive foreground/background layers and monochrome themed icon, iOS icon assets, notification glyph, wordmark lockup and splash artwork.
- Do not bake rounded icon corners into the store master. Verify Android adaptive masks, safe zone and themed rendering separately; verify iOS icon appearances with current platform tooling.
- Check 16, 24, 32, 48 and 64 px raster previews, light/dark home screens and monochrome rendering. Adjust strokes or optical centering if needed.
- Perform a visual similarity and trademark/name availability check before public release. No such clearance has been performed.

## 4. Color system

The proposed palette is warm and organic with a slightly electric accent. Electric pear is the recognizable brand color; it is not the default color for every component or every financial status.

| Primitive token | Color | Hex | Intended use |
|---|---|---|---|
| pear | Electric pear | `#DDF58A` | Brand, selected accents, hero budget surfaces |
| forest | Deep forest | `#193C32` | Primary actions in light theme, brand anchors |
| paper | Warm paper | `#F6F4EC` | Light theme canvas |
| charcoal | Charcoal | `#151915` | Dark theme canvas |
| ink | Brand ink | `#202A20` | Wordmark and foreground on pear |
| lavender | Lavender | `#BDB1E1` | Intelligence, selected categories and illustration |
| terracotta | Soft terracotta | `#E9AE85` | Expense/category accents, not universal error color |
| sage | Soft sage | `#B9D4AD` | Supporting category accents and illustrations |

### Semantic theme tokens (initial proposal)

| Token | Warm Paper — light | Midnight Forest — dark |
|---|---|---|
| canvas | `#F6F4EC` | `#151915` |
| surface | `#FFFFFF` | `#202720` |
| surfaceMuted | `#E9EBDD` | `#2A342B` |
| textPrimary | `#202A20` | `#F6F4EC` |
| textSecondary | `#586254` | `#AAB5A9` |
| outline | `#D5D9CC` | `#465247` |
| actionPrimary | `#193C32` | `#DDF58A` |
| onActionPrimary | `#FFFFFF` | `#202A20` |
| brandAccent | `#DDF58A` | `#DDF58A` |
| onBrandAccent | `#202A20` | `#202A20` |
| positive | `#366640` | `#B9D4AD` |
| negative | `#A23B31` | `#FFADA1` |
| warning | `#79501D` | `#F1C98D` |
| intelligence | `#BDB1E1` | `#BDB1E1` |
| onIntelligence | `#202A20` | `#202A20` |

These are starting values, not a contrast-certified theme. Check every actual foreground/background pairing, including disabled, selected, focused, chart and translucent states. WCAG AA target: 4.5:1 for normal text, 3:1 for large text and applicable non-text controls. Adjust tokens rather than making ad hoc screen-specific fixes.

### Color usage

- Use a mostly neutral canvas with one dominant action and restrained accents.
- Light mode: paper, dark ink, forest actions and occasional pear feature surfaces.
- Dark mode: charcoal, layered green-tinted surfaces, warm off-white text and pear actions. Never merely invert the light theme.
- Use semantic positive/negative colors for statuses, with text, signs and icons. A routine purchase is not an error. A refund, credit and transfer must be visually distinguishable without color alone.
- Category colors are stable across Activity, charts, filters and Spaces. Offer non-color distinctions for accessibility.
- Match status/navigation bars to the active theme before first paint. Follow system appearance by default and offer a persistent override.

## 5. Typography and layout

### Typography

- **Manrope:** proposed display and wordmark family, especially bold/semibold for large headings and monetary values.
- **Geist:** proposed body/UI family for labels, descriptions, forms and dense lists.
- Use a limited set of weights (regular, medium, semibold, bold). Validate both fonts together before committing; a one-family alternative is acceptable if it improves consistency.
- Use tabular lining numerals for balances, amounts, charts and changing figures. Verify the actual font supports the required OpenType features, INR glyph and localized numerals. Define a compatible fallback.
- Use sentence case for functional UI and lowercase for selected brand moments. Keep amounts, currency signs and decimal precision legible. Support Indian digit grouping, other locales and large-text settings.
- Bundle properly licensed fonts and include license notices.

| Role | Initial size / line height (logical px) | Weight |
|---|---|---|
| Hero financial amount | 40–48 / 48–56 | 700 |
| Screen heading | 28–32 / 36–40 | 700 |
| Section heading | 20–24 / 28–32 | 600–700 |
| Body | 16 / 24 | 400 |
| List primary | 15–16 / 22–24 | 500–600 |
| Secondary label | 13–14 / 18–20 | 400–500 |
| Caption | 12 / 16 | 400 |

Scale responsively; never cap accessibility text scaling merely to fit a card. Wrap or reflow content and keep full monetary values accessible.

### Geometry and composition

- Spacing scale: 4, 8, 12, 16, 20, 24, 32, 40, 48, 64 logical px.
- Suggested mobile screen inset: 20–24 px; responsive to width and text scale.
- Corner radius scale: 8, 12, 16, 20, 24, 28, full/pill. Prefer 12–28 px for prominent surfaces, not uniformly rounded everything.
- Target minimum touch regions of 48 × 48 logical px across platforms, including icon-only actions; respect safe areas.
- Use one rounded, consistent icon family with semantic labels. Merchant icons and illustrations should have predictable frames and fallback artwork.
- Use spacing, typographic contrast and subtle surface differences before borders or shadows. Avoid card-within-card dashboards.
- Reserve the main visual emphasis for the current financial story or action. Large amounts must align and remain stable when values update.

## 6. Information architecture and screen philosophy

The companion product specification defines five major destinations: **Overview, Activity, Spaces, Vault, Ask**. The previous four-tab concept is a visual sketch, not a decision to remove the receipt vault. Validate five destinations versus a four-tab layout with an easily discoverable Vault during reference review and usability testing.

| Surface | Visual and interaction intent |
|---|---|
| Overview | A clear period and spending hero; scrubbable chart; one budget highlight; recent activity and review items. Show data coverage and sync health without overwhelming the dashboard. |
| Activity | Dense but readable chronological ledger; search, chips, filtering and clear debit/credit/transfer labels. Stable item identities and scroll restoration. |
| Transaction detail | Shared-element merchant/amount header, original sources, category, tags, group, receipts and split actions. Inferred fields are editable and marked when uncertain. |
| Spaces | Trips, projects and household expenses with restrained individualized cover colors, budgets and timelines. Expand from compact cards into focused views. |
| Vault | Searchable receipts and invoices; readable document thumbnails, unmatched states and linked transaction context. |
| Receipt scanner | Camera/file entry, edge detection, crop, OCR, review and correction. Preserve original receipt and clearly distinguish estimated or missing fields. |
| Split editor | Participant chips, item allocation and immediately updated exact totals. Show who owes whom, remainder handling and confirmation before sharing. |
| Ask | Suggested questions, conversational answers and structured charts/tables backed by the ledger. Show date range and relevant records; distinguish incomplete data. |
| Review inbox | Low-confidence categories, ambiguous matches and missing information. Explain evidence; confirm, reject, edit or undo without destructive surprises. |
| Onboarding/settings | Progressive permissions, source capabilities, local processing and understandable sync controls. Adapt to platform and model availability. |
| Recap | Optional, user-initiated monthly/yearly storytelling using real local data; pause/skip and accessible summary. No shaming or fabricated insight. |

### Overview composition reference

```text
money.                                        [scan]

Spent this month                         [period]
₹42,860
↘ 12% less than last month

[interactive spending chart]
[period labels]

Available budget                         [details]
₹17,140
[budget progress — explicitly labelled]

Needs attention                         [review]
Recent activity                        [see all]
[merchant] Swiggy        Food              ₹460
[merchant] Uber          Travel            ₹284
[merchant] Amazon        Shopping        ₹2,499

[Overview] [Activity] [Spaces] [Vault] [Ask]
```

Illustrative data only. Budget progress must explicitly define whether it is used or remaining (e.g., ₹42,860 spent out of ₹60,000 ≈ 71% used). Period comparisons must compare like-for-like dates and data coverage.

## 7. Motion philosophy and interaction system

Motion is part of the system architecture, not decorative polish added after feature completion. Every intentional UI state change should have a transition strategy. Instant changes are appropriate for urgent feedback, privacy, accessibility, direct manipulation and very frequent small updates.

### Motion principles

1. Preserve object identity and spatial continuity: where did this element come from and where did it go?
2. Start feedback immediately, even when the underlying operation is asynchronous. A pending state is not success.
3. Let the user interrupt or reverse navigation and gestures. Never queue stale animations or require them to finish before accepting input.
4. Animate the smallest relevant region; avoid remounting the entire screen when one transaction changes.
5. Choreograph secondary elements with short, restrained stagger only when it improves comprehension.
6. Honor reduced motion, including immediate or simple fade alternatives. No unnecessary continuous breathing, parallax or shimmer loops.

### Centralized motion tokens (initial tuning)

| Token | Initial duration | Use |
|---|---:|---|
| instant | 0 ms | Safety, direct manipulation, reduced-motion alternatives |
| micro | 120 ms | Press and release feedback |
| fast | 180 ms | Small state changes and indicator movement |
| standard | 250 ms | Chips, icons, inline updates and fades |
| emphasis | 350 ms | Shared elements, panels, receipt transitions |
| data | 450 ms | Chart geometry and period interpolation |
| celebration | 500 ms max typical | Optional success or recap flourish |
| stagger | 30–50 ms, bounded | Small groups of related elements |

Use a decelerating curve for entrances, accelerating curve for exits, ease-in-out for moves within the same layout and damped springs for gesture-driven surfaces. Store durations, easing curves, spring parameters and reduced-motion variants centrally. Tune on real devices rather than treating these numbers as final.

### Interaction contracts

| Interaction | Expected transition | Starting duration |
|---|---|---:|
| Button press | Immediate pressed state; subtle scale and spring release | 120 ms |
| Tab switching | Animated selected indicator; short content transition; preserve scroll | 220 ms |
| Transaction detail | Merchant icon and amount travel into detail; reversible back | 350 ms |
| Bottom sheet | Gesture-following slide, backdrop fade, velocity-aware snap | 250–400 ms |
| Chart/filter update | Interpolate geometry, axes and labels; retain valid selection | 450 ms |
| Amount update | Short rolling digits or crossfade; final accessible value immediate | 350 ms |
| Category edit | Color/icon transition and stable layout; undo available | 250 ms |
| List insertion/removal | Keyed expand/collapse and fade; preserve scroll anchor | 220 ms |
| Receipt attachment | In-place thumbnail reveal; expand to document viewer | 300 ms |
| Split confirmation | Brief checkmark; update exact balances without delay | 250–500 ms |
| Theme switch | Coordinated colors; no white flash or stale status bar | 300 ms |
| Onboarding | Short, skippable choreography with useful progress | 600–900 ms max proposed |

### Signature brand moments

- **Launch:** the monogram draws itself, then transitions into the app. Only if startup timing warrants it; never add a forced splash delay. Sensitive content remains hidden until unlocked.
- **New payment:** a relevant transaction gently enters the activity feed, without displacing the user's current scroll position.
- **Receipt match:** the receipt appears in-place on its linked transaction. An ambiguous match instead becomes a review suggestion.
- **Bill split:** the total visually divides into individual shares; the validated ledger remains authoritative throughout.
- **Space opening:** a card's icon, color and title expand into the destination header.
- **Recap:** a user-controlled narrative with animated financial visuals and an accessible non-animated equivalent.
- **AI processing:** a subtle monogram-based progress state only while work is active; use a static equivalent for reduced motion, real progress where known and cancel/retry where appropriate.

For each flow document the initial state, trigger, intermediate state, settled state, reverse path, interruption behavior, failure behavior and reduced-motion alternative. Static reference frames do not establish animation curves or timing.

## 8. Data visualization

Charts are explanatory tools, not decoration. Use minimal axes, meaningful labels, rounded geometry where appropriate, and consistent category colors. Provide precise values via tap/scrub and an accessible text or table equivalent.

- Spending over time: bars or line/area chart based on the metric; label units, dates and aggregation interval. Do not imply a cumulative series when showing per-day spending.
- Categories: sorted bars or a restrained composition chart with labels and totals. Avoid rainbow overload and inaccessible color-only legends.
- Budgets: progress with explicit denominator, used/remaining semantics, and over-budget state. Do not hide overspending by clipping a value without explanation.
- Cash flow: distinguish inflows, outflows, transfers and refunds. Respect the ledger's accounting definitions.
- Period change: morph compatible chart geometry; use a short transition when series are incompatible. Do not distort axes or invent intermediate financial data.
- Loading: preserve last known values and their as-of time while refreshing; display unavailable or incomplete coverage honestly. Never replace missing data with zero.

Visual interpolation must not affect calculations, reconciliation, exports or screen-reader announcements. Amounts are calculated by deterministic domain services, not by the LLM or animation layer.

## 9. Brand voice and microcopy

Use brief, warm, specific language. Conversational does not mean vague: state what happened, what is pending and what the user can do next.

| Conventional phrasing | Preferred phrasing |
|---|---|
| Transaction successfully categorized | All sorted. |
| No pending transactions | You're all caught up. |
| Budget limit exceeded | A little over budget. |
| Synchronization completed | Everything's up to date. |
| Upload financial document | Snap a receipt. |
| Query financial assistant | Ask your money. |
| Expense analytics | Where it all went. |
| Create expense group | Make a space. |
| AI confidence insufficient | Not sure where this belongs. Take a look? |
| Receipt reconciliation pending | We found a possible matching receipt. |

Only say “Everything's up to date” when the connected sources are actually current. Use precise, explicit language for permissions, irreversible deletion, money transfers, failed imports, privacy disclosures and error recovery. Never treat AI suggestions as confirmed facts. Avoid manipulative streaks, loss aversion, fake urgency or guilt-based copy.

## 10. Mandatory Mobbin-led design research

The design above is a proposed identity. A complete visual audit of actual Mobbin frames and motion recordings has not been performed. Do not present this document as the result of such an audit. The public reference entry points in the companion spec and the following products are starting points, not confirmed observations of particular flows.

| Reference to investigate | What to study |
|---|---|
| Copilot Money | Financial hierarchy, spending charts, categories, dark theme |
| Revolut | Navigation, analytics, bottom sheets, progressive disclosure |
| Dime | Minimal expense entry, typography, native-feeling interaction |
| Monarch Money | Account and budget organization, onboarding |
| Splitwise | Participant selection, shared expenses, settlement flows |
| (Not Boring) apps | Expressive typography, meaningful animation, tactile interaction |
| Receipt scanning apps | Capture guidance, crop, OCR review and correction |

Starting point: [Mobbin](https://mobbin.com/). Use the specific reference entries in `spec.md` where appropriate; verify availability and platform before citing them.

### Required workflow before implementing a screen

1. Collect 3–5 actual relevant frames across at least two apps where available. Include both platforms where conventions differ and recordings where motion matters.
2. Document reference URL, product, platform/version if available, review date, pattern actually observed, what works, what fails and what to adapt. Mark static-only evidence and unknowns explicitly.
3. Compare at least two original layout options. Choose using task clarity, accessibility, brand consistency and interaction cost, not visual novelty alone.
4. Define layout, component states, theme behavior and motion storyboard. Include interrupted/reversed gestures and error/loading paths.
5. Prototype in Figma or Flutter with fixture data; review on real screen sizes and with large text. Obtain design approval before freezing tokens.
6. Implement through shared components; review the result against the documented rationale and profile actual animations on devices.

Use authorized access. If Mobbin frames are inaccessible, request authorized exports or use publicly available official screenshots and record the substitution. Do not scrape restricted material, invent observations or copy an entire reference screen. The reference log should live at `docs/design/references.md`.

## 11. Flutter implementation direction

Follow the Flutter-first decision in the product spec. The design and motion systems should be independent reusable packages rather than one-off screen-level code.

```text
packages/
  design-system/
    lib/src/tokens/           # color, type, spacing, radius, elevation
    lib/src/themes/           # ThemeData, ColorScheme, ThemeExtension
    lib/src/components/       # accessible buttons, cards, rows, sheets, chips
    lib/src/icons/            # brand and semantic glyphs
    lib/src/illustrations/
  motion-system/
    lib/src/tokens/           # durations, easing, springs
    lib/src/transitions/      # navigation, hero, sheet, theme
    lib/src/widgets/          # animated amounts, list updates, reveal
    lib/src/accessibility/    # reduced motion and animation policy
    lib/src/haptics/
  charts/
    lib/src/                  # reusable interactive chart primitives
apps/mobile/
  lib/features/               # consumes shared design/motion components
  assets/                     # licensed fonts, original icons, selected Rive assets
  test/                       # golden, widget and motion regression tests
docs/design/                 # this guide, references, flows and decisions
```

- Use Flutter theme extensions for app-specific semantic roles. No hard-coded feature colors or local animation durations without a documented exception.
- Use Flutter implicit animations for simple changes, `AnimationController` and `Tween` for coordinated transitions, `Hero` for compatible shared elements, custom painters for charts and Rive for selected complex brand illustrations.
- Integrate with Riverpod state and stable keys so data updates are incremental. Preserve route and scroll state; design explicit loading, pending, success, failure and offline states.
- Use native haptics sparingly for selection, chart detents and meaningful confirmation. Avoid buzzes for every new transaction.
- Avoid unbounded blur, full-screen repaint on small changes, expensive layout animation and large animated asset bundles. Defer heavy model/OCR initialization and processing away from the UI isolate where appropriate.
- Target smooth 60 Hz and 120 Hz where supported (about 16.67 ms and 8.33 ms per frame respectively); inspect build/raster timings in profile mode on actual hardware. These are performance targets, not guaranteed device capabilities.
- Use browser fixture previews for iteration, real Android devices for native behavior and representative iPhones for iOS. A browser preview does not validate native gestures, permissions or performance.

## 12. Accessibility, privacy and trust

- Support screen readers, meaningful semantic labels, focus order, text scaling, contrast, reduced motion, keyboard navigation where relevant and large touch targets.
- Announce updated financial values once, not every animated frame. Avoid flashing and attention-grabbing loops. Allow recap animations to be skipped or paused.
- Preserve native safe areas, back gestures, system keyboard behavior and OS accessibility preferences. Do not override system interactions simply for brand consistency.
- Never reveal financial amounts, screenshots or receipt contents before authorization or in lock-screen notifications by default. Respect app privacy settings and conceal sensitive preview data when appropriate.
- Show actual source permissions, sync health, date coverage and model availability. iOS cannot read the general SMS inbox; explain the platform-specific alternatives without implying identical data capture.
- Use AI to suggest and explain; use the ledger to calculate. Uncertain classifications and document matches must be reviewable, editable and undoable.

## 13. UI definition of done

A feature is not done when the underlying logic merely works. Review the following before acceptance:

- [ ] Actual relevant reference frames reviewed; decisions documented, including access limitations.
- [ ] Original layout and interaction prototype approved.
- [ ] Shared semantic tokens and reusable components used.
- [ ] Light and dark theme states designed and contrast-tested.
- [ ] Loading, empty, error, offline, partial, permission-denied, pending and success states implemented where relevant.
- [ ] Entry/exit and data transitions designed; no unwanted flashes, layout jumps or stale values.
- [ ] Motion reversible and interruptible where relevant; reduced-motion mode works.
- [ ] Haptics appropriate, supported and not intrusive.
- [ ] Screen readers, large text, focus order and touch targets tested.
- [ ] Monetary values and status labels verified against deterministic ledger results.
- [ ] Scroll, selection and route state preserved through updates, back navigation and resume.
- [ ] Profiled on real Android and iOS hardware; actual frame timings recorded and jank investigated.
- [ ] Visual regression/golden tests include both themes, long merchant names and localized/large values.
- [ ] Sensitive content protected throughout navigation, app resume, notification and error states.

## 14. Open decisions

- Final icon geometry, optical centering, production exports and trademark/name clearance.
- Actual Mobbin reference frame review and original UI prototype approval.
- Final palette after contrast checks, typography/glyph/licensing validation and theme testing.
- Four versus five main navigation destinations; receipt Vault must remain discoverable.
- Final animation curves, haptics, performance thresholds and reduced-motion behavior after real device testing.
- Platform-specific behavior and visual conventions, including iOS source limitations and background processing.

This document narrows the design direction without locking unvalidated choices. It complements the product specification and should be updated when evidence changes a decision. If the older product spec's provisional palette differs, use this guide's palette as the newer proposal, pending approval; financial and platform requirements remain governed by the product spec.

---

**the money app.**  
Your money. Your business.  
Private by design. Simple by nature.
