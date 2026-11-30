#if os(macOS)
import SwiftUI
import AppKit
import Combine
import UserNotifications

/// Holds the study session so it keeps running when the view moves between windows.
final class StudyTimerManager: ObservableObject {
    static let shared = StudyTimerManager()

    @Published var selectedMinutes = 30
    @Published private(set) var studySecondsRemaining = 30 * 60
    @Published private(set) var intervalSecondsRemaining = 25 * 60
    @Published private(set) var isBreak = false
    @Published private(set) var isRunning = false
    @Published var isAttached: Bool {
        didSet {
            UserDefaults.standard.set(isAttached, forKey: "studyTimerAttached")
            NotificationCenter.default.post(name: .studyTimerAttachmentChanged, object: nil)
        }
    }

    let focusMinutes = 25
    let breakMinutes = 5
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
        isAttached = UserDefaults.standard.object(forKey: "studyTimerAttached") as? Bool ?? true
    }

    var hasStarted: Bool {
        isNotificationTest || isRunning || isBreak || studySecondsRemaining != selectedMinutes * 60
    }

    var phaseTitle: String {
        if studySecondsRemaining == 0 { return "Complete" }
        return isBreak ? "Break" : "Study"
    }

    func selectDuration(_ minutes: Int) {
        selectedMinutes = minutes
        reset()
    }

    func startOrPause() {
        if studySecondsRemaining == 0 { reset() }
        if !isRunning { showNotificationSetupOnce() }
        isRunning.toggle()
        if isRunning {
            beginTicking()
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        } else {
            stopTicking()
        }
    }

    func startNotificationTest() async {
        showNotificationSetupOnce()
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            NSLog("Study Timer: notification test starting; permission granted: %@", String(granted))
        } catch {
            NSLog("Study Timer: notification permission request failed: %@", String(describing: error))
        }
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
        alert.runModal()
    }

    func reset() {
        stopTicking()
        isNotificationTest = false
        hasSentTestNotification = false
        isRunning = false
        isBreak = false
        studySecondsRemaining = selectedMinutes * 60
        intervalSecondsRemaining = min(focusInterval, studySecondsRemaining)
    }

    func skipBreak() {
        guard isBreak else { return }
        isBreak = false
        intervalSecondsRemaining = min(focusInterval, studySecondsRemaining)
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
            notifySessionComplete()
        } else if intervalSecondsRemaining == 0 {
            isBreak.toggle()
            if isNotificationTest { studySecondsRemaining = focusInterval }
            intervalSecondsRemaining = isBreak ? breakInterval : min(focusInterval, studySecondsRemaining)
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
            : "You reached your \(selectedMinutes)-minute study goal."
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
        panel.title = "Study Timer"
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

struct StudyTimerView: View {
    @StateObject private var manager = StudyTimerManager.shared
    @StateObject private var settingsManager = ClockSettingsManager.shared
    let isDetached: Bool

    private var sessionPlan: String {
        let fullBlocks = manager.selectedMinutes / manager.focusMinutes
        let finalBlock = manager.selectedMinutes % manager.focusMinutes
        return "\(fullBlocks) × \(manager.focusMinutes) min + \(finalBlock) min"
    }

    private var plannedMinutes: Int {
        let breaks = (manager.selectedMinutes - 1) / manager.focusMinutes
        return manager.selectedMinutes + breaks * manager.breakMinutes
    }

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

    private var settings: ClockSettings { settingsManager.mainClockSettings }

    private var fontColor: Color {
        switch settings.fontColorName {
        case "white": return .white
        case "black": return .black
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "blue": return .blue
        case "purple": return .purple
        case "pink": return .pink
        case "cyan": return .cyan
        case "mint": return .mint
        case "teal": return .teal
        case "indigo": return .indigo
        default: return .green
        }
    }

    private var timerFont: Font {
        switch settings.fontDesign {
        case "monospaced": return .system(size: 34, weight: .semibold, design: .monospaced)
        case "serif": return .system(size: 34, weight: .semibold, design: .serif)
        case "led": return .custom("DSEG7Classic-Bold", size: 34)
        case "ultralight": return .system(size: 34, weight: .ultraLight)
        case "thin": return .system(size: 34, weight: .thin)
        case "light": return .system(size: 34, weight: .light)
        case "medium": return .system(size: 34, weight: .medium)
        case "bold": return .system(size: 34, weight: .bold)
        case "heavy": return .system(size: 34, weight: .heavy)
        case "black": return .system(size: 34, weight: .black)
        default: return .system(size: 34, weight: .semibold, design: .rounded)
        }
    }

    var body: some View {
        ZStack {
            if isDetached {
                if let photoID = settings.backgroundPhotoID {
                    BackgroundPhotoView(
                        photoID: photoID,
                        opacity: settings.backgroundPhotoOpacity,
                        aspectMode: settings.backgroundPhotoAspectMode
                    )
                }
                GlassBackdrop(style: settings.glassStyle, adjustableOpacity: settings.adjustableBlackOpacity)
            }

            VStack(spacing: 8) {
                if !manager.hasStarted {
                    Text("STUDY TIMER")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(fontColor.opacity(0.9))

                    HStack(spacing: 8) {
                        durationButton(30, title: "30 min")
                        durationButton(60, title: "1 hour")
                        durationButton(120, title: "2 hours")
                    }

                    VStack(spacing: 3) {
                        Text("Study blocks · \(sessionPlan)")
                            .fontWeight(.semibold)
                        Text("\(manager.breakMinutes)-min breaks between blocks · \(plannedMinutes) min total")
                    }
                    .font(.system(size: 11))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                } else {
                    Text(manager.isNotificationTest ? "TEST · \(manager.phaseTitle.uppercased())" : manager.phaseTitle.uppercased())
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(fontColor.opacity(0.85))

                    Text(format(manager.intervalSecondsRemaining))
                        .font(timerFont)
                        .monospacedDigit()
                        .foregroundStyle(fontColor)

                    Text(manager.isNotificationTest ? "10 s study · 5 s break · repeats" : "Study time left: \(format(manager.studySecondsRemaining))")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(fontColor.opacity(0.75))

                    if manager.studySecondsRemaining > 0 {
                        Text(nextPhase)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 12) {
                    Button(manager.isRunning ? "Pause" : (manager.hasStarted ? "Resume" : "Start")) {
                        manager.startOrPause()
                    }
                    .buttonStyle(.borderedProminent)

                    if manager.hasStarted {
                        Button("Reset") { manager.reset() }
                            .buttonStyle(.bordered)
                    }

                    if manager.isBreak {
                        Button("Skip Break") { manager.skipBreak() }
                            .buttonStyle(.bordered)
                    }
                }
                .controlSize(.small)
            }
            .padding(12)
        }
        .contextMenu {
            Menu("Study Length") {
                durationMenuButton(30, title: "30 Minutes")
                durationMenuButton(60, title: "1 Hour")
                durationMenuButton(120, title: "2 Hours")
            }
            Divider()
            if isDetached {
                Button("Attach to Main Clock") { manager.attach() }
                Button("Close Study Timer") {
                    NotificationCenter.default.post(name: .closeStudyTimerWindow, object: nil)
                }
            } else {
                Button("Separate from Main Clock") { manager.detach() }
            }
            Button("Reset Timer") { manager.reset() }
        }
    }

    private func format(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func durationButton(_ minutes: Int, title: String) -> some View {
        let isSelected = manager.selectedMinutes == minutes
        return Button {
            manager.selectDuration(minutes)
        } label: {
            HStack(spacing: 4) {
                if isSelected { Image(systemName: "checkmark") }
                Text(title)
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

    private func durationMenuButton(_ minutes: Int, title: String) -> some View {
        Button {
            manager.selectDuration(minutes)
        } label: {
            if manager.selectedMinutes == minutes { Label(title, systemImage: "checkmark") }
            else { Text(title) }
        }
    }
}
#endif
