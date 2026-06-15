# Refrigate — Claude Code Handoff

Build a native **iOS / iPadOS / macOS** app in **SwiftUI** for a self-hosted **Frigate NVR**.
This is an information-architecture redesign. No new AI features — all detection/recognition is server-side Frigate; the app is IA + UI/UX only. Baseline **iOS/iPadOS 18, macOS 14**. Liquid Glass (iOS/macOS 26) is an optional progressive enhancement; degrade to solid-translucent materials below it.

The approved design is the **"Signal × Track"** direction: a dense, glanceable event list with a **thick, touch-friendly time-scrubber pinned to the bottom** on phone, and a **viewer-centric three-pane** layout on iPad/Mac. The HTML mockups (`Refrigate Signal.dc.html`) are the visual source of truth — match spacing, type, and color exactly.

---

## Core concept: one Unified Timeline
Reorganize everything around a single time axis that fuses **continuous recordings** and **AI detection events** on a shared spine. Scrolling moves through time; tapping any moment opens that camera at that instant — **live if now, recorded scrub if past**. Primary job is review-first ("what just happened across all cameras"), with live access and notification deep-links equally fast.

## Information architecture (3 destinations)
- **Timeline** (default) — the cross-camera spine.
- **Cameras** — directory/gallery → live + that camera's own timeline.
- **Settings** — server connection, etc.
- iPhone: **TabView** (Timeline · Cameras · Settings).
- iPad/Mac (regular width): **NavigationSplitView** with `.sidebarAdaptable` — sidebar (destinations + camera list) → detail.

---

## Design tokens (dark = primary)
| Token | Dark | Light |
|---|---|---|
| bg | `#0E0E11` | `#EFEFF2` |
| card | `#17171C` | `#FFFFFF` |
| elevated | `#1F1F26` | `#FFFFFF` |
| hairline | `rgba(255,255,255,.09)` | `rgba(0,0,0,.08)` |
| fg | `#F4F4F6` | `#16161A` |
| muted | `#94949E` | `#6E6E78` |
| accent | `#5BA8FF` | `#2F7BE0` |
| accent-bg | `rgba(91,168,255,.16)` | `rgba(47,123,224,.12)` |
| danger | `#FF5C5C` | `#DA3B3B` |

**Label colors** (semantic, by detection class): person/face = blue `#5BA8FF` (light `#2F7BE0`); car/vehicle = purple `#C792EA` (light `#8E5BD0`); animal = green `#46DD86` (light `#1E9D57`). License plates = monospace purple chip. Recognized faces = name + green check.
**Status:** live = green `#46DD86` (glowing dot); recording = amber `#F6C76B` (light `#B07D08`).

**Type:** SF Pro, title tracking ≈ `-0.02em`. **SF Mono** for timestamps, durations, scores, IDs. Card radii 12–16 on phone, slightly tighter (8–12) in the dense list. Hit targets ≥ 44pt; the scrubber knob is a fat ~24pt circle.

**Material:** tab bar, sidebar, scrubber panel, and the bottom timeline use translucent blur (`.regularMaterial` / Liquid Glass). Snapshot/video thumbnails are real (dark) footage — keep them dark even in light mode.

---

## Shared component system (build these first)
1. **EventRow** (dense, 2-line): 52×36 thumbnail with a 2px label-color left edge; line 1 = label-color dot + `"Person 87% · Front Door"`; line 2 (muted) = `"Porch · 1:52 PM · 0:14"`; trailing chevron.
2. **EventCard** (snapshot-led, used on iPad grid): ~104×64 snapshot with overlaid label chip (`"Person 87%"`), duration badge, camera name + `zone · time` subline; label-color left border.
3. **CameraTile** (grid): dark snapshot, LIVE (green) / REC (amber) / OFFLINE (grey) badges, a thin recorded-footage bar at the bottom edge for cameras with recordings, name + latest-detection chip (color-matched). Offline = "No signal · last seen 9:02 AM" + dimmed overlay.
4. **TimeScrubber** (the signature element): a thick horizontal **filmstrip** — recorded segments rendered as footage frames, **gaps as a 45° amber hatch**, label-color event ticks overlaid, a draggable playhead with a fat knob, hour labels, and a NOW marker. Two placements: pinned bottom bar on iPhone Timeline; below the viewer on iPad/Mac. Same component, sized up on desktop.
5. **LabelChip / ScorePill / ZonePill / StatusBadge / FaceCheck** — small reusable atoms.
6. **GapRow** — "No continuous footage · 1:05–12:40 PM" inline divider.

---

## Screens

### Timeline (iPhone)
Title "Timeline" + "Today" + green **Live** pill + filter button. Horizontal **live-glance strip** of ~62×40 tiles (glowing green dot + name). Then the dense **EventRow** list (newest first) with **GapRow**s where recordings are missing. The **TimeScrubber is pinned to the bottom, above the tab bar** (thick, draggable, NOW knob).

### Scrubber / player (iPhone)
Full-bleed video; top overlay (back · camera name · overflow); timestamp pill — amber `● REC · Today 1:52 PM` for past, green `● LIVE` for now; centered glass play. Bottom glass panel: seekable event chips, the thick filmstrip scrubber with hour labels + knob, transport controls + **Jump to Live**.

### Event Detail
16:9 media + play + duration badge; title = label + score pill; subline `camera · zone · time`; 2×2 meta grid (recognized face "Taylor ✓", duration, top score, zone); **"Around this time"** mini-filmstrip locating the event among neighbors; actions: **Go Live** (accent), Open in Timeline, Share, Delete (danger).

### Cameras
Header "Cameras" + "6 cameras · 4 live" + layout toggle + reorder. 2-up **CameraTile** grid (list layout is an alternate via the toggle). Tap → live + that camera's own timeline.

### iPad & macOS (same three-pane family)
**Sidebar** (destinations + live-dotted camera list) · **center** = large viewer (camera name + REC/LIVE pill + play) with the **thick TimeScrubber + transport directly beneath** · **right** = the **Events list** (EventRows) with filter chips (All / Person / Vehicle / Animal). macOS adds standard window chrome + toolbar.

---

## Graceful degradation — Phase 6 dependency (IMPORTANT)
The continuous-recording backend (recorded playback + has-footage shading) **is not built yet**. Design and ship the **full target** AND an **events-only degraded mode**, gated behind a capability flag (`server.hasRecordings`):
- Timeline list, event cards, live view, and notifications all keep working.
- The bottom **TimeScrubber collapses to a disabled state**: flat dashed track, faint event ticks only, no footage frames/playhead, with an inline `ⓘ Recordings unavailable · events only` banner.
- The player becomes an **event-clip player**: timestamp pill reads `Event clip · 1:52 PM`; the scrub area shows `Continuous recording unavailable — jump between events`; transport allows prev/next **event** + play clip; **Jump to Live stays enabled** (live isn't part of the recording layer).

Build the capability flag now so the full scrubber drops in later with no UI rework.

---

## Data model (sketch)
- `Camera { id, name, isLive, hasRecordings, isOnline, lastSeen, latestDetection }`
- `Event { id, label(enum: person/vehicle/animal/…), score, camera, zone, start, duration, hasClip, recognizedFace?, plate? }`
- `FootageSegment { camera, start, end }` (drives recorded shading + gaps; empty in degraded mode)
- Timeline = merged, time-sorted stream of `Event`s and `FootageSegment` gaps across all cameras.
- Talk to Frigate's HTTP API for events/snapshots/clips and its stream endpoints for live; abstract behind a `FrigateClient` protocol with a mock for previews.

## States to cover
Empty (no events today), loading (skeleton rows), offline camera, server-unreachable, and the degraded recordings-unavailable mode above. Every screen ships dark (primary) + light.

## Deliverables
A buildable SwiftUI project, one codebase for iPhone + iPad + Mac. Componentize per the system above so cards/chips/scrubber/tiles are shared. Use `#Preview`s with mock data for every component and screen, dark + light.

> Visual reference: open `Refrigate Signal.dc.html` — sections cover iPhone (dark + light), iPad split, macOS, and the degraded Phase-6 state. Match it.
