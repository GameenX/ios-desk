import UIKit
import UniformTypeIdentifiers

/// Recibe el teclado del iPhone (o uno Bluetooth) y lo manda al escritorio.
final class KeyCaptureView: UIView, UIKeyInput {
    var onText: ((String) -> Void)?
    var onKey: ((DeskKey) -> Void)?

    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    var spellCheckingType: UITextSpellCheckingType = .no

    override var canBecomeFirstResponder: Bool { true }
    var hasText: Bool { true }

    func insertText(_ text: String) {
        switch text {
        case "\n": onKey?(.enter)
        case "\t": onKey?(.tab)
        default: onText?(text)
        }
    }

    func deleteBackward() { onKey?(.backspace) }

    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow, UIKeyCommand.inputUpArrow,
         UIKeyCommand.inputDownArrow, UIKeyCommand.inputEscape].map {
            let command = UIKeyCommand(input: $0, modifierFlags: [], action: #selector(handle(_:)))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }

    @objc private func handle(_ command: UIKeyCommand) {
        switch command.input {
        case UIKeyCommand.inputLeftArrow: onKey?(.left)
        case UIKeyCommand.inputRightArrow: onKey?(.right)
        case UIKeyCommand.inputUpArrow: onKey?(.up)
        case UIKeyCommand.inputDownArrow: onKey?(.down)
        default: onKey?(.escape)
        }
    }
}

final class TrackpadViewController: UIViewController, UIDocumentPickerDelegate {
    private let pad = UIView()
    private let status = UILabel()
    private let hint = UILabel()
    private let capture = KeyCaptureView()
    private var lastDrag = CGPoint.zero
    private var isDragging = false
    private var desktop: DesktopViewController { DesktopSession.shared.desktop }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .black

        status.font = .preferredFont(forTextStyle: .headline)
        status.textAlignment = .center
        status.numberOfLines = 0

        pad.backgroundColor = UIColor(white: 0.1, alpha: 1)
        pad.layer.cornerRadius = 24
        hint.text = "Un dedo: mover\nToque: clic\nDos dedos: desplazar\nMantener y mover: arrastrar"
        hint.numberOfLines = 0
        hint.textAlignment = .center
        hint.textColor = .tertiaryLabel
        hint.font = .preferredFont(forTextStyle: .subheadline)

        let keyboard = barButton("Teclado", "keyboard") { [weak self] in
            guard let self else { return }
            if self.capture.isFirstResponder {
                self.capture.resignFirstResponder()
            } else {
                self.capture.becomeFirstResponder()
            }
        }
        let files = barButton("Importar", "square.and.arrow.down") { [weak self] in
            guard let self else { return }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
            picker.allowsMultipleSelection = true
            picker.delegate = self
            self.present(picker, animated: true)
        }
        let buttons = UIStackView(arrangedSubviews: [keyboard, files])
        buttons.distribution = .fillEqually
        buttons.spacing = 12

        [status, pad, buttons, capture].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        hint.translatesAutoresizingMaskIntoConstraints = false
        pad.addSubview(hint)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            status.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12),
            status.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            status.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            pad.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 12),
            pad.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
            pad.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -12),
            buttons.topAnchor.constraint(equalTo: pad.bottomAnchor, constant: 12),
            buttons.leadingAnchor.constraint(equalTo: pad.leadingAnchor),
            buttons.trailingAnchor.constraint(equalTo: pad.trailingAnchor),
            buttons.heightAnchor.constraint(equalToConstant: 48),
            buttons.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12),
            hint.centerXAnchor.constraint(equalTo: pad.centerXAnchor),
            hint.centerYAnchor.constraint(equalTo: pad.centerYAnchor),
            capture.widthAnchor.constraint(equalToConstant: 1),
            capture.heightAnchor.constraint(equalToConstant: 1),
            capture.topAnchor.constraint(equalTo: view.topAnchor),
            capture.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        ])

        capture.onText = { [weak self] in self?.desktop.insertText($0) }
        capture.onKey = { [weak self] in self?.desktop.press($0) }

        let move = UIPanGestureRecognizer(target: self, action: #selector(movePointer(_:)))
        move.maximumNumberOfTouches = 1
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(scrollContent(_:)))
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(dragContent(_:)))
        hold.minimumPressDuration = 0.3
        [move, scroll, tap, hold].forEach(pad.addGestureRecognizer)

        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: DesktopSession.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: MouseInput.changed, object: nil)
        MouseInput.shared.start()
        refresh()
    }

    private func barButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.gray()
        config.title = title
        config.image = UIImage(systemName: symbol)
        config.imagePadding = 8
        return UIButton(configuration: config, primaryAction: UIAction { _ in action() })
    }

    @objc private func refresh() {
        let connected = DesktopSession.shared.isConnected
        let monitor = connected ? "Monitor conectado" : "Conectá el iPhone a un monitor por USB-C"
        switch MouseInput.shared.state {
        case .none: status.text = monitor
        case .detected: status.text = monitor + "\nMouse detectado: movelo para probarlo"
        case .active: status.text = monitor + "\nMouse funcionando"
        }
        pad.alpha = connected ? 1 : 0.4
        pad.isUserInteractionEnabled = connected
    }

    @objc private func movePointer(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: pad)
        gesture.setTranslation(.zero, in: pad)
        guard !MouseInput.shared.isInUse else { return }
        let velocity = gesture.velocity(in: pad)
        let speed = 1.2 + min(2.3, hypot(velocity.x, velocity.y) / 600)
        desktop.moveCursor(by: CGPoint(x: delta.x * speed, y: delta.y * speed))
    }

    @objc private func scrollContent(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: pad)
        gesture.setTranslation(.zero, in: pad)
        guard !MouseInput.shared.isInUse else { return }
        desktop.scroll(by: CGPoint(x: -delta.x * 2, y: -delta.y * 2))
    }

    @objc private func tapped() {
        guard !MouseInput.shared.isInUse else { return }
        desktop.click()
    }

    @objc private func dragContent(_ gesture: UILongPressGestureRecognizer) {
        let point = gesture.location(in: pad)
        switch gesture.state {
        case .began:
            guard !MouseInput.shared.isInUse else { return }
            isDragging = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            lastDrag = point
            desktop.pointerDown()
        case .changed:
            guard isDragging else { return }
            desktop.moveCursor(by: CGPoint(x: (point.x - lastDrag.x) * 1.6, y: (point.y - lastDrag.y) * 1.6))
            lastDrag = point
        case .ended, .cancelled, .failed:
            guard isDragging else { return }
            isDragging = false
            desktop.pointerUp()
        default: break
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        do {
            for url in urls { try FileStore.add(url) }
        } catch {
            let alert = UIAlertController(title: "No se pudo importar", message: error.localizedDescription,
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Aceptar", style: .default))
            controller.dismiss(animated: true) { [weak self] in self?.present(alert, animated: true) }
        }
    }
}
