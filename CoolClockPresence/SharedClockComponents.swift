// (c) 2025 Leo Manderico
// COOL CLOCK PRESENCE
// All rights reserved
//
//  SharedClockComponents.swift
//
//  Shared UI components for clock views
//

#if os(macOS)
import SwiftUI
import AppKit
import Combine

// MARK: - Blinking Colon Helper

/// Battery-efficient blinking colon that uses GPU animation instead of timeline updates
struct BlinkingColon: View {
    let text: String
    let font: Font
    let fillColor: Color
    let strokeColor: Color
    let lineWidth: CGFloat
    let shouldBlink: Bool
    let isOutlined: Bool

    @State private var isVisible: Bool = true

    var body: some View {
        // Render the text with constant colors to prevent position shifts
        // Apply opacity to the entire view instead of to individual color components
        Group {
            if isOutlined {
                OutlinedText(
                    text: text,
                    font: font,
                    fillColor: fillColor.opacity(0.92),
                    strokeColor: strokeColor,
                    lineWidth: lineWidth
                )
            } else {
                Text(text)
                    .font(font)
                    .monospacedDigit()
                    .foregroundStyle(fillColor.opacity(0.92))
            }
        }
        // Apply opacity animation to the entire rendered view
        // This keeps the text rendering identical, preventing alignment shifts
        .opacity(shouldBlink ? (isVisible ? 1.0 : 0.27) : 1.0)
        .onAppear {
            if shouldBlink {
                // GPU-based animation that repeats without requiring view updates
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    isVisible = false
                }
            }
        }
        .onChange(of: shouldBlink) { _, newValue in
            // Reset to visible when seconds are shown (shouldBlink becomes false)
            if !newValue {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isVisible = true
                }
            } else {
                // Start blinking animation when seconds are hidden
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    isVisible = false
                }
            }
        }
    }
}

// MARK: - Outlined Text Helper

struct OutlinedText: View {
    let text: String
    let font: Font
    let fillColor: Color
    let strokeColor: Color
    let lineWidth: CGFloat

    var body: some View {
        // Battery optimization: Use shadows instead of 9 text copies for much better performance
        // This reduces GPU/CPU load significantly while maintaining visual quality
        Text(text)
            .font(font)
            .monospacedDigit()
            .foregroundStyle(fillColor)
            .shadow(color: strokeColor, radius: lineWidth * 0.4, x: 0, y: 0)
            .shadow(color: strokeColor, radius: lineWidth * 0.4, x: 0, y: 0)
            .shadow(color: strokeColor, radius: lineWidth * 0.3, x: lineWidth * 0.3, y: lineWidth * 0.3)
            .shadow(color: strokeColor, radius: lineWidth * 0.3, x: -lineWidth * 0.3, y: -lineWidth * 0.3)
    }
}

extension ClockSettings {
    var appearanceColor: Color {
        switch fontColorName {
        case "white": return .white
        case "black": return .black
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "green": return .green
        case "blue": return .blue
        case "purple": return .purple
        case "pink": return Color(red: 1.0, green: 0.75, blue: 0.8)
        case "cyan": return Color(red: 0.00, green: 0.78, blue: 1.00)   // vivid cyan
        case "mint": return Color(red: 0.16, green: 0.90, blue: 0.64)   // bright mint
        case "teal": return Color(red: 0.00, green: 0.64, blue: 0.68)   // deeper teal
        case "indigo": return .indigo
        case "primary": return .primary
        default: return .green
        }
    }

    func appearanceFont(size fontSize: CGFloat, defaultWeight: Font.Weight = .semibold) -> Font {
        switch fontDesign {
        case "rounded":
            return .system(size: fontSize, weight: defaultWeight, design: .rounded)
        case "monospaced":
            return .system(size: fontSize, weight: defaultWeight, design: .monospaced)
        case "serif":
            return .system(size: fontSize, weight: defaultWeight, design: .serif)
        case "led":
            // Back to the Future time-circuit LED look using DSEG7 Classic
            return Font.custom("DSEG7Classic-Bold", size: fontSize)
        case "ultralight":
            return .system(size: fontSize, weight: .ultraLight, design: .default)
        case "thin":
            return .system(size: fontSize, weight: .thin, design: .default)
        case "light":
            return .system(size: fontSize, weight: .light, design: .default)
        case "medium":
            return .system(size: fontSize, weight: .medium, design: .default)
        case "bold":
            return .system(size: fontSize, weight: .bold, design: .default)
        case "heavy":
            return .system(size: fontSize, weight: .heavy, design: .default)
        case "black":
            return .system(size: fontSize, weight: .black, design: .default)
        default:
            return .system(size: fontSize, weight: defaultWeight, design: .rounded)
        }
    }
}

/// Renders a photo behind the selected glass style.
struct ClockBackdrop: View {
    let settings: ClockSettings

    var body: some View {
        ZStack {
            if let photoID = settings.backgroundPhotoID {
                BackgroundPhotoView(
                    photoID: photoID,
                    opacity: settings.backgroundPhotoOpacity,
                    aspectMode: settings.backgroundPhotoAspectMode
                )
            }
            GlassBackdrop(style: settings.glassStyle, adjustableOpacity: settings.adjustableBlackOpacity)
        }
    }
}

// MARK: - Glass Backdrop

struct GlassBackdrop: View {
    let style: String
    let adjustableOpacity: Double

    private var clampedAdjustableOpacity: Double {
        min(max(adjustableOpacity, 0.4), 1.0)
    }

    var body: some View {
        if style == "liquid" {
            liquidGlassStyle
        } else if style == "adjustableBlack" {
            adjustableBlackGlassStyle
        } else if style == "black" {
            blackGlassStyle
        } else {
            clearGlassStyle
        }
    }

    // New Liquid Glass effect - more vibrant and visible with blur transparency
    private var liquidGlassStyle: some View {
        ZStack {
            // Base material layer with blur and transparency
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .opacity(0.5)

            // Vibrant gradient overlay - slightly more opaque for visibility
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(colors: [
                        Color.cyan.opacity(0.12),
                        Color.purple.opacity(0.10),
                        Color.blue.opacity(0.12),
                        Color.pink.opacity(0.08)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .blur(radius: 12)  // Battery optimization: Reduced from 20 to 12 for better performance

            // Shimmer highlight layer
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [
                        Color.white.opacity(0.4),
                        Color.white.opacity(0.15),
                        Color.clear
                    ], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.5
                )

            // Inner glow for depth
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    RadialGradient(colors: [
                        Color.white.opacity(0.1),
                        Color.clear
                    ], center: .topLeading, startRadius: 0, endRadius: 300)
                )
                .padding(2)
        }
        .shadow(color: Color.black.opacity(0.15), radius: 25, x: 0, y: 12)
        .shadow(color: Color.cyan.opacity(0.08), radius: 15, x: 0, y: 5)
    }

    // Original Clear Glass style
    private var clearGlassStyle: some View {
        ZStack {
            // Outer border layer for smooth edge - made nearly transparent
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(colors: [
                        Color.white.opacity(0.02),
                        Color.white.opacity(0.01)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .padding(0.5)

            // Inner glass layer - made very transparent
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(.ultraThinMaterial.opacity(0.05))
                .padding(1.5)

            // Background gradient layer - made very subtle
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(
                    LinearGradient(colors: [
                        Color.cyan.opacity(0.02),
                        Color.purple.opacity(0.03),
                        Color.blue.opacity(0.02)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .blur(radius: 15)  // Battery optimization: Reduced from 30 to 15 for better performance
                .opacity(0.1)
                .padding(1.5)
        }
        .shadow(color: Color.black.opacity(0.05), radius: 20, x: 0, y: 10)
    }

    // Black Glass style - all black background
    private var blackGlassStyle: some View {
        ZStack {
            // Solid black base layer
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.black.opacity(0.95))

            // Subtle edge highlight for definition
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [
                        Color.white.opacity(0.15),
                        Color.white.opacity(0.05),
                        Color.clear
                    ], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1
                )

            // Very subtle inner glow for depth
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    RadialGradient(colors: [
                        Color.white.opacity(0.03),
                        Color.clear
                    ], center: .topLeading, startRadius: 0, endRadius: 300)
                )
                .padding(2)
        }
        .shadow(color: Color.black.opacity(0.5), radius: 30, x: 0, y: 15)
    }

    // Adjustable Black Glass - user controlled transparency to tune visibility
    private var adjustableBlackGlassStyle: some View {
        let baseOpacity = clampedAdjustableOpacity
        let edgeHighlight = 0.12 + (1.0 - baseOpacity) * 0.2
        let overlayOpacity = 0.14 + (1.0 - baseOpacity) * 0.2
        let innerGlowOpacity = 0.03 + (1.0 - baseOpacity) * 0.07

        return ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(colors: [
                        Color.black.opacity(baseOpacity),
                        Color.black.opacity(max(0.35, baseOpacity * 0.8))
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                )

            // Edge highlight adapts with opacity so definition remains clear
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [
                        Color.white.opacity(edgeHighlight),
                        Color.white.opacity(edgeHighlight * 0.5),
                        Color.clear
                    ], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.25
                )

            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(
                    LinearGradient(colors: [
                        Color.white.opacity(overlayOpacity),
                        Color.white.opacity(overlayOpacity * 0.25)
                    ], startPoint: .top, endPoint: .bottom)
                )
                .opacity(0.2)
                .blur(radius: 12)
                .padding(1)

            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    RadialGradient(colors: [
                        Color.white.opacity(innerGlowOpacity),
                        Color.clear
                    ], center: .topLeading, startRadius: 0, endRadius: 280)
                )
                .padding(2)
        }
        .shadow(color: Color.black.opacity(0.3 + baseOpacity * 0.15), radius: 24, x: 0, y: 12)
        .shadow(color: Color.black.opacity(0.18 + baseOpacity * 0.08), radius: 10, x: 0, y: 4)
    }
}

// MARK: - Background Photo View

/// Displays a photo as a background for clock windows
struct BackgroundPhotoView: View {
    let photoID: UUID?
    let opacity: Double
    let aspectMode: String

    @StateObject private var photoManager = PhotoWindowManager.shared

    var body: some View {
        if let photoID = photoID,
           let photo = photoManager.savedPhotos.first(where: { $0.id == photoID }),
           let image = photoManager.image(for: photo) {

            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: contentMode)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .opacity(opacity)
        }
    }

    private var contentMode: ContentMode {
        switch aspectMode {
        case "fit": return .fit
        default: return .fill
        }
    }
}

// MARK: - Resize Edge Indicators

struct WindowHoverBehavior: ViewModifier {
    let disappearsOnHover: Bool
    let opacity: Double
    var showsResizeIndicators = true
    var isCommandKeyPressed: Binding<Bool>?

    @State private var isHiddenByHover = false
    @State private var resizeLocation: CGPoint?

    func body(content: Content) -> some View {
        content
            .overlay {
                if showsResizeIndicators, let resizeLocation {
                    GeometryReader { geometry in
                        ResizeEdgeIndicators(size: geometry.size, mouseLocation: resizeLocation)
                    }
                    .allowsHitTesting(false)
                }
            }
            .opacity(isHiddenByHover && disappearsOnHover ? 0 : opacity)
            .animation(.easeInOut(duration: 0.2), value: isHiddenByHover)
            .animation(.easeInOut(duration: 0.2), value: opacity)
            .overlay {
                WindowHoverBridge(
                    disappearsOnHover: disappearsOnHover,
                    tracksResizeLocation: showsResizeIndicators,
                    isHiddenByHover: $isHiddenByHover,
                    resizeLocation: $resizeLocation,
                    isCommandKeyPressed: isCommandKeyPressed
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
            }
    }
}

private struct WindowHoverBridge: NSViewRepresentable {
    let disappearsOnHover: Bool
    let tracksResizeLocation: Bool
    @Binding var isHiddenByHover: Bool
    @Binding var resizeLocation: CGPoint?
    let isCommandKeyPressed: Binding<Bool>?

    func makeNSView(context: Context) -> WindowHoverView {
        WindowHoverView()
    }

    func updateNSView(_ view: WindowHoverView, context: Context) {
        view.disappearsOnHover = disappearsOnHover
        view.tracksResizeLocation = tracksResizeLocation
        view.isHiddenByHover = $isHiddenByHover
        view.resizeLocation = $resizeLocation
        view.isCommandKeyPressed = isCommandKeyPressed
    }
}

final class WindowHoverView: NSView {
    // A shared timer keeps non-key and click-through panels tracked.
    private static let pointerUpdates = Timer.publish(
        every: 1.0 / 30, tolerance: 0.01, on: .main, in: .common
    ).autoconnect()

    var disappearsOnHover = false
    var tracksResizeLocation = false
    var isHiddenByHover: Binding<Bool> = .constant(false)
    var resizeLocation: Binding<CGPoint?> = .constant(nil)
    var isCommandKeyPressed: Binding<Bool>?

    private var pointerUpdates: AnyCancellable?
    private var menuObservers = Set<AnyCancellable>()
    private var menuTrackingDepth = 0
    private var menuSettlesAt: TimeInterval = 0
    private var hoverStartedAt: TimeInterval?
    private var isPassingThrough = false

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window, window !== newWindow {
            pointerUpdates = nil
            menuObservers.removeAll()
            menuTrackingDepth = 0
            menuSettlesAt = 0
            hoverStartedAt = nil
            if isPassingThrough {
                window.ignoresMouseEvents = false
                isPassingThrough = false
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, pointerUpdates == nil else { return }

        let center = NotificationCenter.default
        center.publisher(for: NSMenu.didBeginTrackingNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.menuTrackingDepth += 1
                self.hoverStartedAt = nil
            }
            .store(in: &menuObservers)
        center.publisher(for: NSMenu.didEndTrackingNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.menuTrackingDepth = max(0, self.menuTrackingDepth - 1)
                // Leave time for a submenu to start tracking.
                self.menuSettlesAt = ProcessInfo.processInfo.systemUptime + 0.15
            }
            .store(in: &menuObservers)

        pointerUpdates = Self.pointerUpdates.sink { [weak self] _ in
            self?.updatePointer(
                at: NSEvent.mouseLocation,
                commandPressed: NSEvent.modifierFlags.contains(.command),
                mouseButtonPressed: NSEvent.pressedMouseButtons != 0,
                now: ProcessInfo.processInfo.systemUptime
            )
        }
    }

    func updatePointer(at point: CGPoint, commandPressed: Bool, mouseButtonPressed: Bool, now: TimeInterval) {
        guard let window else { return }
        let isOverWindow = window.isVisible && window.isOnActiveSpace && window.attachedSheet == nil
            && window.frame.contains(point)
            // A hidden panel is intentionally skipped by WindowServer's hit test.
            && (isPassingThrough || NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == window.windowNumber)

        let canTrackHover = isOverWindow && menuTrackingDepth == 0 && now >= menuSettlesAt
        let canHide = disappearsOnHover && canTrackHover && !commandPressed

        if !canHide || (!isPassingThrough && mouseButtonPressed) {
            hoverStartedAt = nil
        } else if hoverStartedAt == nil {
            hoverStartedAt = now
        }

        let shouldHide = hoverStartedAt.map { now - $0 >= 0.5 } ?? false
        if isPassingThrough != shouldHide {
            isPassingThrough = shouldHide
            window.ignoresMouseEvents = shouldHide
        }
        if isHiddenByHover.wrappedValue != shouldHide {
            isHiddenByHover.wrappedValue = shouldHide
        }
        if let isCommandKeyPressed, isCommandKeyPressed.wrappedValue != commandPressed {
            isCommandKeyPressed.wrappedValue = commandPressed
        }

        let hintLocation = tracksResizeLocation && canTrackHover && !shouldHide
            ? convert(window.convertPoint(fromScreen: point), from: nil)
            : nil
        if resizeLocation.wrappedValue != hintLocation {
            resizeLocation.wrappedValue = hintLocation
        }
    }
}

/// Visual indicators that appear near window edges to show where you can resize
struct ResizeEdgeIndicators: View {
    static let hitThickness: CGFloat = 20
    let size: CGSize
    let mouseLocation: CGPoint

    private var edgeThickness: CGFloat { Self.hitThickness }

    private var isNearTop: Bool {
        mouseLocation.y >= size.height - edgeThickness
    }

    private var isNearBottom: Bool {
        mouseLocation.y <= edgeThickness
    }

    private var isNearLeft: Bool {
        mouseLocation.x <= edgeThickness
    }

    private var isNearRight: Bool {
        mouseLocation.x >= size.width - edgeThickness
    }

    var body: some View {
        ZStack {
            // Top edge indicator
            if isNearTop {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.15),
                                Color.white.opacity(0.05),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: edgeThickness)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }

            // Bottom edge indicator
            if isNearBottom {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.15),
                                Color.white.opacity(0.05),
                                Color.clear
                            ],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(height: edgeThickness)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }

            // Left edge indicator
            if isNearLeft {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.15),
                                Color.white.opacity(0.05),
                                Color.clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: edgeThickness)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }

            // Right edge indicator
            if isNearRight {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.15),
                                Color.white.opacity(0.05),
                                Color.clear
                            ],
                            startPoint: .trailing,
                            endPoint: .leading
                        )
                    )
                    .frame(width: edgeThickness)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }

            // Corner indicators (only show when near corners)
            if isNearTop && isNearLeft {
                cornerIndicator
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            if isNearTop && isNearRight {
                cornerIndicator
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }

            if isNearBottom && isNearLeft {
                cornerIndicator
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }

            if isNearBottom && isNearRight {
                cornerIndicator
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: isNearTop)
        .animation(.easeInOut(duration: 0.15), value: isNearBottom)
        .animation(.easeInOut(duration: 0.15), value: isNearLeft)
        .animation(.easeInOut(duration: 0.15), value: isNearRight)
    }

    private var cornerIndicator: some View {
        Circle()
            .fill(Color.white.opacity(0.2))
            .frame(width: 8, height: 8)
            .padding(6)
    }
}
#endif
