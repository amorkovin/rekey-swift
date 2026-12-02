import AppKit
import SwiftUI

/// The borderless panel behind the indicator. It can never become key or main, and with
/// `.nonactivatingPanel` clicking it does not activate Rekey, so ⌘V keeps going to the user's app.
final class IndicatorPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 54),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        ignoresMouseEvents = true
    }
}

/// Hosting view that accepts the first click (the panel is never key) and treats the whole pill as one
/// click target.
private final class IndicatorHostingView: NSHostingView<IndicatorView> {
    var onClick: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

/// `IndicatorPresenting` implementation. Spec 02 §4, spec 03 §7.
///
/// Focus safety: the panel is shown only with `orderFrontRegardless()`; it overrides
/// `canBecomeKey`/`canBecomeMain` to false, is `.nonactivatingPanel`, and this class never calls
/// `NSApp.activate` or `makeKey*`. Without a button the panel also ignores mouse events.
@MainActor
final class IndicatorPanelController: IndicatorPresenting {
    static let fadeDuration: TimeInterval = 0.18
    static let autoHide: Duration = .milliseconds(1500)
    static let errorAutoHide: Duration = .milliseconds(12000)

    private let panel = IndicatorPanel()
    private let hostingView: IndicatorHostingView
    private let isEnabled: @MainActor () -> Bool
    private let mouseLocation: @MainActor () -> CGPoint

    private var anchor: CGPoint = .zero
    private var onClick: (@MainActor () -> Void)?
    private var hideTask: Task<Void, Never>?
    /// Bumped on every show/hide so a stale fade-out completion can't order out a newer pill.
    private var generation = 0
    private var isShown = false

    /// - Parameter isEnabled: reads "Show progress next to the cursor" (`general.showIndicator`).
    init(
        isEnabled: @escaping @MainActor () -> Bool,
        mouseLocation: @escaping @MainActor () -> CGPoint = { NSEvent.mouseLocation }
    ) {
        self.isEnabled = isEnabled
        self.mouseLocation = mouseLocation
        hostingView = IndicatorHostingView(rootView: IndicatorView(state: .empty))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        hostingView.onClick = { [weak self] in self?.handleClick() }
    }

    @discardableResult
    func show(_ state: IndicatorState, onClick: (@MainActor () -> Void)?) -> Bool {
        guard isEnabled() else {
            // Turned off mid-action: don't leave the working pill shown earlier on screen.
            hide()
            return false
        }

        hideTask?.cancel()
        generation += 1
        let wasShown = isShown
        self.onClick = state.button == nil ? nil : onClick

        hostingView.rootView = IndicatorView(state: state)
        hostingView.layoutSubtreeIfNeeded()
        let size = hostingView.fittingSize

        if !wasShown || state.kind == .working {
            anchor = mouseLocation()
        }
        let frames = NSScreen.screens.map(\.frame)
        let area: CGRect
        if let index = IndicatorLayout.screenIndex(containing: anchor, frames: frames) {
            area = NSScreen.screens[index].visibleFrame
        } else {
            area = CGRect(origin: .zero, size: CGSize(width: 1440, height: 900))
        }
        let origin = IndicatorLayout.origin(anchor: anchor, size: size, area: area)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)

        panel.ignoresMouseEvents = state.button == nil
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        isShown = true

        if state.kind != .working {
            let delay = state.kind == .error ? Self.errorAutoHide : Self.autoHide
            hideTask = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                self?.hide()
            }
        }
        return true
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        onClick = nil
        guard isShown else { return }
        isShown = false
        generation += 1
        let token = generation
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == token else { return }
                self.panel.orderOut(nil)
            }
        }
    }

    private func handleClick() {
        guard let handler = onClick else { return }
        hide()
        handler()
    }
}
