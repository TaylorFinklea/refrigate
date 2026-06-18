import SwiftUI

// Signal × Track camera tiles — the live-glance strip tile and the gallery
// camera card. Pixel-specified per the design mockups; built only on the Signal
// tokens (SignalTokens.swift), shared surfaces (SignalSurfaces.swift), and atoms
// (SignalAtoms.swift — `StatusBadge`).

// MARK: - LiveGlanceTile

/// A 62×40 live-glance thumbnail for the camera strip: a live gradient fill with
/// a glowing live dot top-leading and the camera name bottom-leading.
struct LiveGlanceTile: View {
    var name: String
    /// Real live snapshot; nil → the dark-gradient stand-in.
    var snapshotURL: URL? = nil
    var thumbnails: ThumbnailService? = nil
    /// Tapped-to-filter state — draws an accent ring.
    var isSelected: Bool = false
    /// Had a recent event — draws an amber activity dot top-trailing.
    var isActive: Bool = false

    var body: some View {
        Group {
            if snapshotURL != nil {
                SignalSnapshot(url: snapshotURL, thumbnails: thumbnails,
                               fallback: .signalLiveTile, refreshInterval: 5, maxHeight: 240)
            } else {
                LinearGradient.signalLiveTile
            }
        }
        .frame(width: 62, height: 40)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(isSelected ? Color.signalAccent : Color.signalHairline,
                              lineWidth: isSelected ? 2 : 1)
        )
        .overlay(alignment: .topLeading) {
            GlowDot(color: .signalLive, size: 5)
                .padding(4)
        }
        .overlay(alignment: .topTrailing) {
            if isActive {
                Circle().fill(Color.signalRecording)
                    .frame(width: 5, height: 5)
                    .padding(4)
            }
        }
        .overlay(alignment: .bottomLeading) {
            Text(name)
                .font(.signal(7, .semibold))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .shadow(color: .black.opacity(0.7), radius: 2) // legible over real frames
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
        }
    }
}

// MARK: - SignalCameraTile

/// A gallery camera card: a snapshot panel (status badges, offline overlay,
/// recording footage bar) above a body with the camera name and detection
/// caption.
struct SignalCameraTile: View {
    var camera: CameraStatus
    /// Real camera snapshot URL + service; nil → the dark-gradient stand-in.
    var snapshotURL: URL? = nil
    var thumbnails: ThumbnailService? = nil

    @State private var lastUpdatedAt: Date?

    var body: some View {
        VStack(spacing: 0) {
            snapshot
            cardBody
        }
        .background(Color.signalCard)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.signalHairline, lineWidth: 1)
        )
    }

    private var snapshot: some View {
        ZStack {
            if snapshotURL != nil, camera.isOnline {
                SignalSnapshot(url: snapshotURL, thumbnails: thumbnails, fallback: .signalTile,
                               refreshInterval: camera.isLive ? 5 : nil,
                               lastUpdatedAt: $lastUpdatedAt, maxHeight: 540)
            } else {
                LinearGradient.signalTile
            }

            if !camera.isOnline {
                Color.black.opacity(0.4)
                Image(systemName: "wifi.slash")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.signalMuted)
            }

            if camera.isRecording {
                FootageBar()
                    .frame(height: 4)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 5) {
                if camera.isLive { StatusBadge(.live) }
                if camera.isRecording { StatusBadge(.recording) }
                if !camera.isOnline { StatusBadge(.offline) }
            }
            .padding(8)
        }
        // "Updated Ns ago" — how fresh the displayed frame is, ticking every
        // second. Non-interactive so it doesn't swallow taps on the tile button.
        .overlay(alignment: .bottomTrailing) {
            ThumbnailUpdateBadge(updatedAt: lastUpdatedAt, interactive: false)
                .padding(8)
        }
        // 16:9 keeps the snapshot proportional to the tile width. A fixed height
        // turned the wide iPad tiles into thin strips; an aspect ratio scales
        // with the column width on every device.
        .frame(maxWidth: .infinity)
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .clipped()
    }

    private var cardBody: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(camera.displayName)
                .font(.signal(14, .semibold))
                .foregroundStyle(Color.signalFg)
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(camera.detectionColor)
                    .frame(width: 6, height: 6)
                Text(camera.detectionText)
                    .font(.signal(11))
                    .foregroundStyle(Color.signalMuted)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 11)
        .padding(.top, 9)
        .padding(.bottom, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - FootageBar

/// A 4pt-tall horizontal "recorded footage" indicator: alternating ~10pt lit
/// segments and ~3pt gaps, the visual cue that the camera is laying down clip.
private struct FootageBar: View {
    private let segment: CGFloat = 10
    private let gap: CGFloat = 3
    private let onColor = Color(red: 0x3a / 255, green: 0x41 / 255, blue: 0x50 / 255)
    private let offColor = Color(red: 0x2a / 255, green: 0x2a / 255, blue: 0x32 / 255)

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(offColor))
            let step = segment + gap
            var x: CGFloat = 0
            while x < size.width {
                let rect = CGRect(x: x, y: 0, width: segment, height: size.height)
                context.fill(Path(rect), with: .color(onColor))
                x += step
            }
        }
    }
}

// MARK: - Preview

#Preview {
    let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    let content = ScrollView {
        VStack(alignment: .leading, spacing: Spacing.refL) {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(MockTimelineData.cameras) { camera in
                    SignalCameraTile(camera: camera)
                }
            }
            HStack(spacing: 5) {
                ForEach(MockTimelineData.liveTileNames, id: \.self) { name in
                    LiveGlanceTile(name: name)
                }
            }
        }
        .padding(Spacing.refL)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.signalBg)

    return VStack(spacing: 0) {
        content.preferredColorScheme(.dark)
        content.preferredColorScheme(.light)
    }
}
