import SwiftUI

// Signal × Track atoms — the small, reusable badges/pills/chips that compose the
// Unified Timeline screens. Pixel-specified per the design mockups; built only on
// the Signal tokens (SignalTokens.swift) and shared surfaces (SignalSurfaces.swift).

// MARK: - LabelChip

/// A mono detection-class chip, e.g. "CAR 1:52" — a class-colored dot beside
/// mono text on a tinted rounded fill.
struct LabelChip: View {
    var detectionClass: DetectionClass
    var text: String

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(detectionClass.color)
                .frame(width: 5, height: 5)
            Text(text)
                .font(.signalMono(9, .semibold))
                .foregroundStyle(detectionClass.color)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(detectionClass.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - ScorePill

/// A confidence-score pill, e.g. "87%" — bold mono accent text on the accent fill.
struct ScorePill: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.signalMono(10, .bold))
            .foregroundStyle(.signalAccent)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.signalAccentBg, in: RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - ZonePill

/// A zone meta cell, e.g. "Porch" — an amber dot (no glow) beside bold fg text.
/// Used in the event-detail ZONE meta cell.
struct ZonePill: View {
    var text: String

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color.signalRecording)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.signal(13, .bold))
                .foregroundStyle(.signalFg)
        }
    }
}

// MARK: - StatusBadge

/// A camera status badge: LIVE / REC / OFFLINE. Frozen API — another file depends
/// on `StatusBadge(.live)` etc.
struct StatusBadge: View {
    enum Kind {
        case live, recording, offline
    }

    var kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
    }

    private var label: String {
        switch kind {
        case .live: "LIVE"
        case .recording: "REC"
        case .offline: "OFFLINE"
        }
    }

    private var background: Color {
        switch kind {
        case .live: Color.signalLive.opacity(0.92)
        case .recording: Color.signalRecording.opacity(0.92)
        case .offline: Color.signalMuted.opacity(0.85)
        }
    }

    var body: some View {
        Text(label)
            .font(.signal(8, .bold))
            .tracking(0.6)
            .foregroundStyle(Color.black.opacity(0.85))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(background, in: RoundedRectangle(cornerRadius: 4))
    }
}

// MARK: - FaceCheck

/// A recognized-face label with a green confirmation check, e.g. "Taylor ✓".
struct FaceCheck: View {
    var name: String

    var body: some View {
        HStack(spacing: 4) {
            Text(name)
                .font(.signal(13, .bold))
                .foregroundStyle(.signalFg)
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.signalLive)
        }
    }
}

// MARK: - Preview

#Preview {
    let atoms = VStack(alignment: .leading, spacing: Spacing.refM) {
        LabelChip(detectionClass: .vehicle, text: "CAR 1:52")
        LabelChip(detectionClass: .person, text: "PERSON 1:52")
        LabelChip(detectionClass: .animal, text: "DOG 12:33")
        ScorePill(text: MockTimelineData.detailEvent.scoreText)
        ZonePill(text: MockTimelineData.detailEvent.zone)
        HStack(spacing: Spacing.refS) {
            StatusBadge(.live)
            StatusBadge(.recording)
            StatusBadge(.offline)
        }
        FaceCheck(name: "Taylor")
    }
    .padding(Spacing.refXL)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.signalBg)

    return VStack(spacing: 0) {
        atoms.preferredColorScheme(.dark)
        atoms.preferredColorScheme(.light)
    }
}
