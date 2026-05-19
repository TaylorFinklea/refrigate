# Phase 1B — Live View, Grid, Design System Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a real design system, live thumbnails on the cameras list, a multi-camera Grid tab, a Camera Detail screen with WebRTC-default / HLS-fallback live video, and silent re-login when the Frigate cookie expires.

**Architecture:** Builds on Plan 1A. Adds a `DesignSystem/` folder with tokens + 5 primitive components, a `ThumbnailService` actor for snapshot polling, a `Streaming/` layer with a `StreamPlayer` protocol implemented by both HLS and WebRTC players coordinated by a `StreamCoordinator`, a new Grid tab, a Camera Detail screen pushed from list/grid, and a `ReloginInterceptor` wrapping `FrigateClient` calls.

**Tech Stack:** Swift 5.10+ · SwiftUI · Swift Concurrency · Swift Testing · AVKit (HLS) · `stasel/WebRTC` SwiftPM package (Chromium WebRTC for receive-only playback) · existing `KeychainAccess` + xcodegen toolchain from Plan 1A.

---

## Conventions Used in Every Task

- **TDD:** failing test first, watch it fail, minimal implementation, watch it pass, commit.
- **Working directory:** `/Users/tfinklea/git/refrigate/` for shell commands.
- **Test command:** `make test` (configured in Plan 1A to use the `Refrigate-Test` simulator).
- **Build command:** `make build`.
- **Branch:** continue on `phase-1a` (per user decision — Plans 1A, 1B, 1C will all land before merging to `main`).
- **Commit footer:** every commit ends with `Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>`.

---

## File Structure

New files this plan creates:

```
ios/Refrigate/
├── DesignSystem/
│   ├── Tokens/
│   │   ├── Color+Ref.swift                       # semantic color tokens
│   │   ├── Spacing+Ref.swift                     # 4/8/12/16/24 pt scale
│   │   └── Typography+Ref.swift                  # Dynamic Type-based font tokens
│   └── Components/
│       ├── RefCard.swift                         # rounded elevated surface
│       ├── RefChip.swift                         # small rounded label
│       ├── RefStateView.swift                    # loading/empty/error
│       ├── RefMetricRow.swift                    # label-value pair
│       └── RefThumbnail.swift                    # async thumbnail with refresh
├── Thumbnails/
│   ├── ThumbnailKey.swift                        # camera-name-keyed identifier
│   └── ThumbnailService.swift                    # actor managing per-camera state
├── Streaming/
│   ├── StreamPlayer.swift                        # protocol + State enum
│   ├── HLSPlayer.swift                           # AVPlayer wrapper
│   ├── WebRTCPlayer.swift                        # RTCPeerConnection wrapper
│   ├── StreamCoordinator.swift                   # WebRTC-first, HLS-fallback
│   └── VideoSurface.swift                        # UIViewRepresentable bridge
├── Features/
│   ├── Cameras/
│   │   └── CamerasListRow.swift                  # extracted row view
│   ├── Grid/
│   │   ├── GridScreen.swift
│   │   └── GridTile.swift
│   └── CameraDetail/
│       ├── CameraDetailScreen.swift
│       ├── CameraDetailViewModel.swift
│       └── MetadataSection.swift
└── Frigate/
    └── ReloginInterceptor.swift                  # 401 → relogin → retry

ios/RefrigateTests/
├── CameraDisplayNameTests.swift
├── ThumbnailServiceTests.swift
├── StreamCoordinatorTests.swift
└── ReloginInterceptorTests.swift
```

Modified files:
- `ios/project.yml` — add `stasel/WebRTC` SwiftPM dependency.
- `ios/Refrigate/Frigate/Models/Camera.swift` — add `displayName` computed property.
- `ios/Refrigate/Frigate/FrigateClient.swift` — add `snapshotURL`, `hlsURL`, `webrtcURL` helpers.
- `ios/Refrigate/Features/Cameras/CamerasListScreen.swift` — use `CamerasListRow` with thumbnails.
- `ios/Refrigate/App/RootView.swift` — add Grid tab; wire CameraDetail navigation.

---

## Sub-phase 1 · Design System Foundation

### Task 1: Semantic color, spacing, and typography tokens

**Files:**
- Create: `ios/Refrigate/DesignSystem/Tokens/Color+Ref.swift`
- Create: `ios/Refrigate/DesignSystem/Tokens/Spacing+Ref.swift`
- Create: `ios/Refrigate/DesignSystem/Tokens/Typography+Ref.swift`

- [ ] **Step 1: Write Color+Ref.swift**

```swift
import SwiftUI

extension Color {
    /// Primary canvas background — full-bleed surface behind every screen.
    static let refSurface = Color(light: .white, dark: Color(red: 0.07, green: 0.07, blue: 0.08))
    /// Elevated surface — cards, list rows, modal sheets.
    static let refSurfaceElevated = Color(light: Color(white: 0.97), dark: Color(red: 0.12, green: 0.12, blue: 0.14))
    /// Primary text / iconography.
    static let refForeground = Color(light: .black, dark: .white)
    /// Secondary text — supporting copy, metadata.
    static let refForegroundMuted = Color(light: Color(white: 0.45), dark: Color(white: 0.65))
    /// Accent / primary action.
    static let refAccent = Color(light: Color(red: 0.0, green: 0.48, blue: 1.0), dark: Color(red: 0.39, green: 0.71, blue: 1.0))
    /// Destructive / error.
    static let refDanger = Color(light: Color(red: 0.85, green: 0.16, blue: 0.18), dark: Color(red: 1.0, green: 0.4, blue: 0.4))
    /// Affirmative / success.
    static let refSuccess = Color(light: Color(red: 0.13, green: 0.55, blue: 0.13), dark: Color(red: 0.43, green: 0.82, blue: 0.43))
}

private extension Color {
    init(light: Color, dark: Color) {
        self.init(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }
}
```

- [ ] **Step 2: Write Spacing+Ref.swift**

```swift
import CoreGraphics

enum Spacing {
    static let refXS: CGFloat = 4
    static let refS:  CGFloat = 8
    static let refM:  CGFloat = 12
    static let refL:  CGFloat = 16
    static let refXL: CGFloat = 24
}
```

- [ ] **Step 3: Write Typography+Ref.swift**

```swift
import SwiftUI

extension Font {
    /// Large page title (cameras list header, detail screen camera name).
    static let refTitle = Font.system(.title2, design: .default, weight: .semibold)
    /// Section header / card title.
    static let refHeadline = Font.system(.headline, design: .default, weight: .semibold)
    /// Default body copy.
    static let refBody = Font.system(.body, design: .default)
    /// Caption / metadata.
    static let refCaption = Font.system(.caption, design: .default)
    /// Monospaced — used for raw IDs, URLs.
    static let refMono = Font.system(.callout, design: .monospaced)
}
```

- [ ] **Step 4: Build to verify tokens compile**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 5: Commit**

```bash
git add ios/Refrigate/DesignSystem/Tokens/ ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add semantic color, spacing, and typography tokens

Plan 1B's design system foundation. Colors carry light + dark variants
keyed by trait collection, spacing is a 4/8/12/16/24 pt scale, and the
type tokens build on Dynamic Type so accessibility text sizing keeps
working. No call sites yet — the primitive components in Task 2 are
the first consumers.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 2: Design-system primitives — RefCard, RefChip, RefStateView, RefMetricRow

**Files:**
- Create: `ios/Refrigate/DesignSystem/Components/RefCard.swift`
- Create: `ios/Refrigate/DesignSystem/Components/RefChip.swift`
- Create: `ios/Refrigate/DesignSystem/Components/RefStateView.swift`
- Create: `ios/Refrigate/DesignSystem/Components/RefMetricRow.swift`

- [ ] **Step 1: Write RefCard.swift**

```swift
import SwiftUI

struct RefCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(Spacing.refL)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.refSurfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
```

- [ ] **Step 2: Write RefChip.swift**

```swift
import SwiftUI

struct RefChip: View {
    let text: String
    var tint: Color = .refAccent

    var body: some View {
        Text(text)
            .font(.refCaption)
            .padding(.horizontal, Spacing.refS)
            .padding(.vertical, Spacing.refXS)
            .background(tint.opacity(0.18), in: Capsule())
            .foregroundStyle(tint)
    }
}
```

- [ ] **Step 3: Write RefStateView.swift**

```swift
import SwiftUI

struct RefStateView: View {
    enum Style {
        case loading(message: String)
        case empty(title: String, message: String, systemImage: String)
        case error(title: String, message: String)
    }

    let style: Style

    var body: some View {
        switch style {
        case .loading(let message):
            VStack(spacing: Spacing.refL) {
                ProgressView()
                Text(message).font(.refBody).foregroundStyle(Color.refForegroundMuted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .empty(let title, let message, let systemImage):
            ContentUnavailableView {
                Label(title, systemImage: systemImage)
            } description: {
                Text(message)
            }

        case .error(let title, let message):
            ContentUnavailableView {
                Label(title, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.refDanger)
            } description: {
                Text(message)
            }
        }
    }
}
```

- [ ] **Step 4: Write RefMetricRow.swift**

```swift
import SwiftUI

struct RefMetricRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(.refBody)
                .foregroundStyle(Color.refForeground)
            Spacer()
            Text(value)
                .font(.refBody)
                .foregroundStyle(Color.refForegroundMuted)
        }
    }
}
```

- [ ] **Step 5: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 6: Commit**

```bash
git add ios/Refrigate/DesignSystem/Components/ ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add design-system primitives (Card, Chip, StateView, MetricRow)

The four building blocks the rest of Plan 1B composes from.
RefStateView absorbs the ad-hoc ContentUnavailableView usages so
loading / empty / error states stay consistent across screens.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Sub-phase 2 · Camera Name Prettification

### Task 3: `Camera.displayName` helper with full corner-case coverage

**Files:**
- Create: `ios/RefrigateTests/CameraDisplayNameTests.swift`
- Modify: `ios/Refrigate/Frigate/Models/Camera.swift`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import Refrigate

@Suite struct CameraDisplayNameTests {
    private func camera(named name: String) -> Camera {
        Camera(name: name, enabled: true, trackedObjects: [], hasAudio: false)
    }

    @Test func splitsTrailingDigits() {
        #expect(camera(named: "frontdoor01").displayName == "Frontdoor 01")
        #expect(camera(named: "cam1").displayName == "Cam 1")
    }

    @Test func replacesUnderscoresWithSpaces() {
        #expect(camera(named: "front_door").displayName == "Front Door")
    }

    @Test func replacesHyphensWithSpaces() {
        #expect(camera(named: "front-door-03").displayName == "Front Door 03")
    }

    @Test func preservesAlreadyTitleCasedNames() {
        #expect(camera(named: "Driveway").displayName == "Driveway")
    }

    @Test func handlesMixedSeparatorsAndNumbers() {
        #expect(camera(named: "north_grass_2").displayName == "North Grass 2")
        #expect(camera(named: "main-garage10").displayName == "Main Garage 10")
    }

    @Test func leavesAllDigitsAndEmptyStringsAlone() {
        #expect(camera(named: "").displayName == "")
        #expect(camera(named: "01").displayName == "01")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `make test`
Expected: FAIL — `Camera.displayName` not found.

- [ ] **Step 3: Add `displayName` to Camera.swift**

Replace `ios/Refrigate/Frigate/Models/Camera.swift` with:

```swift
import Foundation

struct Camera: Equatable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let enabled: Bool
    let trackedObjects: [String]
    let hasAudio: Bool

    /// UI-friendly version of `name`. Splits trailing digit runs into a separate
    /// word, replaces `_` and `-` with spaces, and title-cases the rest.
    var displayName: String {
        guard !name.isEmpty else { return name }

        let separated = name.replacingOccurrences(of: "_", with: " ")
                            .replacingOccurrences(of: "-", with: " ")

        // Split off any contiguous trailing digit run.
        var trailingDigits = ""
        var withoutDigits = separated
        while let last = withoutDigits.last, last.isNumber {
            trailingDigits = String(last) + trailingDigits
            withoutDigits.removeLast()
        }
        let trimmed = withoutDigits.trimmingCharacters(in: .whitespaces)

        if trimmed.isEmpty { return name }  // all-digit names stay raw

        let words = trimmed.split(separator: " ").map { word -> String in
            guard let first = word.first else { return String(word) }
            return first.uppercased() + word.dropFirst()
        }
        let prettyWords = words.joined(separator: " ")
        if trailingDigits.isEmpty { return prettyWords }
        return "\(prettyWords) \(trailingDigits)"
    }
}
```

- [ ] **Step 4: Run tests**

Run: `make test`
Expected: PASS — all 6 `CameraDisplayNameTests` pass.

- [ ] **Step 5: Commit**

```bash
git add ios/Refrigate/Frigate/Models/Camera.swift ios/RefrigateTests/CameraDisplayNameTests.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add Camera.displayName for UI-friendly camera names

Pure function over the raw Frigate name: replaces _ and - with spaces,
splits off trailing digit runs, and title-cases the rest. The raw name
stays the source of truth for API calls; displayName is what the UI
shows. Six tests cover the corner cases (mixed separators, all-digit,
empty, already-cased).

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Sub-phase 3 · Snapshot URLs and ThumbnailService

### Task 4: Snapshot/HLS/WebRTC URL helpers on FrigateClient

**Files:**
- Modify: `ios/Refrigate/Frigate/FrigateClient.swift`

- [ ] **Step 1: Add URL helpers to FrigateClient**

Replace `ios/Refrigate/Frigate/FrigateClient.swift` with:

```swift
import Foundation

struct FrigateClient: Sendable {
    var http: FrigateHTTPClient

    func config() async throws -> FrigateConfig {
        try await http.get("/api/config")
    }

    func cameras() async throws -> [Camera] {
        try await config().cameras
    }

    /// Performs Frigate's JWT login. Frigate responds with HTTP 200 and sets the JWT in an
    /// `httponly` cookie named `frigate_token`; the response body is empty or `{}`. We don't
    /// extract a token — URLSession's `HTTPCookieStorage` captures the cookie automatically
    /// and includes it on subsequent requests to the same host.
    func login(username: String, password: String) async throws {
        struct Body: Encodable { let user: String; let password: String }
        try await http.post("/api/login", body: Body(user: username, password: password))
    }

    /// URL of the latest snapshot JPEG for a camera. Refreshes whenever Frigate
    /// processes a new frame.
    func snapshotURL(camera: String) -> URL {
        URL(string: "/api/\(camera)/latest.jpg", relativeTo: http.baseURL)!
    }

    /// URL of the master HLS playlist for a camera.
    func hlsURL(camera: String) -> URL {
        URL(string: "/api/\(camera)/master.m3u8", relativeTo: http.baseURL)!
    }

    /// URL of the go2rtc WebRTC offer/answer endpoint for a camera.
    func webrtcURL(camera: String) -> URL {
        URL(string: "/live/webrtc/api/webrtc?src=\(camera)", relativeTo: http.baseURL)!
    }
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Frigate/FrigateClient.swift
git commit -m "$(cat <<'EOF'
feat: add snapshot/HLS/WebRTC URL helpers to FrigateClient

Centralizes the Frigate URL conventions so call sites don't construct
paths inline. snapshotURL feeds the thumbnail service in Task 6,
hlsURL feeds the HLS player in Task 13, and webrtcURL feeds the
WebRTC player in Task 18.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 5: ThumbnailKey value type

**Files:**
- Create: `ios/Refrigate/Thumbnails/ThumbnailKey.swift`

- [ ] **Step 1: Write ThumbnailKey.swift**

```swift
import Foundation

/// Identifies a thumbnail target. Currently just the camera name, but expressed
/// as a struct so we can grow it later (size variants, etc.) without breaking
/// the ThumbnailService surface.
struct ThumbnailKey: Hashable, Sendable {
    let camera: String
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Thumbnails/ThumbnailKey.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add ThumbnailKey value type

Hashable identifier the thumbnail service keys its cache by. Wrapping
the camera name in a struct (instead of using String directly) leaves
room to add size variants without breaking callers.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 6: `ThumbnailService` actor with TDD

**Files:**
- Create: `ios/RefrigateTests/ThumbnailServiceTests.swift`
- Create: `ios/Refrigate/Thumbnails/ThumbnailService.swift`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
import Foundation
import UIKit
@testable import Refrigate

@Suite struct ThumbnailServiceTests {

    private func jpegData() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        let image = renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        return image.jpegData(compressionQuality: 0.8)!
    }

    @Test func fetchesAndCachesImage() async throws {
        let session = MockHTTPSession.ok(jpegData: jpegData(), url: URL(string: "https://frigate.local/api/cam/latest.jpg")!)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        let image = try await service.image(for: ThumbnailKey(camera: "cam"))
        #expect(image.size.width > 0)

        // Second call within freshness window returns the cached image (no new request).
        let initialRequests = session.requests.count
        _ = try await service.image(for: ThumbnailKey(camera: "cam"))
        #expect(session.requests.count == initialRequests)
    }

    @Test func refreshFetchesEvenIfCached() async throws {
        let session = MockHTTPSession.ok(jpegData: jpegData(), url: URL(string: "https://frigate.local/api/cam/latest.jpg")!)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        _ = try await service.image(for: ThumbnailKey(camera: "cam"))
        let firstCount = session.requests.count
        _ = try await service.refresh(ThumbnailKey(camera: "cam"))
        #expect(session.requests.count == firstCount + 1)
    }

    @Test func surfacesHTTPFailures() async throws {
        let session = MockHTTPSession.status(503)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        await #expect(throws: (any Error).self) {
            _ = try await service.image(for: ThumbnailKey(camera: "cam"))
        }
    }
}

extension MockHTTPSession {
    /// Convenience for thumbnail tests: respond with a JPEG payload for any request.
    static func ok(jpegData: Data, url: URL) -> MockHTTPSession {
        MockHTTPSession { request in
            let response = HTTPURLResponse(url: request.url ?? url, statusCode: 200, httpVersion: "HTTP/2",
                                           headerFields: ["Content-Type": "image/jpeg"])!
            return (jpegData, response)
        }
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `make test`
Expected: FAIL — `ThumbnailService` not found.

- [ ] **Step 3: Implement ThumbnailService**

```swift
import Foundation
import UIKit

actor ThumbnailService {
    private struct Entry {
        var image: UIImage
        var fetchedAt: Date
    }

    private var cache: [ThumbnailKey: Entry] = [:]
    private var inFlight: [ThumbnailKey: Task<UIImage, Error>] = [:]
    private let session: HTTPSession
    private let baseURL: URL
    private let freshness: TimeInterval

    init(session: HTTPSession, baseURL: URL, freshness: TimeInterval = 2) {
        self.session = session
        self.baseURL = baseURL
        self.freshness = freshness
    }

    func image(for key: ThumbnailKey) async throws -> UIImage {
        if let entry = cache[key], Date().timeIntervalSince(entry.fetchedAt) < freshness {
            return entry.image
        }
        return try await fetch(key)
    }

    func refresh(_ key: ThumbnailKey) async throws -> UIImage {
        try await fetch(key, force: true)
    }

    private func fetch(_ key: ThumbnailKey, force: Bool = false) async throws -> UIImage {
        if !force, let existing = inFlight[key] {
            return try await existing.value
        }

        let task = Task<UIImage, Error> { [session, baseURL] in
            let url = URL(string: "/api/\(key.camera)/latest.jpg", relativeTo: baseURL)!
            let request = URLRequest(url: url, timeoutInterval: 10)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw FrigateError.http(status: (response as? HTTPURLResponse)?.statusCode ?? -1, body: nil)
            }
            guard let image = UIImage(data: data) else {
                throw FrigateError.decoding("not a jpeg")
            }
            return image
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }

        let image = try await task.value
        cache[key] = Entry(image: image, fetchedAt: Date())
        return image
    }
}
```

- [ ] **Step 4: Run tests**

Run: `make test`
Expected: PASS — 3/3 `ThumbnailServiceTests` plus all prior suites.

- [ ] **Step 5: Commit**

```bash
git add ios/Refrigate/Thumbnails/ThumbnailService.swift ios/RefrigateTests/ThumbnailServiceTests.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add ThumbnailService actor with caching and in-flight de-dup

Actor manages per-camera snapshot fetches: in-memory cache with a
configurable freshness window, in-flight de-duplication so the same
key fetched by N concurrent callers makes one HTTP request, and a
force-refresh path for polling. Errors surface as FrigateError so
call sites can handle them uniformly.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 7: `RefThumbnail` view with polling on appear

**Files:**
- Create: `ios/Refrigate/DesignSystem/Components/RefThumbnail.swift`

- [ ] **Step 1: Write RefThumbnail.swift**

```swift
import SwiftUI

struct RefThumbnail: View {
    let camera: String
    let service: ThumbnailService
    var refreshInterval: TimeInterval = 10
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var pollTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.refSurfaceElevated
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .clipped()
            } else {
                Image(systemName: "camera")
                    .font(.title2)
                    .foregroundStyle(Color.refForegroundMuted)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onAppear { startPolling() }
        .onDisappear { stopPolling() }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor in
            let key = ThumbnailKey(camera: camera)
            if let first = try? await service.image(for: key) { self.image = first }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(refreshInterval))
                if Task.isCancelled { return }
                if let next = try? await service.refresh(key) { self.image = next }
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/DesignSystem/Components/RefThumbnail.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add RefThumbnail view with polling lifecycle

SwiftUI view that asks ThumbnailService for the current image on
appear, then polls on the supplied interval until disappear. The
polling task is cancelled cleanly when the view goes off-screen so
scrolling a long camera list doesn't accumulate background fetches.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 8: Add thumbnails to the cameras list

**Files:**
- Create: `ios/Refrigate/Features/Cameras/CamerasListRow.swift`
- Modify: `ios/Refrigate/Features/Cameras/CamerasListScreen.swift`
- Modify: `ios/Refrigate/App/RootView.swift`

- [ ] **Step 1: Create CamerasListRow.swift**

```swift
import SwiftUI

struct CamerasListRow: View {
    let camera: Camera
    let service: ThumbnailService

    var body: some View {
        HStack(spacing: Spacing.refL) {
            RefThumbnail(camera: camera.name, service: service)
                .frame(width: 72, height: 48)

            VStack(alignment: .leading, spacing: Spacing.refXS) {
                HStack(spacing: Spacing.refS) {
                    Text(camera.displayName)
                        .font(.refHeadline)
                        .foregroundStyle(Color.refForeground)
                    if !camera.enabled {
                        RefChip(text: "disabled", tint: .refForegroundMuted)
                    }
                }
                if !camera.trackedObjects.isEmpty {
                    Text(camera.trackedObjects.joined(separator: " · "))
                        .font(.refCaption)
                        .foregroundStyle(Color.refForegroundMuted)
                }
            }

            Spacer()

            if camera.hasAudio {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundStyle(Color.refForegroundMuted)
                    .imageScale(.small)
            }
        }
        .padding(.vertical, Spacing.refXS)
    }
}
```

- [ ] **Step 2: Update CamerasListScreen.swift to use the row and accept a ThumbnailService**

Replace `ios/Refrigate/Features/Cameras/CamerasListScreen.swift` with:

```swift
import SwiftUI

@MainActor
@Observable
final class CamerasViewModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded([Camera])
        case failed(String)
    }

    var state: State = .idle
    private let client: FrigateClient

    init(client: FrigateClient) {
        self.client = client
    }

    func load() async {
        state = .loading
        do {
            let cameras = try await client.cameras()
            state = .loaded(cameras)
        } catch {
            state = .failed(String(describing: error))
        }
    }
}

struct CamerasListScreen: View {
    @State var viewModel: CamerasViewModel
    let thumbnails: ThumbnailService
    var onSignOut: () -> Void = {}
    var onSelectCamera: (Camera) -> Void = { _ in }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Cameras")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Sign Out", role: .destructive, action: onSignOut)
                    }
                }
                .task { await viewModel.load() }
                .refreshable { await viewModel.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            RefStateView(style: .loading(message: "Loading cameras..."))
        case .loaded(let cameras):
            if cameras.isEmpty {
                RefStateView(style: .empty(
                    title: "No Cameras",
                    message: "Your Frigate server isn't reporting any cameras.",
                    systemImage: "camera"
                ))
            } else {
                List(cameras) { camera in
                    Button { onSelectCamera(camera) } label: {
                        CamerasListRow(camera: camera, service: thumbnails)
                    }
                    .buttonStyle(.plain)
                }
            }
        case .failed(let message):
            RefStateView(style: .error(title: "Couldn't load cameras", message: message))
        }
    }
}
```

- [ ] **Step 3: Update RootView.swift to construct and inject the ThumbnailService**

Replace `ios/Refrigate/App/RootView.swift` with:

```swift
import SwiftUI

@MainActor
struct RootView: View {
    @State private var profileStore = ServerProfileStore()
    private let keychain = KeychainStore()
    private let session: HTTPSession = URLSession.shared

    var body: some View {
        Group {
            if let profile = profileStore.active {
                connectedView(for: profile)
            } else {
                ConnectionScreen(
                    viewModel: ConnectionViewModel(
                        session: session,
                        profileStore: profileStore,
                        keychain: keychain
                    )
                )
            }
        }
    }

    @ViewBuilder
    private func connectedView(for profile: ServerProfile) -> some View {
        let client = makeClient(for: profile)
        let camerasVM = CamerasViewModel(client: client)
        let thumbnails = ThumbnailService(session: session, baseURL: profile.serverURL)

        TabView {
            CamerasListScreen(
                viewModel: camerasVM,
                thumbnails: thumbnails,
                onSignOut: signOut
            )
            .tabItem { Label("Cameras", systemImage: "camera") }

            NavigationStack {
                SettingsScreen(profile: profile, onSignOut: signOut)
            }
            .tabItem { Label("Settings", systemImage: "gear") }
        }
    }

    private func makeClient(for profile: ServerProfile) -> FrigateClient {
        var http = FrigateHTTPClient(baseURL: profile.serverURL, session: session)
        if let credential = try? keychain.load(for: profile.id) {
            switch credential {
            case .bearer(let token):
                http.authorization = .bearer(token)
            case .basic(let user, let pass):
                http.authorization = .basic(username: user, password: pass)
            case .frigateLogin:
                break
            }
        }
        return FrigateClient(http: http)
    }

    private func signOut() {
        if let profile = profileStore.active {
            try? keychain.clear(for: profile.id)
        }
        profileStore.clear()
    }
}
```

- [ ] **Step 4: Build and run**

Run: `make build`
Expected: `Build Succeeded`.

Then open the simulator (`open -a Simulator`) and run from Xcode. Verify cameras list now shows thumbnails next to each camera name. Thumbnails should refresh every 10s while the list is in front.

- [ ] **Step 5: Commit**

```bash
git add ios/Refrigate/Features/Cameras/ ios/Refrigate/App/RootView.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: render live-ish thumbnails next to each camera row

CamerasListScreen now uses CamerasListRow which embeds RefThumbnail.
Row width is fixed (72x48) so the list keeps a uniform rhythm. The
ThumbnailService is constructed once per connected session inside
RootView so all rows share the cache. Pretty names land too -
Camera.displayName replaces the raw Frigate identifier.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Sub-phase 4 · Grid Tab

### Task 9: GridTile component

**Files:**
- Create: `ios/Refrigate/Features/Grid/GridTile.swift`

- [ ] **Step 1: Write GridTile.swift**

```swift
import SwiftUI

struct GridTile: View {
    let camera: Camera
    let service: ThumbnailService
    var onTap: (Camera) -> Void

    var body: some View {
        Button { onTap(camera) } label: {
            VStack(alignment: .leading, spacing: Spacing.refS) {
                RefThumbnail(camera: camera.name, service: service, refreshInterval: 5)
                    .aspectRatio(16.0/9.0, contentMode: .fit)
                HStack {
                    Text(camera.displayName)
                        .font(.refHeadline)
                        .foregroundStyle(Color.refForeground)
                        .lineLimit(1)
                    Spacer()
                    if camera.hasAudio {
                        Image(systemName: "speaker.wave.2.fill")
                            .foregroundStyle(Color.refForegroundMuted)
                            .imageScale(.small)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Features/Grid/GridTile.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add GridTile for the multi-camera grid view

Single tile composed of a 16:9 thumbnail with a 5s refresh cadence
and a label row beneath it. Wrapped in a plain-style button so the
parent grid can route taps to the Camera Detail screen.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 10: GridScreen with adaptive columns

**Files:**
- Create: `ios/Refrigate/Features/Grid/GridScreen.swift`

- [ ] **Step 1: Write GridScreen.swift**

```swift
import SwiftUI

struct GridScreen: View {
    @State var viewModel: CamerasViewModel
    let thumbnails: ThumbnailService
    var onSelectCamera: (Camera) -> Void = { _ in }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Grid")
                .task { await viewModel.load() }
                .refreshable { await viewModel.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            RefStateView(style: .loading(message: "Loading cameras..."))
        case .loaded(let cameras):
            if cameras.isEmpty {
                RefStateView(style: .empty(
                    title: "No Cameras",
                    message: "Your Frigate server isn't reporting any cameras.",
                    systemImage: "camera"
                ))
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: Spacing.refL) {
                        ForEach(cameras) { camera in
                            GridTile(camera: camera, service: thumbnails, onTap: onSelectCamera)
                        }
                    }
                    .padding(Spacing.refL)
                }
            }
        case .failed(let message):
            RefStateView(style: .error(title: "Couldn't load cameras", message: message))
        }
    }

    private var gridColumns: [GridItem] {
        let columnCount = horizontalSizeClass == .regular ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: Spacing.refL), count: columnCount)
    }
}
```

> **Note on iPad landscape 4-column layout:** the spec calls for 4 columns on iPad landscape. SwiftUI's `horizontalSizeClass` doesn't distinguish iPad portrait from iPad landscape directly. Achieving 4 columns requires `@Environment(\.verticalSizeClass)` or measuring with `GeometryReader`. We're punting the 4th column to a polish pass after Plan 1B ships — `compact` (2 cols) on iPhone, `regular` (3 cols) on iPad is a strong default.

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Features/Grid/GridScreen.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add GridScreen with adaptive 2/3-column layout

LazyVGrid feeds the cameras into a scrollable grid. Column count is
keyed off horizontalSizeClass: 2 on iPhone, 3 on iPad. The fourth
column for iPad-landscape from the spec is deferred to a polish pass
since SwiftUI size classes don't distinguish iPad portrait from
landscape cleanly.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 11: Wire Grid tab into RootView

**Files:**
- Modify: `ios/Refrigate/App/RootView.swift`

- [ ] **Step 1: Add the Grid tab**

Replace the `connectedView` function in `ios/Refrigate/App/RootView.swift` with:

```swift
    @ViewBuilder
    private func connectedView(for profile: ServerProfile) -> some View {
        let client = makeClient(for: profile)
        let thumbnails = ThumbnailService(session: session, baseURL: profile.serverURL)

        TabView {
            CamerasListScreen(
                viewModel: CamerasViewModel(client: client),
                thumbnails: thumbnails,
                onSignOut: signOut
            )
            .tabItem { Label("Cameras", systemImage: "list.bullet") }

            GridScreen(
                viewModel: CamerasViewModel(client: client),
                thumbnails: thumbnails
            )
            .tabItem { Label("Grid", systemImage: "square.grid.2x2") }

            NavigationStack {
                SettingsScreen(profile: profile, onSignOut: signOut)
            }
            .tabItem { Label("Settings", systemImage: "gear") }
        }
    }
```

- [ ] **Step 2: Build and run in simulator**

Run: `make build`
Expected: `Build Succeeded`.

Run the app. Verify:
- Three tabs: Cameras / Grid / Settings.
- Grid shows all cameras in 2 columns on iPhone, 3 columns on iPad.
- Tile thumbnails refresh every 5s while the Grid tab is selected.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/App/RootView.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add Grid tab to the connected app

Three-tab navigation (Cameras / Grid / Settings) lands. Both Cameras
and Grid share the same ThumbnailService so their caches don't
duplicate. Each tab owns a separate CamerasViewModel since the screens
load independently.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Sub-phase 5 · HLS Live View and Camera Detail

### Task 12: `StreamPlayer` protocol and `StreamState` enum

**Files:**
- Create: `ios/Refrigate/Streaming/StreamPlayer.swift`

- [ ] **Step 1: Write StreamPlayer.swift**

```swift
import UIKit

enum StreamState: Equatable, Sendable {
    case idle
    case connecting
    case playing
    case failed(reason: String)
}

@MainActor
protocol StreamPlayer: AnyObject {
    /// The view that should be embedded by the SwiftUI hosting surface. The view's
    /// content updates as the player connects, plays, or fails.
    var view: UIView { get }

    /// Begin connecting + playback.
    func start()

    /// Stop and tear down resources.
    func stop()

    /// Toggle audio.
    func setMuted(_ muted: Bool)

    /// AsyncStream of the player's state for SwiftUI to observe.
    var states: AsyncStream<StreamState> { get }
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Streaming/StreamPlayer.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: define StreamPlayer protocol and StreamState enum

Minimal contract both HLSPlayer (Task 13) and WebRTCPlayer (Task 18)
conform to. UIView ownership lives behind the protocol so the SwiftUI
VideoSurface (Task 14) doesn't care which technology is rendering.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 13: `HLSPlayer` wrapping AVPlayer + AVPlayerLayer

**Files:**
- Create: `ios/Refrigate/Streaming/HLSPlayer.swift`

- [ ] **Step 1: Write HLSPlayer.swift**

```swift
import AVFoundation
import UIKit

@MainActor
final class HLSPlayer: NSObject, StreamPlayer {
    private final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    let url: URL
    let view: UIView

    private let player = AVPlayer()
    private let playerView = PlayerView()
    private var statusObservation: NSKeyValueObservation?
    private var stateContinuation: AsyncStream<StreamState>.Continuation?
    let states: AsyncStream<StreamState>

    init(url: URL) {
        self.url = url
        self.view = playerView
        var continuation: AsyncStream<StreamState>.Continuation!
        self.states = AsyncStream { continuation = $0 }
        super.init()
        self.stateContinuation = continuation
        playerView.playerLayer.player = player
        playerView.playerLayer.videoGravity = .resizeAspect
    }

    func start() {
        stateContinuation?.yield(.connecting)
        let item = AVPlayerItem(url: url)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    self.stateContinuation?.yield(.playing)
                case .failed:
                    self.stateContinuation?.yield(.failed(reason: item.error?.localizedDescription ?? "playback failed"))
                default:
                    break
                }
            }
        }
        player.replaceCurrentItem(with: item)
        player.isMuted = true
        player.play()
    }

    func stop() {
        statusObservation?.invalidate()
        statusObservation = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        stateContinuation?.yield(.idle)
    }

    func setMuted(_ muted: Bool) {
        player.isMuted = muted
    }
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Streaming/HLSPlayer.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add HLSPlayer wrapping AVPlayer + AVPlayerLayer

Conforms to StreamPlayer. Backing view is a UIView subclass that
exposes its AVPlayerLayer so the player can render directly without
an extra layer hierarchy. State transitions are driven by KVO on the
AVPlayerItem status (readyToPlay -> playing, failed -> failed).

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 14: `VideoSurface` UIViewRepresentable

**Files:**
- Create: `ios/Refrigate/Streaming/VideoSurface.swift`

- [ ] **Step 1: Write VideoSurface.swift**

```swift
import SwiftUI

/// SwiftUI bridge that hosts whichever UIView a stream player (or coordinator)
/// hands in. Takes a closure rather than the player directly so callers in
/// Task 21 can return a view backed by a swappable coordinator without forcing
/// us to change the SwiftUI bridge type.
struct VideoSurface: UIViewRepresentable {
    let viewProvider: () -> UIView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        attach(viewProvider(), to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        // Re-attach whenever SwiftUI re-evaluates. Cheap (one teardown + add)
        // and lets the coordinator-driven swap in Task 21 work transparently.
        let current = uiView.subviews.first
        let desired = viewProvider()
        if current !== desired {
            uiView.subviews.forEach { $0.removeFromSuperview() }
            attach(desired, to: uiView)
        }
    }

    private func attach(_ view: UIView, to container: UIView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Streaming/VideoSurface.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add VideoSurface UIViewRepresentable bridge

Hosts whichever StreamPlayer.view the caller hands in inside a SwiftUI
view tree. The player owns rendering; this bridge just gives the video
view a stable parent and full-bleed constraints.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 15: `CameraDetailViewModel`

**Files:**
- Create: `ios/Refrigate/Features/CameraDetail/CameraDetailViewModel.swift`

- [ ] **Step 1: Write CameraDetailViewModel.swift**

```swift
import Foundation
import Observation

@MainActor
@Observable
final class CameraDetailViewModel {
    let camera: Camera
    var streamState: StreamState = .idle
    var muted: Bool = true
    var preferWebRTC: Bool = true

    let player: any StreamPlayer

    init(camera: Camera, player: any StreamPlayer) {
        self.camera = camera
        self.player = player
    }

    func start() {
        player.start()
        Task { [player] in
            for await state in player.states {
                await MainActor.run { self.streamState = state }
            }
        }
    }

    func stop() {
        player.stop()
    }

    func toggleMute() {
        muted.toggle()
        player.setMuted(muted)
    }
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Features/CameraDetail/CameraDetailViewModel.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add CameraDetailViewModel

Owns the StreamPlayer instance for a given camera, mirrors its state
stream onto the main actor for SwiftUI observation, and exposes mute
+ preferWebRTC toggles. View-model lifecycle (start on appear, stop
on disappear) is driven by the screen in the next task.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 16: `MetadataSection` view

**Files:**
- Create: `ios/Refrigate/Features/CameraDetail/MetadataSection.swift`

- [ ] **Step 1: Write MetadataSection.swift**

```swift
import SwiftUI

struct MetadataSection: View {
    let camera: Camera

    var body: some View {
        RefCard {
            VStack(alignment: .leading, spacing: Spacing.refL) {
                Text("Status").font(.refHeadline)
                RefMetricRow(label: "Enabled", value: camera.enabled ? "Yes" : "No")
                RefMetricRow(label: "Audio", value: camera.hasAudio ? "Yes" : "No")
                RefMetricRow(label: "Raw name", value: camera.name)
                if !camera.trackedObjects.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.refS) {
                        Text("Tracked objects").font(.refBody).foregroundStyle(Color.refForegroundMuted)
                        FlowLayout(spacing: Spacing.refS) {
                            ForEach(camera.trackedObjects, id: \.self) { object in
                                RefChip(text: object)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Minimal flow layout for chip wrapping. SwiftUI 17+ ships Layout protocol;
/// this implementation just wraps when the row width is exceeded.
private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var lineWidth: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var maxWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if lineWidth + size.width > width {
                totalHeight += lineHeight + spacing
                maxWidth = max(maxWidth, lineWidth - spacing)
                lineWidth = 0
                lineHeight = 0
            }
            lineWidth += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        totalHeight += lineHeight
        maxWidth = max(maxWidth, lineWidth - spacing)
        return CGSize(width: maxWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Features/CameraDetail/MetadataSection.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add MetadataSection for the Camera Detail screen

Wrapped in a RefCard. Includes enabled, audio, raw name rows and a
chip-cloud of tracked objects with a minimal wrapping FlowLayout. The
flow layout fills the SwiftUI Layout-protocol gap (no built-in
chip-cloud component as of iOS 17).

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 17: `CameraDetailScreen` (HLS only for now) + navigation wiring

**Files:**
- Create: `ios/Refrigate/Features/CameraDetail/CameraDetailScreen.swift`
- Modify: `ios/Refrigate/App/RootView.swift`

- [ ] **Step 1: Write CameraDetailScreen.swift**

```swift
import SwiftUI

struct CameraDetailScreen: View {
    @State var viewModel: CameraDetailViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.refL) {
                videoSurface
                MetadataSection(camera: viewModel.camera)
            }
            .padding(Spacing.refL)
        }
        .navigationTitle(viewModel.camera.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    viewModel.toggleMute()
                } label: {
                    Image(systemName: viewModel.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
            }
        }
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
    }

    private var videoSurface: some View {
        ZStack {
            VideoSurface(viewProvider: { viewModel.player.view })
                .aspectRatio(16.0/9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            if case .connecting = viewModel.streamState {
                ProgressView().tint(.white)
            }
            if case .failed(let reason) = viewModel.streamState {
                VStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Color.refDanger)
                    Text(reason).font(.refCaption).foregroundStyle(.white)
                }
                .padding(Spacing.refL)
                .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}
```

- [ ] **Step 2: Update RootView to route taps into CameraDetailScreen**

Replace the `connectedView` function in `ios/Refrigate/App/RootView.swift` with:

```swift
    @ViewBuilder
    private func connectedView(for profile: ServerProfile) -> some View {
        let client = makeClient(for: profile)
        let thumbnails = ThumbnailService(session: session, baseURL: profile.serverURL)

        TabView {
            NavigationStack {
                ConnectedCamerasList(client: client, thumbnails: thumbnails, onSignOut: signOut)
            }
            .tabItem { Label("Cameras", systemImage: "list.bullet") }

            NavigationStack {
                ConnectedGrid(client: client, thumbnails: thumbnails)
            }
            .tabItem { Label("Grid", systemImage: "square.grid.2x2") }

            NavigationStack {
                SettingsScreen(profile: profile, onSignOut: signOut)
            }
            .tabItem { Label("Settings", systemImage: "gear") }
        }
    }
```

Then, at the bottom of the same file, add:

```swift
/// Wraps the cameras list with a navigation destination for Camera Detail.
private struct ConnectedCamerasList: View {
    let client: FrigateClient
    let thumbnails: ThumbnailService
    var onSignOut: () -> Void
    @State private var selected: Camera?

    var body: some View {
        CamerasListScreen(
            viewModel: CamerasViewModel(client: client),
            thumbnails: thumbnails,
            onSignOut: onSignOut,
            onSelectCamera: { selected = $0 }
        )
        .navigationDestination(item: $selected) { camera in
            CameraDetailScreen(viewModel: detailViewModel(for: camera))
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let url = client.hlsURL(camera: camera.name)
        let player = HLSPlayer(url: url)
        return CameraDetailViewModel(camera: camera, player: player)
    }
}

private struct ConnectedGrid: View {
    let client: FrigateClient
    let thumbnails: ThumbnailService
    @State private var selected: Camera?

    var body: some View {
        GridScreen(
            viewModel: CamerasViewModel(client: client),
            thumbnails: thumbnails,
            onSelectCamera: { selected = $0 }
        )
        .navigationDestination(item: $selected) { camera in
            CameraDetailScreen(viewModel: detailViewModel(for: camera))
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let url = client.hlsURL(camera: camera.name)
        let player = HLSPlayer(url: url)
        return CameraDetailViewModel(camera: camera, player: player)
    }
}
```

> **Note:** `Camera` already conforms to `Identifiable` (added in Plan 1A), which is what `navigationDestination(item:)` needs.

> **Note:** Both `CamerasListScreen` and `GridScreen` already embed `NavigationStack`. Since they're now wrapped in an outer `NavigationStack` by `ConnectedCamerasList` / `ConnectedGrid`, remove the inner `NavigationStack` from those screens.

- [ ] **Step 3: Remove inner NavigationStack from CamerasListScreen**

In `ios/Refrigate/Features/Cameras/CamerasListScreen.swift`, replace the `body` of `CamerasListScreen` with:

```swift
    var body: some View {
        content
            .navigationTitle("Cameras")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sign Out", role: .destructive, action: onSignOut)
                }
            }
            .task { await viewModel.load() }
            .refreshable { await viewModel.load() }
    }
```

- [ ] **Step 4: Remove inner NavigationStack from GridScreen**

In `ios/Refrigate/Features/Grid/GridScreen.swift`, replace the `body` of `GridScreen` with:

```swift
    var body: some View {
        content
            .navigationTitle("Grid")
            .task { await viewModel.load() }
            .refreshable { await viewModel.load() }
    }
```

- [ ] **Step 5: Build and verify in simulator**

Run: `make build`
Expected: `Build Succeeded`.

Run in simulator. Verify:
- Tapping a camera in Cameras list pushes Camera Detail.
- Camera Detail shows HLS video (may take 2-5s to first frame on Wi-Fi).
- Mute toggle in toolbar works.
- Back navigation returns to the previous tab.

- [ ] **Step 6: Commit**

```bash
git add ios/Refrigate/Features/CameraDetail/CameraDetailScreen.swift ios/Refrigate/Features/Cameras/CamerasListScreen.swift ios/Refrigate/Features/Grid/GridScreen.swift ios/Refrigate/App/RootView.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add Camera Detail screen with HLS live playback

Tapping a camera in either Cameras or Grid pushes CameraDetailScreen.
HLSPlayer is constructed per push using FrigateClient.hlsURL. The
detail view auto-starts on appear, stops on disappear, surfaces
connecting + failed states inline, and offers a toolbar mute toggle.
RootView wraps the existing list/grid screens in outer
NavigationStacks (ConnectedCamerasList / ConnectedGrid) so the
navigation destination owns the detail lifecycle cleanly.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Sub-phase 6 · WebRTC and Coordinator-Based Fallback

### Task 18: Add `stasel/WebRTC` SwiftPM dependency

**Files:**
- Modify: `ios/project.yml`

- [ ] **Step 1: Add the package to project.yml**

In `ios/project.yml`, update the `packages` section to include WebRTC:

```yaml
packages:
  KeychainAccess:
    url: https://github.com/kishikawakatsumi/KeychainAccess
    from: "4.2.2"
  WebRTC:
    url: https://github.com/stasel/WebRTC
    from: "120.0.0"
```

And add the dependency to the `Refrigate` target:

```yaml
    dependencies:
      - package: KeychainAccess
      - package: WebRTC
        product: WebRTC
```

- [ ] **Step 2: Regenerate the project and run a build to verify package resolves**

Run:
```bash
make build 2>&1 | tail -20
```
Expected: SwiftPM resolves `WebRTC`, build succeeds. First resolve may take a minute (the XCFramework is ~80–120 MB).

> **If the package fails to resolve** (e.g., the major version doesn't exist or the package was renamed), check https://github.com/stasel/WebRTC/releases for the latest tag and adjust `from:` accordingly. Note any deviation in `.docs/ai/decisions.md` so future sessions know the chosen version.

- [ ] **Step 3: Commit**

```bash
git add ios/project.yml ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
chore: add stasel/WebRTC SwiftPM dependency

Prebuilt Chromium WebRTC XCFramework for the WebRTCPlayer in Task 19.
The package is sizeable (~100MB) but acceptable for v0.x; revisit app
size before public TestFlight launch.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 19: `WebRTCPlayer` with go2rtc offer/answer flow

**Files:**
- Create: `ios/Refrigate/Streaming/WebRTCPlayer.swift`

- [ ] **Step 1: Write WebRTCPlayer.swift**

```swift
import Foundation
import UIKit
import WebRTC

@MainActor
final class WebRTCPlayer: NSObject, StreamPlayer {
    let offerURL: URL
    let session: HTTPSession
    let view: UIView

    private let factory: RTCPeerConnectionFactory
    private var peerConnection: RTCPeerConnection?
    private let videoView: RTCMTLVideoView
    private var remoteVideoTrack: RTCVideoTrack?
    private let stateContinuation: AsyncStream<StreamState>.Continuation
    let states: AsyncStream<StreamState>

    init(offerURL: URL, session: HTTPSession) {
        self.offerURL = offerURL
        self.session = session

        RTCInitializeSSL()
        let videoEncoder = RTCDefaultVideoEncoderFactory()
        let videoDecoder = RTCDefaultVideoDecoderFactory()
        self.factory = RTCPeerConnectionFactory(encoderFactory: videoEncoder, decoderFactory: videoDecoder)

        let mtl = RTCMTLVideoView()
        mtl.videoContentMode = .scaleAspectFit
        self.videoView = mtl
        self.view = mtl

        var continuation: AsyncStream<StreamState>.Continuation!
        self.states = AsyncStream { continuation = $0 }
        self.stateContinuation = continuation
        super.init()
    }

    deinit {
        RTCCleanupSSL()
    }

    func start() {
        stateContinuation.yield(.connecting)
        Task { [weak self] in
            do {
                try await self?.connect()
            } catch {
                await MainActor.run {
                    self?.stateContinuation.yield(.failed(reason: error.localizedDescription))
                }
            }
        }
    }

    func stop() {
        peerConnection?.close()
        peerConnection = nil
        remoteVideoTrack?.remove(videoView)
        remoteVideoTrack = nil
        stateContinuation.yield(.idle)
    }

    func setMuted(_ muted: Bool) {
        guard let connection = peerConnection else { return }
        for transceiver in connection.transceivers where transceiver.mediaType == .audio {
            transceiver.receiver.track?.isEnabled = !muted
        }
    }

    private func connect() async throws {
        let config = RTCConfiguration()
        config.iceServers = [RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])]
        config.sdpSemantics = .unifiedPlan

        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let connection = factory.peerConnection(with: config, constraints: constraints, delegate: nil) else {
            throw FrigateError.http(status: -1, body: "peer connection init failed")
        }

        let videoInit = RTCRtpTransceiverInit()
        videoInit.direction = .recvOnly
        connection.addTransceiver(of: .video, init: videoInit)

        let audioInit = RTCRtpTransceiverInit()
        audioInit.direction = .recvOnly
        connection.addTransceiver(of: .audio, init: audioInit)

        let offerConstraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        let offer = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<RTCSessionDescription, Error>) in
            connection.offer(for: offerConstraints) { sdp, error in
                if let error { cont.resume(throwing: error); return }
                if let sdp { cont.resume(returning: sdp); return }
                cont.resume(throwing: FrigateError.http(status: -1, body: "no offer"))
            }
        }

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.setLocalDescription(offer) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: ()) }
            }
        }

        var request = URLRequest(url: offerURL, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.setValue("application/sdp", forHTTPHeaderField: "Accept")
        request.httpBody = offer.sdp.data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw FrigateError.http(status: (response as? HTTPURLResponse)?.statusCode ?? -1, body: String(data: data, encoding: .utf8))
        }
        guard let answerSDP = String(data: data, encoding: .utf8) else {
            throw FrigateError.decoding("answer not utf8")
        }

        let answer = RTCSessionDescription(type: .answer, sdp: answerSDP)
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.setRemoteDescription(answer) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: ()) }
            }
        }

        self.peerConnection = connection

        // Track arrival is handled below via the transceiver receiver track.
        for transceiver in connection.transceivers where transceiver.mediaType == .video {
            if let videoTrack = transceiver.receiver.track as? RTCVideoTrack {
                videoTrack.add(videoView)
                self.remoteVideoTrack = videoTrack
                stateContinuation.yield(.playing)
                return
            }
        }

        stateContinuation.yield(.failed(reason: "no video track in answer"))
    }
}
```

> **Note on the offer body format:** go2rtc accepts either an SDP string with `Content-Type: application/sdp` (the WHEP convention) **or** a JSON wrapper `{"type":"offer","sdp":"..."}`. Plain SDP works in current Frigate 0.14+ builds. If your install rejects it, swap the body to the JSON wrapper variant.

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`. First build with WebRTC linked takes longer.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Streaming/WebRTCPlayer.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add WebRTCPlayer talking go2rtc's offer/answer endpoint

Conforms to StreamPlayer. Builds a recv-only RTCPeerConnection,
creates an SDP offer, POSTs it to Frigate's /live/webrtc/api/webrtc?src=
endpoint, sets the returned SDP as the remote description, and binds
the first incoming video track to an RTCMTLVideoView. ICE uses Google
STUN by default; TURN relay support arrives if/when a user reports a
NAT-traversal failure.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 20: `StreamCoordinator` with WebRTC-first / HLS-fallback

**Files:**
- Create: `ios/RefrigateTests/StreamCoordinatorTests.swift`
- Create: `ios/Refrigate/Streaming/StreamCoordinator.swift`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
import UIKit
@testable import Refrigate

@MainActor
@Suite struct StreamCoordinatorTests {
    final class StubPlayer: StreamPlayer {
        let view = UIView()
        let states: AsyncStream<StreamState>
        let continuation: AsyncStream<StreamState>.Continuation
        var started = false
        var stopped = false

        init() {
            var c: AsyncStream<StreamState>.Continuation!
            self.states = AsyncStream { c = $0 }
            self.continuation = c
        }

        func start() { started = true }
        func stop() { stopped = true }
        func setMuted(_ muted: Bool) {}
    }

    @Test func picksPreferredPlayerInitially() {
        let webrtc = StubPlayer()
        let hls = StubPlayer()
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(60))

        coordinator.start(preferring: .webrtc)

        #expect(coordinator.active === webrtc)
        #expect(webrtc.started)
        #expect(!hls.started)
    }

    @Test func fallsBackToHlsWhenPreferredFails() async throws {
        let webrtc = StubPlayer()
        let hls = StubPlayer()
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(60))

        coordinator.start(preferring: .webrtc)
        webrtc.continuation.yield(.failed(reason: "no track"))
        try await Task.sleep(for: .milliseconds(50))

        #expect(coordinator.active === hls)
        #expect(hls.started)
        #expect(webrtc.stopped)
    }

    @Test func fallsBackToHlsAfterHandshakeTimeout() async throws {
        let webrtc = StubPlayer()
        let hls = StubPlayer()
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .milliseconds(100))

        coordinator.start(preferring: .webrtc)
        // Don't yield .playing; let the timeout fire.
        try await Task.sleep(for: .milliseconds(200))

        #expect(coordinator.active === hls)
        #expect(webrtc.stopped)
    }

    @Test func doesNotFallBackOncePlaying() async throws {
        let webrtc = StubPlayer()
        let hls = StubPlayer()
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .milliseconds(100))

        coordinator.start(preferring: .webrtc)
        webrtc.continuation.yield(.playing)
        try await Task.sleep(for: .milliseconds(200))

        #expect(coordinator.active === webrtc)
        #expect(!hls.started)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `make test`
Expected: FAIL — `StreamCoordinator` not found.

- [ ] **Step 3: Implement StreamCoordinator**

```swift
import Foundation
import UIKit

@MainActor
final class StreamCoordinator {
    enum Preference: Equatable {
        case webrtc
        case hls
    }

    private(set) var active: (any StreamPlayer)?
    private let webrtc: any StreamPlayer
    private let hls: any StreamPlayer
    private let fallbackAfter: Duration

    private var fallbackTask: Task<Void, Never>?
    private var stateBridgeTask: Task<Void, Never>?

    init(webrtc: any StreamPlayer, hls: any StreamPlayer, fallbackAfter: Duration = .seconds(4)) {
        self.webrtc = webrtc
        self.hls = hls
        self.fallbackAfter = fallbackAfter
    }

    func start(preferring preference: Preference) {
        let chosen: any StreamPlayer = preference == .webrtc ? webrtc : hls
        let alternate: any StreamPlayer = preference == .webrtc ? hls : webrtc
        active = chosen
        chosen.start()

        // Listen for failure → swap to alternate.
        stateBridgeTask?.cancel()
        stateBridgeTask = Task { [weak self, chosen, alternate] in
            for await state in chosen.states {
                guard let self else { return }
                switch state {
                case .failed:
                    await MainActor.run { self.swap(to: alternate) }
                    return
                case .playing:
                    await MainActor.run { self.fallbackTask?.cancel() }
                default:
                    break
                }
            }
        }

        // Timeout → swap if preferred didn't reach .playing.
        fallbackTask?.cancel()
        fallbackTask = Task { [weak self, alternate] in
            try? await Task.sleep(for: self?.fallbackAfter ?? .seconds(4))
            guard let self, !Task.isCancelled else { return }
            await MainActor.run {
                if self.active !== alternate {
                    self.swap(to: alternate)
                }
            }
        }
    }

    func stop() {
        fallbackTask?.cancel()
        stateBridgeTask?.cancel()
        active?.stop()
        active = nil
    }

    func setMuted(_ muted: Bool) {
        active?.setMuted(muted)
    }

    private func swap(to alternate: any StreamPlayer) {
        active?.stop()
        active = alternate
        alternate.start()
    }
}
```

- [ ] **Step 4: Run tests**

Run: `make test`
Expected: PASS — 4/4 `StreamCoordinatorTests` plus all prior suites.

- [ ] **Step 5: Commit**

```bash
git add ios/Refrigate/Streaming/StreamCoordinator.swift ios/RefrigateTests/StreamCoordinatorTests.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add StreamCoordinator with WebRTC-first / HLS-fallback

Picks the preferred player, listens for failure on its state stream,
and runs a fallback timer that swaps to the alternate player if the
preferred one hasn't reached .playing in time. Four tests cover the
matrix: initial pick, explicit failure, handshake timeout, and the
no-fallback-once-playing case.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 21: Wire StreamCoordinator into Camera Detail

**Files:**
- Modify: `ios/Refrigate/Features/CameraDetail/CameraDetailViewModel.swift`
- Modify: `ios/Refrigate/Features/CameraDetail/CameraDetailScreen.swift`
- Modify: `ios/Refrigate/App/RootView.swift`

- [ ] **Step 1: Update CameraDetailViewModel to own a coordinator instead of a single player**

Replace `ios/Refrigate/Features/CameraDetail/CameraDetailViewModel.swift` with:

```swift
import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class CameraDetailViewModel {
    let camera: Camera
    var streamState: StreamState = .idle
    var muted: Bool = true
    var preferWebRTC: Bool = true

    private let coordinator: StreamCoordinator
    /// The UIView the screen embeds. Reflects the currently active player.
    var playerView: UIView { coordinator.active?.view ?? placeholder }
    private let placeholder = UIView()

    init(camera: Camera, coordinator: StreamCoordinator) {
        self.camera = camera
        self.coordinator = coordinator
    }

    func start() {
        coordinator.start(preferring: preferWebRTC ? .webrtc : .hls)
        observeState()
    }

    func stop() {
        coordinator.stop()
    }

    func toggleMute() {
        muted.toggle()
        coordinator.setMuted(muted)
    }

    func togglePreference() {
        preferWebRTC.toggle()
        coordinator.stop()
        coordinator.start(preferring: preferWebRTC ? .webrtc : .hls)
        observeState()
    }

    private func observeState() {
        guard let player = coordinator.active else { return }
        Task { [player] in
            for await state in player.states {
                await MainActor.run { self.streamState = state }
            }
        }
    }
}
```

- [ ] **Step 2: Update CameraDetailScreen videoSurface to read playerView**

In `ios/Refrigate/Features/CameraDetail/CameraDetailScreen.swift`, replace the `videoSurface` computed property and add a coordinator-aware `VideoSurfaceView`:

```swift
    private var videoSurface: some View {
        ZStack {
            VideoSurface(viewProvider: { viewModel.playerView })
                .aspectRatio(16.0/9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            if case .connecting = viewModel.streamState {
                ProgressView().tint(.white)
            }
            if case .failed(let reason) = viewModel.streamState {
                VStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Color.refDanger)
                    Text(reason).font(.refCaption).foregroundStyle(.white)
                }
                .padding(Spacing.refL)
                .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
```

Also add a toggle in the toolbar for WebRTC / HLS preference:

```swift
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: Spacing.refS) {
                    Button {
                        viewModel.togglePreference()
                    } label: {
                        Image(systemName: viewModel.preferWebRTC ? "bolt.fill" : "bolt.slash")
                    }
                    Button {
                        viewModel.toggleMute()
                    } label: {
                        Image(systemName: viewModel.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    }
                }
            }
        }
```

(Replace the existing single-button `.toolbar` block with this.)

- [ ] **Step 3: Update detailViewModel constructors in RootView**

In `ios/Refrigate/App/RootView.swift`, replace both `detailViewModel(for:)` methods:

```swift
    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(offerURL: client.webrtcURL(camera: camera.name), session: URLSession.shared)
        let hls = HLSPlayer(url: client.hlsURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(4))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
```

Apply that body to **both** `ConnectedCamerasList.detailViewModel(for:)` and `ConnectedGrid.detailViewModel(for:)`. They share the same instantiation.

- [ ] **Step 4: Build and smoke-test in simulator**

Run: `make build`
Expected: `Build Succeeded`.

Run the app. Verify:
- Tapping a camera opens detail screen.
- WebRTC connects first (bolt icon shown). If it succeeds, you see sub-second-latency video.
- If WebRTC fails or times out (4s), it auto-falls-back to HLS (bolt icon switches to bolt.slash).
- Tapping the bolt toggles between WebRTC and HLS manually.
- Mute toggle still works.

> **If WebRTC consistently fails** with HTTP errors against your install: the go2rtc path may differ. Hit `<your-frigate>/live/webrtc/api/webrtc?src=<camera>` in a browser to see the endpoint shape. Adjust `FrigateClient.webrtcURL` accordingly and note the deviation in `decisions.md`.

- [ ] **Step 5: Commit**

```bash
git add ios/Refrigate/Features/CameraDetail/ ios/Refrigate/App/RootView.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: wire StreamCoordinator into Camera Detail with WebRTC default

CameraDetailViewModel now owns a StreamCoordinator instead of a single
StreamPlayer. The video surface re-attaches when the coordinator swaps
players (WebRTC -> HLS on failure or 4s timeout). New toolbar toggle
lets the user force WebRTC or HLS manually for diagnosis. Default is
WebRTC; HLS catches the fallback when go2rtc isn't reachable.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Sub-phase 7 · Auto-Relogin

### Task 22: `ReloginInterceptor` with TDD

**Files:**
- Create: `ios/RefrigateTests/ReloginInterceptorTests.swift`
- Create: `ios/Refrigate/Frigate/ReloginInterceptor.swift`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
import Foundation
@testable import Refrigate

@MainActor
@Suite struct ReloginInterceptorTests {
    @Test func passesThroughSuccessfulRequests() async throws {
        let session = MockHTTPSession.ok(json: #"{"version":"0.14.0","cameras":{},"auth":{"enabled":true}}"#)
        let http = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        let interceptor = ReloginInterceptor(http: http, credential: { .frigateLogin(username: "u", password: "p") })

        let config: FrigateConfig = try await interceptor.execute { client in
            try await client.get("/api/config")
        }

        #expect(config.version == "0.14.0")
        #expect(session.requests.count == 1)
    }

    @Test func reloginsAndRetriesOnUnauthorized() async throws {
        // First /api/config -> 401, then /api/login -> 200, then /api/config -> 200.
        var state = 0
        let session = MockHTTPSession { request in
            state += 1
            switch (state, request.url?.path) {
            case (1, "/api/config"?):
                let r = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: "HTTP/2", headerFields: nil)!
                return (Data(), r)
            case (2, "/api/login"?):
                let r = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2",
                                        headerFields: ["Set-Cookie": "frigate_token=xyz; HttpOnly"])!
                return (Data("{}".utf8), r)
            case (3, "/api/config"?):
                let r = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)!
                return (Data(#"{"version":"0.14.0","cameras":{},"auth":{"enabled":true}}"#.utf8), r)
            default:
                let r = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: "HTTP/2", headerFields: nil)!
                return (Data(), r)
            }
        }
        let http = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        let interceptor = ReloginInterceptor(http: http, credential: { .frigateLogin(username: "u", password: "p") })

        let config: FrigateConfig = try await interceptor.execute { client in
            try await client.get("/api/config")
        }
        #expect(config.version == "0.14.0")
        #expect(session.requests.count == 3)
    }

    @Test func propagatesSecondUnauthorized() async throws {
        let session = MockHTTPSession { request in
            let status = request.url?.path == "/api/login" ? 200 : 401
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/2",
                                           headerFields: status == 200 ? ["Set-Cookie": "frigate_token=z"] : nil)!
            return (status == 200 ? Data("{}".utf8) : Data(), response)
        }
        let http = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        let interceptor = ReloginInterceptor(http: http, credential: { .frigateLogin(username: "u", password: "p") })

        await #expect(throws: FrigateError.unauthorized) {
            let _: FrigateConfig = try await interceptor.execute { client in
                try await client.get("/api/config")
            }
        }
    }

    @Test func doesNotReloginForBasicCredentials() async throws {
        let session = MockHTTPSession.status(401)
        let http = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        let interceptor = ReloginInterceptor(http: http, credential: { .basic(username: "u", password: "p") })

        await #expect(throws: FrigateError.unauthorized) {
            let _: FrigateConfig = try await interceptor.execute { client in
                try await client.get("/api/config")
            }
        }
        #expect(session.requests.count == 1)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `make test`
Expected: FAIL — `ReloginInterceptor` not found.

- [ ] **Step 3: Implement ReloginInterceptor**

```swift
import Foundation

/// Wraps any FrigateClient call so that a single `.unauthorized` failure
/// triggers a re-login (only for `.frigateLogin` credentials) and one retry.
@MainActor
final class ReloginInterceptor {
    typealias CredentialProvider = @MainActor () -> KeychainStore.StoredCredential?

    private let http: FrigateHTTPClient
    private let credential: CredentialProvider

    init(http: FrigateHTTPClient, credential: @escaping CredentialProvider) {
        self.http = http
        self.credential = credential
    }

    func execute<T>(_ operation: @MainActor (FrigateClient) async throws -> T) async throws -> T {
        let client = FrigateClient(http: http)
        do {
            return try await operation(client)
        } catch FrigateError.unauthorized {
            guard case .frigateLogin(let user, let pass) = credential() else {
                throw FrigateError.unauthorized
            }
            try await client.login(username: user, password: pass)
            return try await operation(client)
        }
    }
}
```

- [ ] **Step 4: Run tests**

Run: `make test`
Expected: PASS — 4/4 `ReloginInterceptorTests` plus all prior suites.

- [ ] **Step 5: Commit**

```bash
git add ios/Refrigate/Frigate/ReloginInterceptor.swift ios/RefrigateTests/ReloginInterceptorTests.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add ReloginInterceptor for silent cookie-expiry recovery

Wraps a FrigateClient operation; if it throws .unauthorized AND the
stored credential is .frigateLogin, calls /api/login with the stored
username/password and retries once. Second .unauthorized propagates
to the caller (UI routes back to the connection screen). Other
credential types pass through unchanged.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task 23: Use ReloginInterceptor across the connected app

**Files:**
- Modify: `ios/Refrigate/App/RootView.swift`
- Modify: `ios/Refrigate/Features/Cameras/CamerasListScreen.swift` (use interceptor)
- Modify: `ios/Refrigate/Features/Grid/GridScreen.swift` (no change — shares CamerasViewModel)

- [ ] **Step 1: Update CamerasViewModel to accept an interceptor**

In `ios/Refrigate/Features/Cameras/CamerasListScreen.swift`, replace the `CamerasViewModel` class with:

```swift
@MainActor
@Observable
final class CamerasViewModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded([Camera])
        case failed(String)
    }

    var state: State = .idle
    private let interceptor: ReloginInterceptor

    init(interceptor: ReloginInterceptor) {
        self.interceptor = interceptor
    }

    func load() async {
        state = .loading
        do {
            let cameras = try await interceptor.execute { client in
                try await client.cameras()
            }
            state = .loaded(cameras)
        } catch {
            state = .failed(String(describing: error))
        }
    }
}
```

- [ ] **Step 2: Update RootView to build and inject an interceptor**

In `ios/Refrigate/App/RootView.swift`, replace `makeClient` with `makeInterceptor` (delete `makeClient`):

```swift
    private func makeInterceptor(for profile: ServerProfile) -> ReloginInterceptor {
        var http = FrigateHTTPClient(baseURL: profile.serverURL, session: session)
        if let credential = try? keychain.load(for: profile.id) {
            switch credential {
            case .bearer(let token):
                http.authorization = .bearer(token)
            case .basic(let user, let pass):
                http.authorization = .basic(username: user, password: pass)
            case .frigateLogin:
                break
            }
        }
        let keychain = self.keychain
        let id = profile.id
        return ReloginInterceptor(http: http, credential: { try? keychain.load(for: id) })
    }
```

Update `connectedView` to use the interceptor:

```swift
    @ViewBuilder
    private func connectedView(for profile: ServerProfile) -> some View {
        let interceptor = makeInterceptor(for: profile)
        let thumbnails = ThumbnailService(session: session, baseURL: profile.serverURL)
        let client = FrigateClient(http: makeHTTPClient(for: profile))  // for URL helpers only

        TabView {
            NavigationStack {
                ConnectedCamerasList(interceptor: interceptor, client: client, thumbnails: thumbnails, onSignOut: signOut)
            }
            .tabItem { Label("Cameras", systemImage: "list.bullet") }

            NavigationStack {
                ConnectedGrid(interceptor: interceptor, client: client, thumbnails: thumbnails)
            }
            .tabItem { Label("Grid", systemImage: "square.grid.2x2") }

            NavigationStack {
                SettingsScreen(profile: profile, onSignOut: signOut)
            }
            .tabItem { Label("Settings", systemImage: "gear") }
        }
    }

    private func makeHTTPClient(for profile: ServerProfile) -> FrigateHTTPClient {
        var http = FrigateHTTPClient(baseURL: profile.serverURL, session: session)
        if let credential = try? keychain.load(for: profile.id) {
            switch credential {
            case .bearer(let token): http.authorization = .bearer(token)
            case .basic(let user, let pass): http.authorization = .basic(username: user, password: pass)
            case .frigateLogin: break
            }
        }
        return http
    }
```

Update the inner `ConnectedCamerasList` and `ConnectedGrid` types accordingly:

```swift
private struct ConnectedCamerasList: View {
    let interceptor: ReloginInterceptor
    let client: FrigateClient
    let thumbnails: ThumbnailService
    var onSignOut: () -> Void
    @State private var selected: Camera?

    var body: some View {
        CamerasListScreen(
            viewModel: CamerasViewModel(interceptor: interceptor),
            thumbnails: thumbnails,
            onSignOut: onSignOut,
            onSelectCamera: { selected = $0 }
        )
        .navigationDestination(item: $selected) { camera in
            CameraDetailScreen(viewModel: detailViewModel(for: camera))
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(offerURL: client.webrtcURL(camera: camera.name), session: URLSession.shared)
        let hls = HLSPlayer(url: client.hlsURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(4))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
}

private struct ConnectedGrid: View {
    let interceptor: ReloginInterceptor
    let client: FrigateClient
    let thumbnails: ThumbnailService
    @State private var selected: Camera?

    var body: some View {
        GridScreen(
            viewModel: CamerasViewModel(interceptor: interceptor),
            thumbnails: thumbnails,
            onSelectCamera: { selected = $0 }
        )
        .navigationDestination(item: $selected) { camera in
            CameraDetailScreen(viewModel: detailViewModel(for: camera))
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(offerURL: client.webrtcURL(camera: camera.name), session: URLSession.shared)
        let hls = HLSPlayer(url: client.hlsURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(4))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
}
```

- [ ] **Step 3: Build and verify in simulator**

Run: `make build`
Expected: `Build Succeeded`.

Run the app. Verify:
- Cameras list still loads (interceptor is transparent on the happy path).
- To simulate cookie expiry: kill the app, manually clear cookies in Safari (or use `xcrun simctl spawn booted launchctl unload ...` if necessary), reopen — cameras list should reload silently using stored credentials. Easier alternative: wait for the cookie to expire naturally.

- [ ] **Step 4: Commit**

```bash
git add ios/Refrigate/Features/Cameras/CamerasListScreen.swift ios/Refrigate/App/RootView.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: route the connected app's API calls through ReloginInterceptor

CamerasViewModel now consumes a ReloginInterceptor instead of a raw
FrigateClient. RootView builds one interceptor per active server and
hands it to both tabs. Cookie expiry no longer kicks the user back
to the sign-in screen -- the interceptor silently re-establishes the
session using the stored frigateLogin credential and retries.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Final Verification

- [ ] **Step 1: Full test suite**

Run: `make test`
Expected: all suites pass. Counts after Plan 1B:
- `SmokeTest` — 1
- `FrigateModelTests` — 2
- `FrigateHTTPClientTests` — 4
- `FrigateAuthTests` — 3
- `FrigateClientTests` — 2 (login success + login rejection)
- `KeychainStoreTests` — 3
- `ConnectionViewModelTests` — 4
- `CameraDisplayNameTests` — 6
- `ThumbnailServiceTests` — 3
- `StreamCoordinatorTests` — 4
- `ReloginInterceptorTests` — 4

**Total: 36.**

- [ ] **Step 2: Manual smoke against real Frigate server**

Verify in the simulator:
1. Sign in.
2. Cameras list shows thumbnails for every camera.
3. Grid tab shows the same cameras in a 2-column grid on iPhone, 3-column on iPad.
4. Tap any camera in either tab → Camera Detail opens with WebRTC-by-default.
5. If WebRTC succeeds you see sub-second-latency video; otherwise it falls back to HLS within 4 seconds.
6. Mute toggle works; WebRTC/HLS preference toggle in toolbar works.
7. Pretty names show consistently across list, grid, and detail.
8. Kill the app, wait (or clear cookies), reopen — cameras list loads without re-prompting for credentials.

- [ ] **Step 3: Update `.docs/ai/current-state.md`**

Read the file. Replace its body with:

```markdown
# Current State

> Updated at the end of every work session. Read this first.

## Active Branch

`phase-1a` (Plans 1A + 1B accumulated; merge to `main` deferred until Plan 1C ships)

## Last Session Summary

**Date**: <!-- date this plan finishes -->

- Completed Plan 1B: design system, thumbnails, Grid tab, Camera Detail with WebRTC-default + HLS-fallback, auto-relogin.
- 36 unit + integration tests passing under `make test`.
- Manual smoke against the real Frigate server verifies all paths: WebRTC, HLS fallback, cookie-expiry recovery.

## Build Status

- iOS: builds clean on Xcode 26, iOS 26.0 simulator.
- Tests: 36/36 passing via `make test`.

## Blockers

- None. Next: spec & plan Phase 1C (events feed + filters + CoreData cache).

## Open Questions

- Should we merge `phase-1a` to `main` now that 1B is solid, or wait for 1C? (Roadmap currently defers until all of 1B → 1C ship.)
```

- [ ] **Step 4: Update `.docs/ai/roadmap.md`**

Read the file. Mark the Plan 1B items complete and add Plan 1C bullets:

```markdown
### Now
- [x] User reviews the v1 design spec at `docs/superpowers/specs/2026-05-18-refrigate-design.md`
- [x] Produce Phase 1A implementation plan
- [x] Implement Plan 1A — server connection + cameras list
- [x] Smoke-test Plan 1A against a real Frigate server (verified 2026-05-18)
- [x] Brainstorm and spec Phase 1B
- [x] Implement Plan 1B — design system + live view + Grid + auto-relogin
- [ ] Brainstorm and spec Phase 1C (events feed + filters + CoreData cache + cold-start prefetch)
- [ ] Decide on merge cadence (per-plan vs accumulate)
```

- [ ] **Step 5: Commit handoff updates**

```bash
git add .docs/ai/current-state.md .docs/ai/roadmap.md
git commit -m "$(cat <<'EOF'
chore: roll handoff state forward past Phase 1B

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Troubleshooting

**`stasel/WebRTC` package fails to resolve**

Check the latest release tag at https://github.com/stasel/WebRTC/releases and update the `from:` version in `ios/project.yml`. If the package URL has moved, search the iOS community for the current preferred WebRTC SwiftPM distribution. Note the chosen version in `.docs/ai/decisions.md`.

**Video doesn't render in WebRTCPlayer even though connection is "playing"**

Confirm `RTCMTLVideoView`'s parent view has non-zero size. The Metal-backed view doesn't auto-size; the `VideoSurfaceView`'s autolayout constraints in Task 21 must be active. If the video is black, log `videoTrack.isEnabled` and the `peerConnection.iceConnectionState`.

**WebRTC connects but no audio plays even after mute toggle**

Audio routing on iOS requires an active `AVAudioSession` category. Add at app launch:
```swift
try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
try? AVAudioSession.sharedInstance().setActive(true)
```
This becomes a Plan 1B follow-up task if needed — not gated by the plan since the user's primary use case is likely glance + light audio check.

**HLS plays but is severely delayed (10+ seconds)**

That's expected for HLS; the lower-latency path is WebRTC. If WebRTC consistently fails, file an issue noting the Frigate version + go2rtc config.

**Polled thumbnails appear stale**

Lower the freshness window in `ThumbnailService` constructor (currently 2 s). Coupled with the per-camera 5/10 s poll cadence, an effective floor is ~2 s. Going below 1 s starts thrashing the cache; Frigate's latest.jpg might not refresh that often anyway.

**`navigationDestination(item:)` re-pushes the screen unexpectedly**

If switching tabs causes a re-push, ensure each tab's `NavigationStack` has its own `@State private var selected` — they shouldn't share state. Each `Connected*` view has its own `@State`; that's the right pattern.

**Cookie expiry test isn't easy to reproduce**

`HTTPCookieStorage.shared` cookies don't expire mid-session unless the server sets a short Max-Age. To force a reproduction:
```swift
HTTPCookieStorage.shared.cookies?
    .filter { $0.name == "frigate_token" }
    .forEach { HTTPCookieStorage.shared.deleteCookie($0) }
```
You can paste that into a test target one-off, or temporarily wire it into a Settings debug section.
