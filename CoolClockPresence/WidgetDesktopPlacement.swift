#if os(macOS)
import AppKit
import SwiftUI

@Observable
final class WidgetDesktopPlacement {
    @ObservationIgnored private weak var window: NSWindow?
    private let preferenceKey: String
    private(set) var staysOnThisDesktop: Bool

    init(for window: NSWindow, id: String) {
        self.window = window
        let preferenceKey = "widgetDesktop.\(id).stayOnThisDesktop"
        self.preferenceKey = preferenceKey
        staysOnThisDesktop = UserDefaults.standard.bool(forKey: preferenceKey)
        applyCollectionBehavior(to: window)
    }

    func setStayOnThisDesktop(_ enabled: Bool) {
        guard let window, enabled != staysOnThisDesktop else { return }
        staysOnThisDesktop = enabled
        UserDefaults.standard.set(enabled, forKey: preferenceKey)

        // Reorder the window so AppKit applies the new membership on the current Space.
        let wasVisible = window.isVisible
        let wasKey = window.isKeyWindow
        if wasVisible { window.orderOut(nil) }
        applyCollectionBehavior(to: window)
        if wasVisible { window.orderFrontRegardless() }
        if wasKey { window.makeKey() }
    }

    private func applyCollectionBehavior(to window: NSWindow) {
        window.collectionBehavior = [
            staysOnThisDesktop ? .managed : .canJoinAllSpaces,
            .fullScreenAuxiliary
        ]
    }
}

struct StayOnThisDesktopMenuItem: View {
    @Environment(WidgetDesktopPlacement.self) private var placement: WidgetDesktopPlacement?

    var body: some View {
        if let placement {
            Toggle("Stay on This Desktop", isOn: Binding(
                get: { placement.staysOnThisDesktop },
                set: placement.setStayOnThisDesktop
            ))
            .keyboardShortcut("l", modifiers: .command)
        }
    }
}
#endif
