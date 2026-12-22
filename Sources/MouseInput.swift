import GameController

/// Mouse Bluetooth o USB. GameController entrega el movimiento sin pasar por AssistiveTouch.
@MainActor
final class MouseInput {
    static let shared = MouseInput()
    static let changed = Notification.Name("MouseInputChanged")

    enum State { case none, detected, active }

    private(set) var state = State.none {
        didSet { if state != oldValue { NotificationCenter.default.post(name: Self.changed, object: nil) } }
    }

    private var isPressed = false
    private var lastEvent = Date.distantPast
    private var desktop: DesktopViewController { DesktopSession.shared.desktop }

    /// Con AssistiveTouch activado, iOS convierte además cada clic en un toque: así no se cuenta dos veces.
    var isInUse: Bool { isPressed || Date.now.timeIntervalSince(lastEvent) < 0.5 }

    func start() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(mousesChanged), name: .GCMouseDidConnect, object: nil)
        center.addObserver(self, selector: #selector(mousesChanged), name: .GCMouseDidDisconnect, object: nil)
        mousesChanged()
    }

    @objc private func mousesChanged() {
        let mice = GCMouse.mice()
        for mouse in mice {
            guard let input = mouse.mouseInput else { continue }
            input.mouseMovedHandler = { _, x, y in
                MainActor.assumeIsolated { MouseInput.shared.moved(x: CGFloat(x), y: CGFloat(y)) }
            }
            input.leftButton.pressedChangedHandler = { _, _, pressed in
                MainActor.assumeIsolated { MouseInput.shared.pressed(pressed) }
            }
            input.scroll.valueChangedHandler = { _, x, y in
                MainActor.assumeIsolated { MouseInput.shared.scrolled(x: CGFloat(x), y: CGFloat(y)) }
            }
        }
        if mice.isEmpty {
            pressed(false)
            state = .none
        } else if state == .none {
            state = .detected
        }
    }

    private func registerEvent() {
        lastEvent = .now
        state = .active
    }

    /// GameController informa el eje vertical hacia arriba; el escritorio lo usa hacia abajo.
    func moved(x: CGFloat, y: CGFloat) {
        registerEvent()
        guard DesktopSession.shared.isConnected else { return }
        let speed = 1 + min(1.5, hypot(x, y) / 30)
        desktop.moveCursor(by: CGPoint(x: x * speed, y: -y * speed))
    }

    func pressed(_ pressed: Bool) {
        guard pressed != isPressed else { return }
        registerEvent()
        // Soltar siempre se procesa, para no dejar una ventana agarrada si se desconecta el monitor.
        guard DesktopSession.shared.isConnected || !pressed else { return }
        isPressed = pressed
        if pressed { desktop.pointerDown() } else { desktop.pointerUp() }
    }

    /// En iOS la rueda llega con los ejes cruzados: el primero es el vertical, positivo hacia abajo.
    func scrolled(x: CGFloat, y: CGFloat) {
        registerEvent()
        guard DesktopSession.shared.isConnected, x != 0 || y != 0 else { return }
        desktop.scroll(by: CGPoint(x: y * 40, y: x * 40))
    }
}
