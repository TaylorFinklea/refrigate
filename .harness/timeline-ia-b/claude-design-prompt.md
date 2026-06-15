# Claude Design prompt — Refrigate "Unified Timeline" IA redesign

Design high-fidelity screens for **Refrigate**, a native **iOS/iPadOS (SwiftUI)** client for a
self-hosted **Frigate** NVR (network video recorder). This is an information-architecture redesign,
not a feature add. A rendered HTML baseline of the target exists at
`.harness/timeline-ia-b/report.json` (view in harness-deck) — match its intent and visual language.

## Product & goal
Refrigate shows live camera feeds, AI object-detection events (person/car/animal, with scores, zones,
faces, license plates), and recorded footage. The redesign reorganizes the app around **one time
axis**: a **Unified Timeline** that fuses *detections* and *continuous recordings* on a shared spine.
Scrolling moves through time; tapping any moment opens that camera at that instant — **live** if now,
**recorded scrub** if in the past. The primary job is review-first ("what just happened across all
cameras"), with live access and notification deep-links equally fast.

## Information architecture (3 tabs)
- **Timeline** *(default landing)* — the cross-camera spine.
- **Cameras** — directory/gallery → live + that camera's own timeline.
- **Settings** — unchanged.

On iPad (regular width) Timeline + Cameras adopt a `sidebarAdaptable` split layout; iPhone uses the
tab bar.

## Design the following four screens (iPhone primary; also show iPad split + light mode)

**1. Timeline Home**
- Header: large "Timeline" title; subline "Today · N cameras live"; trailing **filter** button + a
  green **Live** pill.
- **Live-glance strip**: horizontal row of small (~84×56) live camera tiles, each with a glowing
  green live dot and name — instant "check live now."
- **Unified spine**: a left **footage rail** (solid/shaded where continuous recording exists,
  hatched where there's a gap) with **event nodes** color-coded by label. Event **cards** anchor to
  their timestamp: ~96×64 snapshot with an overlaid label chip ("Person 87%"), camera name, zone
  (amber dot + name), and a clip-length/footage affordance. Include a **gap row** ("No continuous
  footage · 1:05–12:40"). Day / camera / label filters reachable from the header.

**2. Scrubber (camera at a moment)**
- Full-bleed video; top overlay bar (back · camera name · overflow); a timestamp pill that reads
  "● Recording · Today 1:52 PM" (amber dot) for past footage or "● LIVE" (green) for now; centered
  glass play button.
- Bottom **glass scrubber panel**: a horizontal time ruler carrying the *same two layers* — a
  footage band (with gap) and color-coded event ticks — plus a draggable playhead with knob and
  hour labels. Below: **seekable event chips** ("Car 1:52", "Person 1:08"). Transport controls
  (prev/play/next, mute) and a **Jump to Live** button.

**3. Event Detail**
- 16:9 media with play overlay + duration badge.
- Title: label (e.g. "Person", 23/700) + score pill ("87%"); subline "camera · zone · time".
- 2×2 meta grid: recognized face (e.g. "Taylor ✓"), duration, top score, zone.
- **Mini-timeline** ("Around this time") locating this event among its neighbors.
- 2×2 actions: **Go Live** (primary/accent), **Open in Timeline**, **Share**, **Delete** (danger).

**4. Camera Gallery (Cameras tab)**
- Header: "Cameras" + "N cameras · M live"; trailing layout-toggle + reorder.
- 2-up grid of tiles: each with **LIVE** (green) + **REC** (amber) status badges, camera name, and a
  **latest-detection** chip color-matched to the label system. Include an **offline** tile state
  ("No signal · last seen 9:02 AM"). Tap → live + that camera's timeline.

## Visual language (dark-first NVR)
- **Palette** — bg `#0E0E11`, card `#17171C`, elevated `#1F1F26`, hairline `rgba(255,255,255,.09)`,
  fg `#F4F4F6`, muted `#94949E`, accent `#5BA8FF` (accent-bg `rgba(91,168,255,.16)`), danger
  `#FF5C5C`.
- **Label-color system** — person = blue `#5BA8FF`, car/vehicle = purple `#C792EA`, animal = green
  `#46DD86`. License plates render as a monospace purple chip; recognized faces as a name + check.
- **Status** — live = green `#46DD86` (glowing dot); recording = amber `#F6C76B`.
- **Material** — Liquid Glass (translucent blur) for the header, tab bar, and scrubber panel
  (iOS 26 enhancement; degrade to solid translucent on iOS 18). SF Pro type; tight tracking on
  titles (-0.02em); generous 14–16px card radii.
- Mood: premium, calm, legible at a glance, dark by default. Light mode is a secondary deliverable.

## Constraints
- **Feasibility**: must be buildable in SwiftUI; baseline **iOS 18+** (Liquid Glass is an iOS 26
  enhancement, not a requirement). Single codebase for iPhone + iPad.
- **No new AI features** — this is IA + UI/UX only. All intelligence is server-side Frigate.
- **Phase-6 dependency**: the *footage/scrub* layer (recorded playback, has-footage shading) depends
  on a recordings backend that **isn't built yet**. Design the full target **and** the graceful
  **events-only degraded state** (timeline + cards work; footage rail/scrubber show "recordings
  unavailable" until Phase 6 ships).

## Deliverables
High-fidelity designs for the four screens above — iPhone (primary) and iPad split layout, dark
(primary) + light, including empty/loading/offline states. Keep components consistent across screens
(cards, chips, the footage-rail/event-node system, glass panels) so they map cleanly to a SwiftUI
design system.
