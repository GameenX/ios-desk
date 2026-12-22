import UIKit

/// El escritorio que se dibuja en el monitor.
final class DesktopViewController: UIViewController {
    private enum Drag {
        case move(DeskWindow, CGPoint)
        case resize(DeskWindow, CGPoint)
        case content(DeskWindow)
    }

    private let desk = UIView()
    private let wallpaper = CAGradientLayer()
    private let windowLayer = UIView()
    private let menuBar = UIView()
    private let menuTitle = UILabel()
    private let clock = UILabel()
    private let dock = UIView()
    private let dockStack = UIStackView()
    private let cursor = UIImageView()

    private var cursorPoint = CGPoint.zero
    private var hasPlacedCursor = false
    private var drag: Drag?
    private var minimized: [(window: DeskWindow, button: UIButton)] = []
    private var focused: DeskWindow?
    private var timer: Timer?
    private var opened = 0

    private static let menuHeight: CGFloat = 28
    private static let dockHeight: CGFloat = 64

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.addSubview(desk)

        wallpaper.colors = [UIColor(red: 0.07, green: 0.16, blue: 0.22, alpha: 1).cgColor,
                            UIColor(red: 0.12, green: 0.42, blue: 0.45, alpha: 1).cgColor]
        wallpaper.endPoint = CGPoint(x: 1, y: 1)
        desk.layer.addSublayer(wallpaper)
        desk.addSubview(windowLayer)
        windowLayer.clipsToBounds = true

        menuBar.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        menuTitle.text = "iOS Desk"
        for label in [menuTitle, clock] {
            label.textColor = .white
            label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            menuBar.addSubview(label)
        }
        clock.textAlignment = .right
        desk.addSubview(menuBar)

        dock.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        dock.layer.cornerRadius = 18
        dockStack.spacing = 6
        dockStack.distribution = .fillEqually
        dock.addSubview(dockStack)
        desk.addSubview(dock)
        addToDock("globe") { [weak self] in self?.open(BrowserView()) }
        addToDock("note.text") { [weak self] in self?.open(NotesView()) }
        addToDock("folder.fill") { [weak self] in self?.open(FilesView()) }

        let pointer = UIImage.SymbolConfiguration(pointSize: 22, weight: .bold)
        cursor.image = UIImage(systemName: "cursorarrow", withConfiguration: pointer)
        cursor.tintColor = .white
        cursor.layer.shadowColor = UIColor.black.cgColor
        cursor.layer.shadowOpacity = 1
        cursor.layer.shadowRadius = 1.5
        cursor.layer.shadowOffset = .zero
        cursor.sizeToFit()
        desk.addSubview(cursor)

        updateClock()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateClock() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // En un 4K informado a escala 1x todo se vería diminuto: se agranda el escritorio.
        let factor: CGFloat = view.bounds.width > 2600 ? 2 : 1
        desk.transform = .identity
        desk.bounds = CGRect(x: 0, y: 0, width: view.bounds.width / factor, height: view.bounds.height / factor)
        desk.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        desk.transform = CGAffineTransform(scaleX: factor, y: factor)

        let size = desk.bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wallpaper.frame = desk.bounds
        CATransaction.commit()
        menuBar.frame = CGRect(x: 0, y: 0, width: size.width, height: Self.menuHeight)
        menuTitle.frame = CGRect(x: 14, y: 0, width: 200, height: Self.menuHeight)
        clock.frame = CGRect(x: size.width - 254, y: 0, width: 240, height: Self.menuHeight)
        windowLayer.frame = CGRect(x: 0, y: Self.menuHeight, width: size.width,
                                   height: max(0, size.height - Self.menuHeight))
        layoutDock()
        if !hasPlacedCursor && size.width > 0 {
            hasPlacedCursor = true
            cursorPoint = CGPoint(x: size.width / 2, y: size.height / 2)
        }
        moveCursor(by: .zero)
    }

    private func layoutDock() {
        let width = CGFloat(dockStack.arrangedSubviews.count) * 58 + 16
        dock.frame = CGRect(x: (desk.bounds.width - width) / 2, y: desk.bounds.height - Self.dockHeight - 10,
                            width: width, height: Self.dockHeight)
        dockStack.frame = dock.bounds.insetBy(dx: 8, dy: 6)
        dockStack.layoutIfNeeded()
    }

    private func updateClock() {
        clock.text = Date.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    @discardableResult
    private func addToDock(_ symbol: String, action: @escaping () -> Void) -> UIButton {
        let button = symbolButton(symbol, size: 24, color: .white, action: action)
        dockStack.addArrangedSubview(button)
        return button
    }

    // MARK: Ventanas

    func open(_ content: DeskContent) {
        loadViewIfNeeded()
        let area = windowLayer.bounds
        let size = CGSize(width: max(DeskWindow.minimum.width, area.width * 0.58),
                          height: max(DeskWindow.minimum.height, area.height * 0.72))
        let step = CGFloat(opened % 6) * 32
        opened += 1
        let frame = CGRect(origin: CGPoint(x: area.width * 0.08 + step, y: 20 + step), size: size)
        let window = DeskWindow(content: content, frame: frame)
        window.onClose = { [weak self, weak window] in
            guard let self, let window else { return }
            window.removeFromSuperview()
            if self.focused === window { self.focusTopWindow() }
        }
        window.onMinimize = { [weak self, weak window] in
            guard let self, let window else { return }
            self.minimize(window)
        }
        window.onZoom = { [weak self, weak window] in
            guard let self, let window else { return }
            if let old = window.restoreFrame {
                window.frame = old
                window.restoreFrame = nil
            } else {
                window.restoreFrame = window.frame
                var full = self.windowLayer.bounds
                full.size.height -= Self.dockHeight + 16
                window.frame = full
            }
        }
        windowLayer.addSubview(window)
        focus(window)
    }

    private func minimize(_ window: DeskWindow) {
        window.isHidden = true
        let button = addToDock("macwindow") { [weak self, weak window] in
            guard let self, let window else { return }
            self.restore(window)
        }
        minimized.append((window, button))
        layoutDock()
        focusTopWindow()
    }

    private func restore(_ window: DeskWindow) {
        if let index = minimized.firstIndex(where: { $0.window === window }) {
            minimized.remove(at: index).button.removeFromSuperview()
        }
        window.isHidden = false
        layoutDock()
        focus(window)
    }

    private func focus(_ window: DeskWindow?) {
        focused?.isFocused = false
        focused = window
        window?.isFocused = true
        if let window { windowLayer.bringSubviewToFront(window) }
    }

    private func focusTopWindow() {
        focus(visibleWindows.first)
    }

    private var visibleWindows: [DeskWindow] {
        windowLayer.subviews.reversed().compactMap { $0 as? DeskWindow }.filter { !$0.isHidden }
    }

    private func window(at point: CGPoint) -> DeskWindow? {
        let local = desk.convert(point, to: windowLayer)
        guard windowLayer.bounds.contains(local) else { return nil }
        return visibleWindows.first { $0.frame.contains(local) }
    }

    // MARK: Entrada desde el iPhone

    func moveCursor(by delta: CGPoint) {
        guard desk.bounds.width > 1, desk.bounds.height > 1 else { return }
        cursorPoint.x = min(max(cursorPoint.x + delta.x, 0), desk.bounds.width - 1)
        cursorPoint.y = min(max(cursorPoint.y + delta.y, 0), desk.bounds.height - 1)
        cursor.frame.origin = CGPoint(x: cursorPoint.x - 5, y: cursorPoint.y - 3)

        switch drag {
        case let .move(window, offset):
            let point = desk.convert(cursorPoint, to: windowLayer)
            window.restoreFrame = nil
            window.frame.origin = CGPoint(x: point.x - offset.x, y: max(0, point.y - offset.y))
        case let .resize(window, offset):
            let point = desk.convert(cursorPoint, to: window)
            window.restoreFrame = nil
            window.frame.size = CGSize(width: max(DeskWindow.minimum.width, point.x + offset.x),
                                       height: max(DeskWindow.minimum.height, point.y + offset.y))
        case let .content(window):
            window.content.pointerMoved(to: desk.convert(cursorPoint, to: window.content), dragging: true)
        case nil:
            if !dock.frame.contains(cursorPoint), let window = window(at: cursorPoint) {
                let local = desk.convert(cursorPoint, to: window)
                if window.zone(at: local) == .content {
                    window.content.pointerMoved(to: desk.convert(cursorPoint, to: window.content), dragging: false)
                }
            }
        }
    }

    func pointerDown() {
        if dock.frame.contains(cursorPoint) {
            dock.activateControl(at: desk.convert(cursorPoint, to: dock))
            return
        }
        guard let window = window(at: cursorPoint) else { return }
        focus(window)
        let local = desk.convert(cursorPoint, to: window)
        switch window.zone(at: local) {
        case .bar:
            if !window.pressBar(at: local) { drag = .move(window, local) }
        case .resize:
            drag = .resize(window, CGPoint(x: window.bounds.width - local.x, y: window.bounds.height - local.y))
        case .content:
            drag = .content(window)
            window.content.pointerDown(at: desk.convert(cursorPoint, to: window.content))
        }
    }

    func pointerUp() {
        if case let .content(window) = drag {
            window.content.pointerUp(at: desk.convert(cursorPoint, to: window.content))
        }
        drag = nil
    }

    func click() {
        pointerDown()
        pointerUp()
    }

    func scroll(by delta: CGPoint) {
        guard let window = window(at: cursorPoint) else { return }
        window.content.scroll(by: delta, at: desk.convert(cursorPoint, to: window.content))
    }

    func insertText(_ text: String) { focused?.content.insertText(text) }
    func press(_ key: DeskKey) { focused?.content.press(key) }
}
