// (c) 2025 Leo Manderico
// COOL CLOCK PRESENCE
// All rights reserved

#if os(macOS)
import SwiftUI
import AppKit

enum ClockAppearanceOptions {
    struct Option: Identifiable {
        let title: String
        let id: String

        init(_ title: String, _ value: String) {
            self.title = title
            self.id = value
        }
    }

    private static let orange = Option("Orange", "orange")
    private static let freeColors: [Option] = [.init("White", "white"), .init("Green", "green")]
    private static let premiumColors: [Option] = [
        .init("Black", "black"), .init("Cyan", "cyan"), .init("Red", "red"),
        orange, .init("Yellow", "yellow"), .init("Blue", "blue"),
        .init("Purple", "purple"), .init("Pink", "pink"), .init("Mint", "mint"),
        .init("Teal", "teal"), .init("Indigo", "indigo")
    ]
    static func freeColors(for target: ClockAppearanceTarget) -> [Option] {
        target == .studyTimer ? freeColors + [orange] : freeColors
    }

    static func premiumColors(for target: ClockAppearanceTarget) -> [Option] {
        target == .studyTimer ? premiumColors.filter { $0.id != orange.id } : premiumColors
    }

    static let fontDesigns: [Option] = [
        .init("Rounded (Default)", "rounded"), .init("Monospaced", "monospaced"),
        .init("Serif", "serif"), .init("Time Circuit (LED)", "led")
    ]
    static let fontWeights: [Option] = [
        .init("Ultra Light", "ultralight"), .init("Thin", "thin"), .init("Light", "light"),
        .init("Medium", "medium"), .init("Bold", "bold"), .init("Heavy", "heavy"), .init("Black", "black")
    ]
    static let glassStyles: [Option] = [
        .init("Liquid Glass", "liquid"), .init("Clear Glass", "clear"),
        .init("Black Glass", "black"), .init("Adjustable Black Glass", "adjustableBlack")
    ]
    static let photoOpacities = [1.0, 0.8, 0.6, 0.4, 0.2]
    static let photoDisplayModes: [Option] = [.init("Aspect Fill", "fill"), .init("Aspect Fit", "fit")]
}

struct ClockAppearanceMenu: View {
    let target: ClockAppearanceTarget

    @ObservedObject private var settingsManager = ClockSettingsManager.shared
    @ObservedObject private var purchaseManager = PurchaseManager.shared
    @ObservedObject private var photoManager = PhotoWindowManager.shared

    private var settings: ClockSettings { settingsManager.settings(for: target) }

    private static let menuCheckmarkImage: NSImage = {
        NSImage(named: NSImage.menuOnStateTemplateName) ?? NSImage(size: NSSize(width: 12, height: 12))
    }()
    private static let menuEmptyCheckmarkImage: NSImage = {
        let image = NSImage(size: menuCheckmarkImage.size)
        image.lockFocus()
        NSColor.clear.set()
        NSBezierPath(rect: NSRect(origin: .zero, size: menuCheckmarkImage.size)).fill()
        image.unlockFocus()
        image.isTemplate = true
        return image
    }()
    private var checkmarkTemplate: NSImage { Self.menuCheckmarkImage }
    private var emptyCheckmarkTemplate: NSImage { Self.menuEmptyCheckmarkImage }
    private var checkmarkIconWidth: CGFloat { checkmarkTemplate.size.width }

    var body: some View {
        Menu("Appearance") {
            Menu("Font Color") {
                ForEach(ClockAppearanceOptions.freeColors(for: target), content: fontColorButton)
                if purchaseManager.isPremium {
                    Divider()
                    ForEach(ClockAppearanceOptions.premiumColors(for: target), content: fontColorButton)
                }
            }

            Menu("Font Style") {
                ForEach(ClockAppearanceOptions.fontDesigns) { option in
                    selectionButton(option.title, \.fontDesign, value: option.id)
                }
                Divider()
                ForEach(ClockAppearanceOptions.fontWeights) { option in
                    selectionButton(option.title, \.fontDesign, value: option.id)
                }
            }

            Button("Glass Style…") {
                let selector = target == .studyTimer
                    ? #selector(AppDelegate.showStudyTimerGlassStyleMenu)
                    : #selector(AppDelegate.showGlassStyleMenuFromContextMenu)
                performMenuAction(selector)
            }

            Menu("Background Photo") {
                Button("None") {
                    settingsManager.updateAppearance(for: target, \.backgroundPhotoID, value: nil)
                }

                if photoManager.savedPhotos.isEmpty {
                    Text("No photos available")
                    Button("Add Photo...") {
                        performMenuAction(#selector(AppDelegate.showPhotoPicker))
                    }
                } else {
                    Divider()
                    ForEach(photoManager.savedPhotos, id: \.id) { photo in
                        selectionButton(photo.displayName, \.backgroundPhotoID, value: photo.id)
                    }
                    Divider()

                    Menu("Opacity") {
                        ForEach(ClockAppearanceOptions.photoOpacities, id: \.self) { opacity in
                            let isSelected = abs(settings.backgroundPhotoOpacity - opacity) < 0.001
                            Button {
                                settingsManager.updateAppearance(for: target, \.backgroundPhotoOpacity, value: opacity)
                            } label: {
                                selectionLabel("\(Int(opacity * 100))%", isSelected: isSelected)
                            }
                        }
                    }

                    Menu("Display Mode") {
                        ForEach(ClockAppearanceOptions.photoDisplayModes) { option in
                            selectionButton(option.title, \.backgroundPhotoAspectMode, value: option.id)
                        }
                    }
                }
            }
        }
    }

    private func performMenuAction(_ selector: Selector) {
        if !NSApp.sendAction(selector, to: NSApp.delegate, from: nil) {
            NSApp.sendAction(selector, to: nil, from: nil)
        }
    }

    private func fontColorButton(_ option: ClockAppearanceOptions.Option) -> some View {
        Button {
            settingsManager.updateAppearance(for: target, \.fontColorName, value: option.id)
        } label: {
            let isSelected = settings.fontColorName == option.id
            HStack(spacing: 8) {
                Image(nsImage: isSelected ? checkmarkTemplate : emptyCheckmarkTemplate)
                    .frame(width: checkmarkIconWidth, alignment: .leading)
                Text(option.title)
            }
        }
    }

    private func selectionButton<Value: Equatable>(
        _ title: String,
        _ keyPath: WritableKeyPath<ClockSettings, Value>,
        value: Value
    ) -> some View {
        Button {
            settingsManager.updateAppearance(for: target, keyPath, value: value)
        } label: {
            selectionLabel(title, isSelected: settings[keyPath: keyPath] == value)
        }
    }

    @ViewBuilder
    private func selectionLabel(_ title: String, isSelected: Bool) -> some View {
        if isSelected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }
}
#endif
