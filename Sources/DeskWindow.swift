import UIKit

enum DeskKey: String {
    case enter = "Enter", backspace = "Backspace", tab = "Tab", escape = "Escape"
    case left = "ArrowLeft", right = "ArrowRight", up = "ArrowUp", down = "ArrowDown"
}

/// Contenido de una ventana. El monitor no recibe toques: todo llega por estos métodos.
@MainActor
protocol DeskContent: UIView {
    var title: String { get }
    var onTitleChange: ((String) -> Void)? { get set }
    func pointerDown(at point: CGPoint)
    func pointerMoved(to point: CGPoint, dragging: Bool)
    func pointerUp(at point: CGPoint)
    func scroll(by delta: CGPoint, at point: CGPoint)
    func insertText(_ text: String)
    func press(_ key: DeskKey)
}

extension UIView {
    /// Activa el control que está bajo el punto, como si lo hubieran tocado.
    @discardableResult
    func activateControl(at point: CGPoint) -> Bool {
        var view = hitTest(point, with: nil)
        while let current = view {
            if let control = current as? UIControl {
                if control.isEnabled { control.sendActions(for: .touchUpInside) }
                return true
            }
            if current === self { break }
            view = current.superview
        }
        return false
    }
}

@MainActor
func symbolButton(_ symbol: String, size: CGFloat = 15, color: UIColor = .label,
                  action: @escaping () -> Void) -> UIButton {
    let button = UIButton(type: .custom)
    let config = UIImage.SymbolConfiguration(pointSize: size, weight: .medium)
    button.setImage(UIImage(systemName: symbol, withConfiguration: config), for: .normal)
    button.tintColor = color
    button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    return button
}

final class DeskWindow: UIView {
    static let barHeight: CGFloat = 36
    static let minimum = CGSize(width: 360, height: 240)

    let content: DeskContent
    var onClose: (() -> Void)?
    var onMinimize: (() -> Void)?
    var onZoom: (() -> Void)?
    var restoreFrame: CGRect?

    private let clip = UIView()
    private let bar = UIView()
    private let titleLabel = UILabel()
    private var buttons: [UIButton] = []

    var isFocused = false {
        didSet {
            bar.backgroundColor = isFocused ? .secondarySystemBackground : .systemGray4
            titleLabel.textColor = isFocused ? .label : .secondaryLabel
            layer.shadowOpacity = isFocused ? 0.45 : 0.2
        }
    }

    init(content: DeskContent, frame: CGRect) {
        self.content = content
        super.init(frame: frame)
        layer.shadowRadius = 18
        layer.shadowOffset = CGSize(width: 0, height: 8)
        clip.layer.cornerRadius = 12
        clip.clipsToBounds = true
        clip.backgroundColor = .systemBackground
        addSubview(clip)
        clip.addSubview(content)
        clip.addSubview(bar)

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.text = content.title
        bar.addSubview(titleLabel)
        buttons = [
            symbolButton("xmark.circle.fill", color: .systemRed) { [weak self] in self?.onClose?() },
            symbolButton("minus.circle.fill", color: .systemYellow) { [weak self] in self?.onMinimize?() },
            symbolButton("plus.circle.fill", color: .systemGreen) { [weak self] in self?.onZoom?() },
        ]
        buttons.forEach(bar.addSubview)
        content.onTitleChange = { [weak self] in self?.titleLabel.text = $0 }
        isFocused = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    override func layoutSubviews() {
        super.layoutSubviews()
        clip.frame = bounds
        bar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.barHeight)
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: 6 + CGFloat(index) * 28, y: 4, width: 28, height: 28)
        }
        titleLabel.frame = CGRect(x: 100, y: 0, width: max(0, bounds.width - 200), height: Self.barHeight)
        content.frame = CGRect(x: 0, y: Self.barHeight, width: bounds.width,
                               height: max(0, bounds.height - Self.barHeight))
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 12).cgPath
    }

    enum Zone { case bar, resize, content }

    func zone(at point: CGPoint) -> Zone {
        if point.y < Self.barHeight { return .bar }
        if point.x > bounds.width - 20 && point.y > bounds.height - 20 { return .resize }
        return .content
    }

    func pressBar(at point: CGPoint) -> Bool {
        bar.activateControl(at: point)
    }
}
