// (c) 2025 Leo Manderico
// COOL CLOCK PRESENCE
// All rights reserved
//
//  ClockSettingsManager.swift
//6u867uhb //  Manages per-window clock settings with persistence and migration
//

#if os(macOS)
import Foundation
import Combine

enum ClockAppearanceTarget: Int {
    case mainClock
    case studyTimer
}

/// Persists main clock and study timer settings.
final class ClockSettingsManager: ObservableObject {
    static let shared = ClockSettingsManager()

    @Published private(set) var mainClockSettings: ClockSettings
    @Published private var customStudyTimerSettings: ClockSettings?
    @Published var isMainClockVisible: Bool = true
    private let defaults = UserDefaults.standard
    private static let studyTimerSettingsKey = "studyTimerSettings"

    var studyTimerSettings: ClockSettings {
        if let customStudyTimerSettings { return customStudyTimerSettings }

        var settings = mainClockSettings
        settings.fontColorName = "orange"
        settings.clockOpacity = ClockSettings.default.clockOpacity
        return settings
    }

    private init() {
        customStudyTimerSettings = defaults.data(forKey: Self.studyTimerSettingsKey)
            .flatMap { try? JSONDecoder().decode(ClockSettings.self, from: $0) }

        // Load existing settings or migrate from global @AppStorage
        if let data = defaults.data(forKey: ClockSettings.mainClockKey),
           let settings = try? JSONDecoder().decode(ClockSettings.self, from: data) {
            mainClockSettings = settings
        } else {
            // Migrate from old global @AppStorage keys
            mainClockSettings = Self.migrateGlobalSettings()
            saveMainClockSettings()
        }

        // Observe photo deletions to clear from background if needed
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("PhotoDeleted"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, let photoID = notification.userInfo?["photoID"] as? UUID else { return }

            if self.mainClockSettings.backgroundPhotoID == photoID {
                self.updateMainClockProperty(\.backgroundPhotoID, value: nil)
            }
            if self.customStudyTimerSettings?.backgroundPhotoID == photoID {
                self.updateAppearance(for: .studyTimer, \.backgroundPhotoID, value: nil)
            }
        }
    }

    /// Update main clock settings and persist to UserDefaults
    func updateMainClock(_ settings: ClockSettings) {
        mainClockSettings = settings
        saveMainClockSettings()
    }

    /// Update a specific property of main clock settings
    func updateMainClockProperty<T>(_ keyPath: WritableKeyPath<ClockSettings, T>, value: T) {
        mainClockSettings[keyPath: keyPath] = value
        saveMainClockSettings()
    }

    func settings(for target: ClockAppearanceTarget) -> ClockSettings {
        switch target {
        case .mainClock: mainClockSettings
        case .studyTimer: studyTimerSettings
        }
    }

    func updateAppearance<T>(
        for target: ClockAppearanceTarget,
        _ keyPath: WritableKeyPath<ClockSettings, T>,
        value: T
    ) {
        switch target {
        case .mainClock:
            updateMainClockProperty(keyPath, value: value)
        case .studyTimer:
            var settings = studyTimerSettings
            settings[keyPath: keyPath] = value
            customStudyTimerSettings = settings
            if let data = try? JSONEncoder().encode(settings) {
                defaults.set(data, forKey: Self.studyTimerSettingsKey)
            }
        }
    }

    /// Save main clock settings to UserDefaults
    private func saveMainClockSettings() {
        if let data = try? JSONEncoder().encode(mainClockSettings) {
            defaults.set(data, forKey: ClockSettings.mainClockKey)
        }
    }

    /// Migrate settings from old global @AppStorage keys to new ClockSettings model
    private static func migrateGlobalSettings() -> ClockSettings {
        let defaults = UserDefaults.standard

        return ClockSettings(
            fontColorName: defaults.string(forKey: "fontColorName") ?? "green",
            fontDesign: defaults.string(forKey: "fontDesign") ?? "rounded",
            glassStyle: defaults.string(forKey: "glassStyle") ?? "liquid",
            adjustableBlackOpacity: {
                let value = defaults.double(forKey: "adjustableBlackOpacity")
                return value != 0 ? value : 0.82
            }(),
            showSeconds: defaults.bool(forKey: "showSeconds"),
            use24HourFormat: defaults.bool(forKey: "use24HourFormat"),
            showBattery: defaults.bool(forKey: "showBattery"),
            alwaysOnTop: defaults.bool(forKey: "clockPresence.alwaysOnTop"),
            disappearOnHover: defaults.bool(forKey: "disappearOnHover"),
            clockOpacity: {
                let value = defaults.double(forKey: "clockOpacity")
                return value != 0 ? value : 1.0
            }()
        )
    }

    /// Perform one-time migration from old @AppStorage system
    /// Called on app launch to ensure migration happens exactly once
    func performMigrationIfNeeded() {
        let migrationKey = "hasPerformedClockSettingsMigration_v1"
        guard !defaults.bool(forKey: migrationKey) else { return }

        print("🔄 Performing clock settings migration...")

        // Migration happens automatically in init if no mainClockSettings exist
        // Just mark as complete
        defaults.set(true, forKey: migrationKey)

        print("✅ Clock settings migration completed")
    }
}

#endif
