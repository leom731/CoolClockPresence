#if os(macOS)
import SwiftUI
import AppKit
import Combine
import UserNotifications

enum StudyTimerTitles {
    static let window = "Work/Study"
    static let menu = "Work/Study Timer"
    static let show = "Open Timer"
    static let close = "Close Timer"
    static let reset = "Reset Timer…"
    static let test = "Test Timer (10s Study / 5s Break)"
}

struct StudyTimerPreset: Identifiable {
    let minutes: Int
    let menuTitle: String
    let buttonTitle: String

    var id: Int { minutes }

    static let rows: [[Self]] = [
        [
            Self(minutes: 30, menuTitle: "30 Minutes", buttonTitle: "30 min"),
            Self(minutes: 60, menuTitle: "1 Hour", buttonTitle: "1 hour"),
            Self(minutes: 120, menuTitle: "2 Hours", buttonTitle: "2 hours")
        ],
        [
            Self(minutes: 180, menuTitle: "3 Hours", buttonTitle: "3 hours"),
            Self(minutes: 240, menuTitle: "4 Hours", buttonTitle: "4 hours"),
            Self(minutes: 300, menuTitle: "5 Hours", buttonTitle: "5 hours")
        ]
    ]

    static let all = rows.flatMap { $0 }
}

enum StudyBreakCadence: Int, CaseIterable {
    case every30Minutes = 30
    case every60Minutes = 60
}

private final class StudyTimerPromptPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Holds the study session so it keeps running when the view moves between windows.
final class StudyTimerManager: ObservableObject {
    static let shared = StudyTimerManager()
    private static let breakCadenceKey = "studyTimer.breakCadence"

    @Published private(set) var selectedMinutes = 30
    @Published private(set) var breakCadence: StudyBreakCadence
    @Published private(set) var studySecondsRemaining = 30 * 60
    @Published private(set) var intervalSecondsRemaining = 30 * 60
    @Published private(set) var isBreak = false
    @Published private(set) var isRunning = false
    @Published private(set) var hasActiveSession = false
    @Published var isAttached: Bool {
        didSet {
            UserDefaults.standard.set(isAttached, forKey: "studyTimerAttached")
            NotificationCenter.default.post(name: .studyTimerAttachmentChanged, object: nil)
        }
    }

    let breakMinutes = 5
    private let minimumFinalStudyMinutes = 30
    private var focusMinutes: Int { breakCadence.rawValue - breakMinutes }
    private var focusInterval: Int { isNotificationTest ? 10 : focusMinutes * 60 }
    private var breakInterval: Int { isNotificationTest ? 5 : breakMinutes * 60 }
    private var timer: Timer?
    private var completionPanel: NSPanel?
    private let countdownSound = NSSound(named: NSSound.Name("Ping"))
    // C, E, G, then a longer high C to resolve the phrase.
    private lazy var completionSound = makeChime(notes: [(261.63, 0.14), (329.63, 0.14), (392.00, 0.16), (523.25, 0.42)])
    private lazy var breakEndSound = makeChime(notes: [(523.25, 0.16), (392.00, 0.32)])
    @Published private(set) var isNotificationTest = false
    private var hasSentTestNotification = false

    private init() {
        let defaults = UserDefaults.standard
        isAttached = defaults.object(forKey: "studyTimerAttached") as? Bool ?? true
        breakCadence = StudyBreakCadence(rawValue: defaults.integer(forKey: Self.breakCadenceKey)) ?? .every30Minutes
    }

    private var plannedBreakCount: Int {
        // Budget full study-and-break cycles before the uninterrupted final block.
        max(0, (selectedMinutes - minimumFinalStudyMinutes) / breakCadence.rawValue)
    }

    private var plannedStudySeconds: Int {
        (selectedMinutes - plannedBreakCount * breakMinutes) * 60
    }

    private var finalStudyBlockMinutes: Int {
        selectedMinutes - plannedBreakCount * breakCadence.rawValue
    }

    var studyBlocks: [Int] {
        Array(repeating: focusMinutes, count: plannedBreakCount) + [finalStudyBlockMinutes]
    }

    var canChooseBreakCadence: Bool {
        !hasActiveSession && selectedMinutes >= minimumFinalStudyMinutes + StudyBreakCadence.every30Minutes.rawValue
    }

    var hasStarted: Bool {
        hasActiveSession || studySecondsRemaining == 0
    }

    var phaseTitle: String {
        if studySecondsRemaining == 0 { return "COMPLETE" }
        return isBreak ? "BREAK" : StudyTimerTitles.window
    }

    @discardableResult
    func selectDuration(_ minutes: Int) -> Bool {
        guard !hasActiveSession else { return false }
        selectedMinutes = minutes
        reset()
        return true
    }

    func selectBreakCadence(_ cadence: StudyBreakCadence) {
        guard canChooseBreakCadence, cadence != breakCadence else { return }
        breakCadence = cadence
        UserDefaults.standard.set(cadence.rawValue, forKey: Self.breakCadenceKey)
        reset()
    }

    func startOrPause() {
        if studySecondsRemaining == 0 { reset() }
        if !isRunning { showNotificationSetupOnce() }
        isRunning.toggle()
        if isRunning {
            hasActiveSession = true
            beginTicking()
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        } else {
            stopTicking()
        }
    }

    func startNotificationTest() async {
        guard !hasActiveSession else { return }
        showNotificationSetupOnce()
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            NSLog("Study Timer: notification test starting; permission granted: %@", String(granted))
        } catch {
            NSLog("Study Timer: notification permission request failed: %@", String(describing: error))
        }
        guard !hasActiveSession else { return }
        reset()
        isNotificationTest = true
        studySecondsRemaining = focusInterval
        intervalSecondsRemaining = focusInterval
        startOrPause()
    }

    private func showNotificationSetupOnce() {
        let key = "studyTimerNotificationSetupShownV1"
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)

        let alert = NSAlert()
        alert.messageText = "Study Timer Notifications"
        alert.informativeText = """
        Click Allow when macOS asks so you can hear and see when your study timer finishes, even with the clock window closed.

        If you previously denied permission or no prompt appears, open System Settings → Notifications → CoolClockPresence. Turn on Allow Notifications, select Banners or Alerts, and enable Play sound for notification.
        """
        alert.addButton(withTitle: "Continue")
        _ = runPositionedModal(alert)
    }

    private func reset() {
        stopTicking()
        isNotificationTest = false
        hasSentTestNotification = false
        isRunning = false
        isBreak = false
        studySecondsRemaining = plannedStudySeconds
        intervalSecondsRemaining = nextStudyInterval()
        hasActiveSession = false
    }

    func requestReset() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Reset Study Timer?"
        alert.informativeText = "Your current timer progress will be lost."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")

        guard runPositionedModal(alert, allowsDefaultAction: false) == .alertFirstButtonReturn else { return }
        reset()
    }

    func skipBreak() {
        guard isBreak else { return }
        isBreak = false
        intervalSecondsRemaining = nextStudyInterval()
    }

    private func nextStudyInterval() -> Int {
        if isNotificationTest { return focusInterval }
        return studySecondsRemaining > finalStudyBlockMinutes * 60 ? focusInterval : studySecondsRemaining
    }

    func attach() {
        isAttached = true
        NotificationCenter.default.post(name: .closeStudyTimerWindow, object: nil)
    }

    func detach() {
        isAttached = false
        NotificationCenter.default.post(name: .openStudyTimerWindow, object: nil)
    }

    func show() {
        if isAttached {
            NotificationCenter.default.post(name: .studyTimerAttachmentChanged, object: nil)
        } else {
            NotificationCenter.default.post(name: .openStudyTimerWindow, object: nil)
        }
    }

    /// Hides the timer wherever it is shown, asking for confirmation during an active session.
    func requestClose() {
        let wasAttached = isAttached
        if hasActiveSession {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = wasAttached ? "Remove Study Timer from the main clock?" : "Close Study Timer?"
            alert.informativeText = "Your timer progress will be preserved. You can show it again from the menu bar."
            alert.addButton(withTitle: wasAttached ? "Remove" : "Close")
            alert.addButton(withTitle: "Cancel")

            guard runPositionedModal(alert) == .alertFirstButtonReturn else { return }
        }

        if wasAttached {
            isAttached = false
        }
        NotificationCenter.default.post(name: .closeStudyTimerWindow, object: nil)
    }

    /// Keeps modal alerts fully on-screen and, whenever space allows, out from under
    /// the app's floating clocks and utility windows.
    private func runPositionedModal(_ alert: NSAlert, allowsDefaultAction: Bool = true) -> NSApplication.ModalResponse {
        guard NSApp.modalWindow == nil else { return .cancel }
        let alertWindow = StudyTimerPromptPanel(
            contentRect: .zero,
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        alertWindow.title = alert.messageText
        alertWindow.titleVisibility = .hidden
        alertWindow.titlebarAppearsTransparent = true
        alertWindow.isReleasedWhenClosed = false
        alertWindow.hidesOnDeactivate = false
        alertWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let buttons = alert.buttons.map(\.title)
        let content = NSHostingView(rootView: VStack(alignment: .leading, spacing: 14) {
            Text(alert.messageText)
                .font(.headline)
            Text(alert.informativeText)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                if buttons.count > 1 {
                    Button(buttons[1]) { NSApp.stopModal(withCode: .alertSecondButtonReturn) }
                        .keyboardShortcut(.cancelAction)
                }
                Button(buttons[0]) { NSApp.stopModal(withCode: .alertFirstButtonReturn) }
                    .keyboardShortcut(allowsDefaultAction ? .defaultAction : nil)
            }
        }
        .padding(24)
        .frame(width: 360))
        alertWindow.contentView = content
        alertWindow.setContentSize(content.fittingSize)

        guard let screen = alertScreen(for: alertWindow) else { return .cancel }
        let visibleFrame = screen.visibleFrame.insetBy(dx: 16, dy: 16)
        let occupiedFrames = NSApp.windows.compactMap { window -> NSRect? in
            guard window !== alertWindow,
                  window.isVisible,
                  !window.isMiniaturized else { return nil }
            return window.frame.intersection(visibleFrame).isEmpty ? nil : window.frame
        }

        let size = alertWindow.frame.size
        let targetFrame = bestAlertFrame(
            size: size,
            visibleFrame: visibleFrame,
            occupiedFrames: occupiedFrames,
            preferredPoint: NSEvent.mouseLocation
        )
        let clockLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let highestAppWindowLevel = NSApp.windows
            .filter { $0 !== alertWindow && $0.isVisible }
            .map(\.level.rawValue)
            .max() ?? clockLevel
        alertWindow.level = NSWindow.Level(rawValue: max(clockLevel, highestAppWindowLevel) + 1)
        alertWindow.setFrame(targetFrame, display: false)
        alertWindow.orderFrontRegardless()
        alertWindow.makeKey()
        defer { alertWindow.orderOut(nil) }
        return NSApp.runModal(for: alertWindow)
    }

    private func alertScreen(for window: NSWindow) -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSApp.keyWindow?.screen
            ?? window.screen
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func bestAlertFrame(
        size: NSSize,
        visibleFrame: NSRect,
        occupiedFrames: [NSRect],
        preferredPoint: NSPoint
    ) -> NSRect {
        let maxX = max(visibleFrame.minX, visibleFrame.maxX - size.width)
        let maxY = max(visibleFrame.minY, visibleFrame.maxY - size.height)
        let clampX: (CGFloat) -> CGFloat = { min(max($0, visibleFrame.minX), maxX) }
        let clampY: (CGFloat) -> CGFloat = { min(max($0, visibleFrame.minY), maxY) }
        let preferredOrigin = NSPoint(
            x: clampX(preferredPoint.x - size.width / 2),
            y: clampY(preferredPoint.y - size.height / 2)
        )

        var xOrigins = [visibleFrame.minX, maxX, preferredOrigin.x]
        var yOrigins = [visibleFrame.minY, maxY, preferredOrigin.y]
        for frame in occupiedFrames {
            xOrigins.append(clampX(frame.minX - size.width - 12))
            xOrigins.append(clampX(frame.maxX + 12))
            yOrigins.append(clampY(frame.minY - size.height - 12))
            yOrigins.append(clampY(frame.maxY + 12))
        }

        let candidates = xOrigins.flatMap { x in
            yOrigins.map { y in NSRect(origin: NSPoint(x: x, y: y), size: size) }
        }

        return candidates.min { lhs, rhs in
            alertFrameScore(lhs, occupiedFrames: occupiedFrames, preferredPoint: preferredPoint)
                < alertFrameScore(rhs, occupiedFrames: occupiedFrames, preferredPoint: preferredPoint)
        } ?? NSRect(origin: preferredOrigin, size: size)
    }

    private func alertFrameScore(
        _ frame: NSRect,
        occupiedFrames: [NSRect],
        preferredPoint: NSPoint
    ) -> CGFloat {
        let overlapArea = occupiedFrames.reduce(CGFloat.zero) { total, occupied in
            let intersection = frame.intersection(occupied)
            return total + max(0, intersection.width) * max(0, intersection.height)
        }
        let distance = hypot(frame.midX - preferredPoint.x, frame.midY - preferredPoint.y)
        // Any overlap is much more expensive than placing the alert farther away.
        return overlapArea * 10_000 + distance
    }

    private func beginTicking() {
        stopTicking()
        let newTimer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.tick() }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func stopTicking() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard isRunning else { return }

        intervalSecondsRemaining = max(0, intervalSecondsRemaining - 1)
        if !isBreak {
            studySecondsRemaining = max(0, studySecondsRemaining - 1)
        }

        if (1...3).contains(intervalSecondsRemaining) {
            playTimerSound(countdownSound)
        }

        if studySecondsRemaining == 0 && !isNotificationTest {
            isRunning = false
            stopTicking()
            hasActiveSession = false
            notifySessionComplete()
        } else if intervalSecondsRemaining == 0 {
            isBreak.toggle()
            if isNotificationTest { studySecondsRemaining = focusInterval }
            intervalSecondsRemaining = isBreak ? breakInterval : nextStudyInterval()
            if isBreak {
                if isNotificationTest && !hasSentTestNotification {
                    hasSentTestNotification = true
                    notifySessionComplete()
                } else {
                    playTimerSound(completionSound)
                }
            } else {
                playTimerSound(breakEndSound)
            }
        }
    }

    private func notifySessionComplete() {
        playTimerSound(completionSound)
        NSLog("Study Timer: countdown completed")

        let content = UNMutableNotificationContent()
        content.title = isNotificationTest ? "Study timer test" : "Study session complete"
        content.body = isNotificationTest
            ? "The first 10-second study block finished. A 5-second break follows."
            : "You completed your \(selectedMinutes)-minute study session."
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            NSLog("Study Timer: authorization=%d alerts=%d style=%d sounds=%d",
                  settings.authorizationStatus.rawValue, settings.alertSetting.rawValue,
                  settings.alertStyle.rawValue, settings.soundSetting.rawValue)
            if settings.authorizationStatus == .authorized,
               settings.alertSetting == .enabled,
               settings.alertStyle != .none {
                do {
                    try await center.add(request)
                    try? await Task.sleep(for: .seconds(2))
                    let delivered = await center.deliveredNotifications()
                    if delivered.contains(where: { $0.request.identifier == request.identifier }) {
                        NSLog("Study Timer: notification found in Notification Center")
                        return
                    }
                    NSLog("Study Timer: notification missing from Notification Center; showing fallback")
                } catch {
                    NSLog("Could not deliver study timer notification: %@", error.localizedDescription)
                }
            }

            showCompletionPanel(title: content.title, message: content.body)
        }
    }

    private func showCompletionPanel(title: String, message: String) {
        completionPanel?.orderOut(nil)

        let panel = StudyCompletionPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 165),
            styleMask: [.titled, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = StudyTimerTitles.window
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView:
            VStack(spacing: 12) {
                Text(title).font(.headline)
                Text(message)
                Button("OK") { [weak self] in
                    self?.completionPanel?.orderOut(nil)
                    self?.completionPanel = nil
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(16)
        )
        completionPanel = panel
        panel.center()
        panel.orderFrontRegardless()
        NSLog("Study Timer: displayed completion panel")
        Task { [weak self, weak panel] in
            try? await Task.sleep(for: .seconds(10))
            guard let self, let panel, self.completionPanel === panel else { return }
            panel.orderOut(nil)
            self.completionPanel = nil
        }
    }

    private func playTimerSound(_ sound: NSSound?) {
        guard let sound else {
            NSSound.beep()
            return
        }

        if sound.isPlaying { sound.stop() }
        sound.volume = 1
        if !sound.play() { NSSound.beep() }
    }

    private func makeChime(notes: [(Double, Double)]) -> NSSound? {
        let sampleRate = 24_000
        var samples = Data()
        for (frequency, duration) in notes {
            let count = Int(duration * Double(sampleRate))
            for index in 0..<count {
                let time = Double(index) / Double(sampleRate)
                let phase = 2 * Double.pi * frequency * time
                let attack = min(1, time / 0.012)
                let decay = pow(1 - time / duration, 1.5)
                let tone = sin(phase) + 0.25 * sin(2 * phase)
                var sample = Int16(tone * attack * decay * 22_000).littleEndian
                withUnsafeBytes(of: &sample) { samples.append(contentsOf: $0) }
            }
        }

        // A mono, 16-bit PCM WAV header lets NSSound play the generated notes.
        var wave = Data("RIFF".utf8)
        func appendInteger<T: FixedWidthInteger>(_ value: T) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { wave.append(contentsOf: $0) }
        }
        appendInteger(UInt32(36 + samples.count))
        wave.append(contentsOf: "WAVEfmt ".utf8)
        appendInteger(UInt32(16))
        appendInteger(UInt16(1)) // PCM
        appendInteger(UInt16(1)) // One channel
        appendInteger(UInt32(sampleRate))
        appendInteger(UInt32(sampleRate * 2))
        appendInteger(UInt16(2))
        appendInteger(UInt16(16))
        wave.append(contentsOf: "data".utf8)
        appendInteger(UInt32(samples.count))
        wave.append(samples)
        return NSSound(data: wave)
    }
}

private final class StudyCompletionPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

extension Notification.Name {
    static let openStudyTimerWindow = Notification.Name("OpenStudyTimerWindow")
    static let closeStudyTimerWindow = Notification.Name("CloseStudyTimerWindow")
    static let studyTimerAttachmentChanged = Notification.Name("StudyTimerAttachmentChanged")
}

struct StudyTimerBackdropBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// Only the separate timer panel changes height when it loses keyboard focus.
@Observable
final class StudyTimerWindowLayout: NSObject, NSWindowDelegate {
    @ObservationIgnored private weak var panel: NSPanel?
    @ObservationIgnored private var expandedHeight: CGFloat?
    private(set) var isKey: Bool

    init(panel: NSPanel) {
        self.panel = panel
        isKey = panel.isKeyWindow
        super.init()
        panel.delegate = self
    }

    func windowDidBecomeKey(_ notification: Notification) { isKey = true }
    func windowDidResignKey(_ notification: Notification) { isKey = false }

    func fit(compactContent: CGSize?, removedHeight: CGFloat) {
        guard let panel else { return }
        var frame = panel.frame
        let height: CGFloat
        if let size = compactContent {
            // Always scale from the user's expanded size, including across phase changes.
            let fullHeight = expandedHeight ?? frame.height
            expandedHeight = fullHeight
            let padding = 2 * ResizeEdgeIndicators.hitThickness
            let scale = min(
                (frame.width - padding) / max(1, size.width),
                (fullHeight - padding) / (size.height + removedHeight)
            )
            height = ceil(size.height * scale) + padding
        } else {
            guard let expandedHeight else { return }
            height = expandedHeight
            self.expandedHeight = nil
        }

        guard frame.height != height else { return }
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        panel.setFrame(frame, display: true)
    }
}

struct StudyTimerView: View {
    static let disappearOnHoverKey = "studyTimer.disappearOnHover"

    let isDetached: Bool
    @AppStorage(StudyTimerView.disappearOnHoverKey) private var disappearsOnHover = false
    @ObservedObject private var settingsManager = ClockSettingsManager.shared
    @ObservedObject private var purchaseManager = PurchaseManager.shared
    private let manager = StudyTimerManager.shared
    @State private var selectedMinutes = StudyTimerManager.shared.selectedMinutes
    @State private var hasActiveSession = StudyTimerManager.shared.hasActiveSession

    var body: some View {
        let settings = settingsManager.studyTimerSettings
        if isDetached {
            timer(settings: settings)
                .modifier(WindowHoverBehavior(
                    disappearsOnHover: purchaseManager.isPremium && disappearsOnHover,
                    opacity: settings.clockOpacity
                ))
        } else {
            timer(settings: settings)
                .opacity(settings.clockOpacity)
        }
    }

    private func timer(settings: ClockSettings) -> some View {
        let hasIndependentBackdrop = !isDetached && (
            settings.clockOpacity < 1 || !settings.hasSameBackdrop(as: settingsManager.mainClockSettings)
        )

        return StudyTimerContentView(isDetached: isDetached, settings: settings)
            .background {
                if isDetached {
                    ClockBackdrop(settings: settings)
                } else if hasIndependentBackdrop {
                    ClockBackdrop(settings: settings)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }
            .anchorPreference(key: StudyTimerBackdropBounds.self, value: .bounds) {
                hasIndependentBackdrop ? $0 : nil
            }
            .contentShape(Rectangle())
            .onReceive(manager.$selectedMinutes.removeDuplicates()) { selectedMinutes = $0 }
            .onReceive(manager.$hasActiveSession.removeDuplicates()) { hasActiveSession = $0 }
            .contextMenu {
                StayOnThisDesktopMenuItem()

                Menu("Session Length") {
                    StudyTimerDurationMenuItems(hasActiveSession: hasActiveSession, selectedMinutes: selectedMinutes) {
                        manager.selectDuration($0)
                    }
                }
                Divider()
                ClockAppearanceMenu(target: .studyTimer)

                if isDetached {
                    if purchaseManager.isPremium {
                        Toggle("Disappear on Hover", isOn: $disappearsOnHover)
                    } else {
                        Button("Disappear on Hover 🔒 Premium") {
                            NotificationCenter.default.post(name: NSNotification.Name("ShowPurchaseView"), object: nil)
                        }
                    }
                    Button("Attach to Main Clock") { manager.attach() }
                } else {
                    Button("Separate from Main Clock") { manager.detach() }
                }
                Button(StudyTimerTitles.close) { manager.requestClose() }
                Button(StudyTimerTitles.reset) { manager.requestReset() }
            }
    }
}

struct StudyTimerDurationMenuItems: View {
    let hasActiveSession: Bool
    var selectedMinutes: Int? = nil
    let selectDuration: (Int) -> Void

    var body: some View {
        ForEach(StudyTimerPreset.all) { preset in
            if hasActiveSession {
                // A text row becomes a native disabled menu item with no action.
                Text(preset.menuTitle)
            } else {
                Button {
                    selectDuration(preset.minutes)
                } label: {
                    if selectedMinutes == preset.minutes {
                        Label(preset.menuTitle, systemImage: "checkmark")
                    } else {
                        Text(preset.menuTitle)
                    }
                }
            }
        }
    }
}

private struct StudyTimerContentView: View {
    @StateObject private var manager = StudyTimerManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(StudyTimerWindowLayout.self) private var windowLayout: StudyTimerWindowLayout?
    let isDetached: Bool
    let settings: ClockSettings
    private let contentSpacing: CGFloat = 8
    private let controlSpacing: CGFloat = 6

    private var nextPhase: String {
        if manager.isBreak {
            return "Study resumes automatically"
        }
        if manager.isNotificationTest { return "Up next · 5-second test break" }
        if manager.studySecondsRemaining > manager.intervalSecondsRemaining {
            return "Up next · \(manager.breakMinutes)-min break"
        }
        return "Final study block"
    }

    private var fontColor: Color { settings.appearanceColor }

    var body: some View {
        GeometryReader { geometry in
            let compact = manager.hasActiveSession && windowLayout?.isKey == false
            let inset = isDetached ? ResizeEdgeIndicators.hitThickness : 8
            let availableSize = CGSize(
                width: max(0, geometry.size.width - 2 * inset),
                height: max(0, geometry.size.height - 2 * inset)
            )

            Color.clear
                .overlay {
                    timerContent(compact: compact)
                        .fixedSize()
                        // Measure only the unscaled stack, independent of the panel's frame.
                        .onGeometryChange(for: CGSize?.self) { content in
                            compact ? content.size : nil
                        } action: { size in
                            let spacing = manager.isBreak ? controlSpacing : contentSpacing
                            windowLayout?.fit(compactContent: size, removedHeight: StudyTimerResetSlider.height + spacing)
                        }
                        // Keep measured sizes out of layout state while AppKit resizes the window.
                        .visualEffect { effect, content in
                            let scale = min(
                                availableSize.width / max(1, content.size.width),
                                availableSize.height / max(1, content.size.height)
                            )
                            return effect.scaleEffect(scale)
                        }
                }
        }
    }

    private func timerContent(compact: Bool) -> some View {
        VStack(spacing: contentSpacing) {
            if !manager.hasStarted {
                Text(StudyTimerTitles.window)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(fontColor.opacity(0.9))

                VStack(spacing: 4) {
                    ForEach(StudyTimerPreset.rows.indices, id: \.self) { row in
                        HStack(spacing: 8) {
                            ForEach(StudyTimerPreset.rows[row]) { preset in
                                selectionButton(preset.buttonTitle, isSelected: manager.selectedMinutes == preset.minutes) {
                                    manager.selectDuration(preset.minutes)
                                }
                            }
                        }
                    }
                }

                HStack(spacing: 6) {
                    Text("Breaks every")
                        .font(.system(size: 11))
                        .foregroundStyle(fontColor.opacity(0.85))
                        .accessibilityHidden(true)

                    ForEach(StudyBreakCadence.allCases, id: \.self) { cadence in
                        selectionButton("\(cadence.rawValue) min", isSelected: manager.breakCadence == cadence) {
                            manager.selectBreakCadence(cadence)
                        }
                    }
                }
                .disabled(!manager.canChooseBreakCadence)
                .saturation(manager.canChooseBreakCadence ? 1 : 0)
                .opacity(manager.canChooseBreakCadence ? 1 : 0.5)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Breaks every")

                VStack(spacing: 3) {
                    let blocks = manager.studyBlocks
                    let breakCount = max(0, blocks.count - 1)
                    let totalMinutes = manager.selectedMinutes

                    if breakCount > 1, let firstBlock = blocks.first, let finalBlock = blocks.last {
                        Text("Study plan · \(breakCount) × \(firstBlock) min + \(finalBlock) min")
                            .fontWeight(.semibold)
                    } else {
                        let blockDurations = blocks.map(String.init).joined(separator: " + ")
                        Text("Study plan · \(blockDurations) min")
                            .fontWeight(.semibold)
                    }
                    if breakCount > 0 {
                        let breakLabel = breakCount == 1 ? "break" : "breaks"
                        Text("\(manager.breakMinutes)-min \(breakLabel) · \(totalMinutes) min total")
                    } else {
                        Text("No break · \(totalMinutes) min total")
                    }
                }
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            } else {
                Text(manager.isNotificationTest ? "TEST · \(manager.phaseTitle)" : manager.phaseTitle)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(fontColor.opacity(0.85))

                countdown

                Text(manager.isNotificationTest ? "10 s study · 5 s break · repeats" : "Study time left: \(formatStudyTime(manager.studySecondsRemaining))")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    // Keep the compact panel's width-based scale stable as the seconds change.
                    .monospacedDigit()
                    .foregroundStyle(fontColor.opacity(0.75))

                if manager.studySecondsRemaining > 0 {
                    Text(nextPhase)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            if !compact || manager.isBreak {
                VStack(spacing: controlSpacing) {
                    if !compact { sessionControls }

                    if manager.isBreak {
                        Button("Skip Break") { manager.skipBreak() }
                            .buttonStyle(.bordered)
                    }
                }
                .font(.system(size: 13))
                .controlSize(.small)
            }
        }
    }

    private var sessionControls: some View {
        HStack(spacing: 12) {
            Button(manager.isRunning ? "Pause" : (manager.hasStarted ? "Resume" : "Start")) {
                manager.startOrPause()
            }
            .buttonStyle(.borderedProminent)

            if manager.hasStarted {
                StudyTimerResetSlider(onRequestReset: manager.requestReset)
            }
        }
    }

    @ViewBuilder
    private var countdown: some View {
        let text = format(manager.intervalSecondsRemaining)
        let font = settings.appearanceFont(size: 44)
        if settings.fontColorName == "black" {
            OutlinedText(
                text: text,
                font: font,
                fillColor: fontColor,
                strokeColor: colorScheme == .dark ? Color(white: 0.88) : Color.black.opacity(0.78),
                lineWidth: 1.1
            )
        } else {
            Text(text)
                .font(font)
                .monospacedDigit()
                .foregroundStyle(fontColor)
        }
    }

    private func format(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func formatStudyTime(_ seconds: Int) -> String {
        String(format: "%d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
    }

    private func selectionButton(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .accessibilityHidden(true)
                }
                Text(title).fixedSize()
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(isSelected ? Color.accentColor : Color.primary.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

}

private struct StudyTimerResetSlider: View {
    let onRequestReset: () -> Void

    static let height: CGFloat = 28
    private let trackWidth: CGFloat = 142
    private let inset: CGFloat = 2
    @GestureState private var offset: CGFloat = 0

    private var handleSize: CGFloat { Self.height - 2 * inset }
    private var travel: CGFloat { trackWidth - handleSize - 2 * inset }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.primary.opacity(0.12))

            Capsule()
                .fill(Color.primary.opacity(0.10))
                .frame(width: offset + handleSize + 2 * inset)
                .opacity(offset > 0 ? 1 : 0)

            Text("Drag right to reset")
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .frame(maxWidth: .infinity)
                .padding(.leading, handleSize + 2 * inset)
                .padding(.trailing, 8)
                .opacity(1 - offset / travel)

            Image(systemName: offset == travel ? "checkmark" : "arrow.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.primary.opacity(0.85))
                .frame(width: handleSize, height: handleSize)
                .background(Color.primary.opacity(0.22), in: Circle())
                .overlay {
                    Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 5, coordinateSpace: .named("studyTimerResetTrack"))
                        .updating($offset) { value, offset, _ in
                            offset = min(max(value.translation.width, 0), travel)
                        }
                        .onEnded { value in
                            if value.translation.width >= travel, abs(value.translation.height) <= handleSize {
                                // Let SwiftUI finish the drag before the modal starts its event loop.
                                DispatchQueue.main.async { onRequestReset() }
                            }
                        }
                )
                .offset(x: inset + offset)
        }
        .frame(width: trackWidth, height: Self.height)
        .coordinateSpace(name: "studyTimerResetTrack")
        .environment(\.layoutDirection, .leftToRight)
        .animation(offset == 0 ? .easeOut(duration: 0.18) : nil, value: offset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reset Timer")
        .accessibilityHint("Activate to confirm a timer reset.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onRequestReset)
    }
}
#endif
