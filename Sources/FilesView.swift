import UIKit

enum FileStore {
    static let changed = Notification.Name("FileStoreChanged")
    static var folder: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    static func list() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        return urls
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Copia el archivo sin pisar otro con el mismo nombre.
    static func add(_ source: URL) throws {
        let name = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension.isEmpty ? "" : "." + source.pathExtension
        var target = folder.appendingPathComponent(name + ext)
        var number = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("\(name) \(number)\(ext)")
            number += 1
        }
        try FileManager.default.copyItem(at: source, to: target)
        NotificationCenter.default.post(name: changed, object: nil)
    }
}

final class FilesView: UIView, DeskContent {
    let title = "Archivos"
    var onTitleChange: ((String) -> Void)?
    private let scrollView = UIScrollView()
    private let emptyLabel = UILabel()
    private var rows: [UIButton] = []

    init() {
        super.init(frame: .zero)
        addSubview(scrollView)
        emptyLabel.text = "Todavía no hay archivos.\nUsá el botón Importar en el iPhone para agregar uno."
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.textColor = .secondaryLabel
        addSubview(emptyLabel)
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: FileStore.changed, object: nil)
        reload()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    @objc private func reload() {
        rows.forEach { $0.removeFromSuperview() }
        rows = FileStore.list().map { url in
            var config = UIButton.Configuration.plain()
            config.title = url.lastPathComponent
            config.image = UIImage(systemName: "doc")
            config.imagePadding = 10
            config.titleLineBreakMode = .byTruncatingMiddle
            config.baseForegroundColor = .label
            let row = UIButton(configuration: config)
            row.contentHorizontalAlignment = .leading
            row.addAction(UIAction { _ in
                DesktopSession.shared.desktop.open(BrowserView(file: url))
            }, for: .touchUpInside)
            scrollView.addSubview(row)
            return row
        }
        emptyLabel.isHidden = !rows.isEmpty
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        emptyLabel.frame = bounds.insetBy(dx: 24, dy: 24)
        for (index, row) in rows.enumerated() {
            row.frame = CGRect(x: 8, y: 8 + CGFloat(index) * 42, width: max(0, bounds.width - 16), height: 40)
        }
        scrollView.contentSize = CGSize(width: bounds.width, height: CGFloat(rows.count) * 42 + 16)
    }

    func pointerDown(at point: CGPoint) {
        scrollView.activateControl(at: convert(point, to: scrollView))
    }

    func scroll(by delta: CGPoint, at point: CGPoint) {
        let limit = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        scrollView.contentOffset.y = min(max(0, scrollView.contentOffset.y + delta.y), limit)
    }

    func pointerMoved(to point: CGPoint, dragging: Bool) {}
    func pointerUp(at point: CGPoint) {}
    func insertText(_ text: String) {}
    func press(_ key: DeskKey) {}
}
