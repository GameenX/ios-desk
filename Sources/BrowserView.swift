import UIKit
import WebKit

/// Barra de direcciones propia: un UITextField normal necesita foco, y el monitor no lo recibe.
final class AddressField: UILabel {
    var isEditing = false { didSet { refresh() } }
    private(set) var value = ""
    private var replaceAll = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        font = .systemFont(ofSize: 14)
        backgroundColor = .tertiarySystemFill
        layer.cornerRadius = 8
        clipsToBounds = true
        lineBreakMode = .byTruncatingHead
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.insetBy(dx: 10, dy: 0)) }

    func show(_ text: String) {
        guard !isEditing else { return }
        value = text
        refresh()
    }

    func beginEditing() {
        replaceAll = true
        isEditing = true
    }

    func insert(_ text: String) {
        value = replaceAll ? text : value + text
        replaceAll = false
        refresh()
    }

    func deleteBackward() {
        if replaceAll { value = "" } else { value = String(value.dropLast()) }
        replaceAll = false
        refresh()
    }

    private func refresh() {
        layer.borderWidth = isEditing ? 2 : 0
        layer.borderColor = UIColor.systemBlue.cgColor
        if value.isEmpty && !isEditing {
            text = "Buscar o escribir una dirección"
            textColor = .secondaryLabel
        } else {
            text = isEditing && !replaceAll ? value + "|" : value
            textColor = isEditing && replaceAll ? .systemBlue : .label
        }
    }
}

final class BrowserView: UIView, DeskContent, WKNavigationDelegate, WKUIDelegate {
    private static let barHeight: CGFloat = 44
    private static let world = WKContentWorld.world(name: "ios-desk")
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private static let bridge: String = {
        guard let url = Bundle.main.url(forResource: "web-bridge", withExtension: "js"),
              let code = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return code
    }()

    var onTitleChange: ((String) -> Void)?
    var title: String {
        guard let title = webView.title, !title.isEmpty else { return "Navegador" }
        return title
    }

    private let webView: WKWebView
    private let toolbar = UIView()
    private let address = AddressField()
    private var buttons: [UIButton] = []
    private var observers: [NSKeyValueObservation] = []
    private var pendingMove: (CGPoint, Bool)?
    private var isSendingMove = false
    private var pressedInPage = false

    convenience init() {
        self.init(configuration: BrowserView.makeConfiguration())
        webView.load(URLRequest(url: URL(string: "https://duckduckgo.com/")!))
    }

    convenience init(file: URL) {
        self.init(configuration: BrowserView.makeConfiguration())
        webView.loadFileURL(file, allowingReadAccessTo: file)
    }

    private init(configuration: WKWebViewConfiguration) {
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(frame: .zero)
        webView.customUserAgent = Self.userAgent
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        addSubview(webView)

        toolbar.backgroundColor = .secondarySystemBackground
        addSubview(toolbar)
        toolbar.addSubview(address)
        buttons = [
            symbolButton("chevron.left") { [weak self] in _ = self?.webView.goBack() },
            symbolButton("chevron.right") { [weak self] in _ = self?.webView.goForward() },
            symbolButton("arrow.clockwise") { [weak self] in _ = self?.webView.reload() },
        ]
        buttons.forEach(toolbar.addSubview)

        observers = [
            webView.observe(\.title) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.onTitleChange?(self.title)
                }
            },
            webView.observe(\.url) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, let url = self.webView.url else { return }
                    self.address.show(url.isFileURL ? url.lastPathComponent : url.absoluteString)
                }
            },
        ]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    private static func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.userContentController.addUserScript(
            WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world))
        return configuration
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        toolbar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.barHeight)
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: 8 + CGFloat(index) * 36, y: 4, width: 36, height: 36)
        }
        address.frame = CGRect(x: 124, y: 7, width: max(0, bounds.width - 136), height: 30)
        webView.frame = CGRect(x: 0, y: Self.barHeight, width: bounds.width,
                               height: max(0, bounds.height - Self.barHeight))
    }

    // MARK: Puente con la página

    private func send(_ code: String, _ arguments: [String: Any] = [:], done: (() -> Void)? = nil) {
        webView.callAsyncJavaScript(code, arguments: arguments, in: nil, in: Self.world) { _ in done?() }
    }

    /// Posición como fracción del área visible: así sigue bien aunque la página esté escalada.
    private func fraction(_ point: CGPoint) -> [String: Any] {
        ["x": Double(point.x / max(1, webView.bounds.width)),
         "y": Double((point.y - Self.barHeight) / max(1, webView.bounds.height))]
    }

    func pointerDown(at point: CGPoint) {
        if point.y < Self.barHeight {
            if address.frame.contains(point) {
                address.beginEditing()
            } else {
                toolbar.activateControl(at: point)
            }
            return
        }
        stopEditing()
        pressedInPage = true
        send("__desk.down(x, y)", fraction(point))
    }

    func pointerMoved(to point: CGPoint, dragging: Bool) {
        guard point.y >= Self.barHeight || pressedInPage else { return }
        pendingMove = (point, pressedInPage)
        flushMove()
    }

    private func flushMove() {
        guard !isSendingMove, let (point, pressed) = pendingMove else { return }
        pendingMove = nil
        isSendingMove = true
        var arguments = fraction(point)
        arguments["pressed"] = pressed
        send("__desk.move(x, y, pressed)", arguments) { [weak self] in
            self?.isSendingMove = false
            self?.flushMove()
        }
    }

    func pointerUp(at point: CGPoint) {
        guard pressedInPage else { return }
        pressedInPage = false
        send("__desk.up(x, y)", fraction(point))
    }

    func scroll(by delta: CGPoint, at point: CGPoint) {
        var arguments = fraction(point)
        arguments["dx"] = Double(delta.x)
        arguments["dy"] = Double(delta.y)
        send("__desk.scroll(x, y, dx, dy)", arguments)
    }

    func insertText(_ text: String) {
        if address.isEditing {
            address.insert(text)
        } else {
            send("__desk.text(t)", ["t": text])
        }
    }

    func press(_ key: DeskKey) {
        guard address.isEditing else {
            send("__desk.key(k)", ["k": key.rawValue])
            return
        }
        switch key {
        case .backspace: address.deleteBackward()
        case .escape: stopEditing()
        case .enter:
            let query = address.value
            stopEditing()
            navigate(to: query)
        default: break
        }
    }

    private func stopEditing() {
        guard address.isEditing else { return }
        address.isEditing = false
        address.show(webView.url?.absoluteString ?? "")
    }

    private func navigate(to input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://"), let url = URL(string: text) {
            webView.load(URLRequest(url: url))
        } else if !text.contains(" "), text.contains("."), let url = URL(string: "https://" + text) {
            webView.load(URLRequest(url: url))
        } else {
            var search = URLComponents(string: "https://duckduckgo.com/")!
            search.queryItems = [URLQueryItem(name: "q", value: text)]
            if let url = search.url { webView.load(URLRequest(url: url)) }
        }
    }

    // MARK: WebKit

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let popup = BrowserView(configuration: configuration)
        DesktopSession.shared.desktop.open(popup)
        return popup.webView
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        onTitleChange?("No se pudo abrir: \(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}
