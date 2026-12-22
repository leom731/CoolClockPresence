// (c) 2025 Leo Manderico
// COOL CLOCK PRESENCE
// All rights reserved
//
//  SettingsView.swift
//
//  Settings window for CoolClockPresence
//

#if os(macOS)
import SwiftUI

struct SettingsView: View {
    @StateObject private var settingsManager = ClockSettingsManager.shared
    @StateObject private var purchaseManager = PurchaseManager.shared
    @State private var showingPurchaseSheet = false
    @State private var appearanceTarget: ClockAppearanceTarget = .mainClock
    @AppStorage("photoWindowOpacity") private var photoWindowOpacity: Double = 1.0
    private let worldClockManager = WorldClockManager.shared
    private let settingsColumnWidth: CGFloat = 260
    private var appearanceSettings: ClockSettings { settingsManager.settings(for: appearanceTarget) }

    var body: some View {
        TabView {
            // Appearance Tab
            ScrollView {
                Form {
                    Picker("Appearance for", selection: $appearanceTarget) {
                        Text("Main Clock").tag(ClockAppearanceTarget.mainClock)
                        Text("Timer").tag(ClockAppearanceTarget.studyTimer)
                    }
                    .pickerStyle(.segmented)

                    Section(header: Text("Font Color").font(.headline).frame(maxWidth: .infinity, alignment: .center)) {
                        VStack(alignment: .center, spacing: 4) {
                            let premiumColors = ClockAppearanceOptions.premiumColors(for: appearanceTarget)
                            ForEach(ClockAppearanceOptions.freeColors(for: appearanceTarget)) { color in
                                colorButton(title: color.title, colorName: color.id)
                            }

                            Divider()

                            if purchaseManager.isPremium {
                                ForEach(premiumColors) { color in
                                    colorButton(title: color.title, colorName: color.id)
                                }
                            } else {
                                Text("\(premiumColors.count) more colors available with Premium")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            }
                        }
                        .padding(.bottom, purchaseManager.isPremium ? 12 : 0)
                        .frame(maxWidth: .infinity)
                    }

                    Section(header: Text("Glass Style").font(.headline).frame(maxWidth: .infinity, alignment: .center)) {
                        VStack(alignment: .center, spacing: 6) {
                            ForEach(ClockAppearanceOptions.glassStyles) { option in
                                glassStyleButton(title: option.title, styleName: option.id)
                            }

                            if appearanceSettings.glassStyle == "adjustableBlack" {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("Black Glass Opacity")
                                        Spacer()
                                        Text("\(Int(appearanceSettings.adjustableBlackOpacity * 100))%")
                                            .foregroundColor(.secondary)
                                    }
                                    Slider(value: appearanceBinding(\.adjustableBlackOpacity), in: 0.4...1.0, step: 0.05)
                                }
                                .padding(.top, 6)
                            }
                        }
                    }

                    if purchaseManager.isPremium {
                        Section(header: Text("Transparency").font(.headline).frame(maxWidth: .infinity, alignment: .center)) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Opacity")
                                    Spacer()
                                    Text("\(Int(appearanceSettings.clockOpacity * 100))%")
                                        .foregroundColor(.secondary)
                                }
                                Slider(value: appearanceBinding(\.clockOpacity), in: 0.3...1.0, step: 0.05)
                            }
                        }
                    } else {
                        Section(header: Text("Transparency").font(.headline).frame(maxWidth: .infinity, alignment: .center)) {
                            Button(appearanceTarget == .studyTimer ? "Timer Opacity 🔒 Premium" : "Clock Opacity 🔒 Premium") {
                                showingPurchaseSheet = true
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }

                    Section(header: Text("Photo Transparency").font(.headline).frame(maxWidth: .infinity, alignment: .center)) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Photo Window Opacity")
                                Spacer()
                                Text("\(Int(photoWindowOpacity * 100))%")
                                    .foregroundColor(.secondary)
                            }
                            Slider(value: $photoWindowOpacity, in: 0.2...1.0, step: 0.05)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
                .padding(.vertical, 8)
            }
            .tabItem {
                Label("Appearance", systemImage: "paintbrush.fill")
            }

            // Settings Tab (Combined Display & Behavior)
            ScrollView {
                VStack {
                    HStack {
                        Spacer()
                        VStack(alignment: .leading, spacing: 16) {
                            if purchaseManager.isPremium {
                                Toggle("Show Seconds", isOn: booleanBinding(\.showSeconds))
                                Toggle("Use 24-Hour Format", isOn: booleanBinding(\.use24HourFormat))
                            } else {
                                Button("Show Seconds 🔒 Premium") {
                                    showingPurchaseSheet = true
                                }
                                Button("Use 24-Hour Format 🔒 Premium") {
                                    showingPurchaseSheet = true
                                }
                            }

                            if purchaseManager.isPremium {
                                Toggle("Show Battery", isOn: booleanBinding(\.showBattery))
                            } else {
                                Button("Show Battery 🔒 Premium") {
                                    showingPurchaseSheet = true
                                }
                            }

                            if purchaseManager.isPremium {
                                Toggle("Always on Top", isOn: booleanBinding(\.alwaysOnTop))
                                Toggle("Disappear on Hover", isOn: booleanBinding(\.disappearOnHover))
                            } else {
                                Button("Always on Top 🔒 Premium") {
                                    showingPurchaseSheet = true
                                }
                                Button("Disappear on Hover 🔒 Premium") {
                                    showingPurchaseSheet = true
                                }
                            }

                            Button("Show Onboarding Again") {
                                NotificationCenter.default.post(name: NSNotification.Name("ShowOnboardingAgain"), object: nil)
                                // Close settings window after triggering onboarding
                                NSApp.windows.first(where: { $0.title == "Settings" })?.close()
                            }
                            .padding(.top, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(width: settingsColumnWidth, alignment: .leading)
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 16)
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .tabItem {
                Label("Settings", systemImage: "gearshape.fill")
            }

            TimerNotificationSettings()
                .tabItem {
                    Label("Timer", systemImage: "timer")
                }

            // Premium Tab
            if !purchaseManager.isPremium {
                VStack(spacing: 20) {
                    Image(systemName: "star.circle.fill")
                        .font(.system(size: 60))
                        .foregroundColor(.yellow)

                    Text("Upgrade to Premium")
                        .font(.title)
                        .fontWeight(.bold)

                    Text("Unlock all colors, battery display, seconds, and more!")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)

                    Button("⭐️ Upgrade to Premium ($1.99)") {
                        showingPurchaseSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Spacer()
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .tabItem {
                    Label("Premium", systemImage: "star.fill")
                }
            }
        }
        .frame(minWidth: 500, minHeight: 520)
        .sheet(isPresented: $showingPurchaseSheet) {
            PurchaseView()
        }
    }

    @ViewBuilder
    private func glassStyleButton(title: String, styleName: String) -> some View {
        Button(action: {
            updateAppearance(\.glassStyle, value: styleName)
        }) {
            HStack {
                Spacer()
                Text(title)
                if appearanceSettings.glassStyle == styleName {
                    Image(systemName: "checkmark")
                        .foregroundColor(.accentColor)
                        .padding(.leading, 4)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundColor(.primary)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func colorButton(title: String, colorName: String) -> some View {
        Button(action: {
            updateAppearance(\.fontColorName, value: colorName)
        }) {
            HStack {
                Spacer()
                Text(title)
                if appearanceSettings.fontColorName == colorName {
                    Image(systemName: "checkmark")
                        .foregroundColor(.accentColor)
                        .padding(.leading, 4)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundColor(.primary)
        .frame(maxWidth: .infinity)
    }

    private func updateMainAndWorld<T>(_ keyPath: WritableKeyPath<ClockSettings, T>, value: T) {
        settingsManager.updateMainClockProperty(keyPath, value: value)
        worldClockManager.updateAllClockSettings(keyPath, value: value)
    }

    private func booleanBinding(_ keyPath: WritableKeyPath<ClockSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { settingsManager.mainClockSettings[keyPath: keyPath] },
            set: { newValue in
                updateMainAndWorld(keyPath, value: newValue)
            }
        )
    }

    private func updateAppearance<T>(_ keyPath: WritableKeyPath<ClockSettings, T>, value: T) {
        if appearanceTarget == .mainClock {
            updateMainAndWorld(keyPath, value: value)
        } else {
            settingsManager.updateAppearance(for: appearanceTarget, keyPath, value: value)
        }
    }

    private func appearanceBinding(_ keyPath: WritableKeyPath<ClockSettings, Double>) -> Binding<Double> {
        Binding(
            get: { appearanceSettings[keyPath: keyPath] },
            set: { updateAppearance(keyPath, value: $0) }
        )
    }
}

private struct TimerNotificationSettings: View {
    @ObservedObject private var reminders = StudyTimerManager.shared.reminders

    var body: some View {
        Form {
            Section {
                Toggle("Notify on iPhone and Apple Watch", isOn: Binding(
                    get: { reminders.isEnabled },
                    set: { reminders.setEnabled($0) }
                ))
                .disabled(reminders.isRequestingAccess)

                Text("Get an alert when each break starts and your session ends. Mac notifications stay on. The 10-second test runs only on this Mac.")
                    .foregroundStyle(.secondary)

                if reminders.isRequestingAccess {
                    ProgressView("Waiting for Reminders access…")
                        .controlSize(.small)
                } else if let issue = reminders.issue {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(issue, systemImage: "exclamationmark.triangle")
                        if reminders.isEnabled {
                            Button("Try Again") { reminders.setEnabled(true) }
                        }
                    }
                } else if reminders.isEnabled {
                    TimelineView(.explicit([Date()] + reminders.scheduledDates)) { context in
                        if let next = reminders.scheduledDates.first(where: { $0 > context.date }) {
                            if next == reminders.testDate {
                                LabeledContent("Test at \(next.formatted(date: .omitted, time: .standard))") {
                                    Button("Cancel Test") { reminders.toggleTest() }
                                }
                            } else {
                                LabeledContent("Next reminder", value: next.formatted(date: .omitted, time: .standard))
                            }
                        } else {
                            Button("Send Test Reminder in 2 Minutes") { reminders.toggleTest() }
                        }
                    }
                }
            } header: {
                Text("Work/Study Timer")
            }

            Section("iCloud Reminders") {
                Text("Full Reminders access lets the timer manage alerts in a separate CoolClockPresence list. Pausing, resetting or quitting cancels upcoming alerts.")
                Text("Turn on iCloud Reminders on your Mac and iPhone with the same Apple Account. Allow Reminders notifications on iPhone and mirror them on Apple Watch.")
                Text("Apple usually alerts one device at a time. Last-minute changes may take time to sync.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
    }
}
#endif
