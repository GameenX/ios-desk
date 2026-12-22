import UIKit

final class NotesView: UIView, DeskContent {
    private static let key = "notes"
    let title = "Notas"
    var onTitleChange: ((String) -> Void)?

    private let textView = UITextView()
    private let caret = UIView()

    init() {
        super.init(frame: .zero)
        textView.font = .systemFont(ofSize: 17)
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 14, bottom: 16, right: 14)
        textView.text = UserDefaults.standard.string(forKey: Self.key) ?? ""
        textView.selectedRange = NSRange(location: (textView.text as NSString).length, length: 0)
        addSubview(textView)
        caret.backgroundColor = .systemBlue
        textView.addSubview(caret)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    override func layoutSubviews() {
        super.layoutSubviews()
        textView.frame = bounds
        updateCaret()
    }

    private func updateCaret() {
        guard bounds.width > 40,
              let position = textView.position(from: textView.beginningOfDocument,
                                               offset: textView.selectedRange.location) else { return }
        var rect = textView.caretRect(for: position)
        guard rect.origin.x.isFinite, rect.origin.y.isFinite else { return }
        rect.size.width = 2
        caret.frame = rect
    }

    private func replace(_ range: NSRange, with text: String) {
        textView.text = (textView.text as NSString).replacingCharacters(in: range, with: text)
        textView.selectedRange = NSRange(location: range.location + (text as NSString).length, length: 0)
        UserDefaults.standard.set(textView.text, forKey: Self.key)
        textView.scrollRangeToVisible(textView.selectedRange)
        updateCaret()
    }

    func pointerDown(at point: CGPoint) {
        guard let position = textView.closestPosition(to: convert(point, to: textView)) else { return }
        let offset = textView.offset(from: textView.beginningOfDocument, to: position)
        textView.selectedRange = NSRange(location: offset, length: 0)
        updateCaret()
    }

    func pointerMoved(to point: CGPoint, dragging: Bool) {}
    func pointerUp(at point: CGPoint) {}

    func scroll(by delta: CGPoint, at point: CGPoint) {
        let limit = max(0, textView.contentSize.height - textView.bounds.height)
        textView.contentOffset.y = min(max(0, textView.contentOffset.y + delta.y), limit)
    }

    func insertText(_ text: String) { replace(textView.selectedRange, with: text) }

    func press(_ key: DeskKey) {
        let text = textView.text as NSString
        let location = textView.selectedRange.location
        switch key {
        case .enter: insertText("\n")
        case .tab: insertText("\t")
        case .backspace:
            guard location > 0 else { return }
            replace(text.rangeOfComposedCharacterSequence(at: location - 1), with: "")
        case .left:
            guard location > 0 else { return }
            moveCaret(to: text.rangeOfComposedCharacterSequence(at: location - 1).location)
        case .right:
            guard location < text.length else { return }
            moveCaret(to: NSMaxRange(text.rangeOfComposedCharacterSequence(at: location)))
        case .up, .down:
            let y = key == .up ? caret.frame.minY - 6 : caret.frame.maxY + 6
            guard let position = textView.closestPosition(to: CGPoint(x: caret.frame.midX, y: y)) else { return }
            moveCaret(to: textView.offset(from: textView.beginningOfDocument, to: position))
        case .escape: break
        }
    }

    private func moveCaret(to location: Int) {
        textView.selectedRange = NSRange(location: location, length: 0)
        textView.scrollRangeToVisible(textView.selectedRange)
        updateCaret()
    }
}
