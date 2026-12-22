import WebKit
import XCTest
@testable import IOSDesk

/// Maneja el escritorio solo con cursor y teclado, igual que el trackpad del iPhone.
@MainActor
final class DesktopTests: XCTestCase {
    private var window: UIWindow!
    private var desktop: DesktopViewController!
    private let size = CGSize(width: 1280, height: 720)

    override func setUp() async throws {
        UserDefaults.standard.removeObject(forKey: "notes")
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        // La ventana del iPhone es más chica: se fija el tamaño de un monitor.
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        desktop = DesktopSession.shared.desktop
        window.rootViewController = desktop
        window.isHidden = false
        desktop.view.frame = window.bounds
        window.layoutIfNeeded()
        XCTAssertEqual(desktop.view.bounds.size, size)
    }

    override func tearDown() async throws {
        for window in windows { window.onClose?() }
        self.window.rootViewController = nil
        window.isHidden = true
    }

    // MARK: Ayudas

    private func all<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        root.subviews.flatMap { view in ((view as? T).map { [$0] } ?? []) + all(type, in: view) }
    }

    /// De atrás hacia adelante.
    private var windows: [DeskWindow] { all(DeskWindow.self, in: desktop.view) }

    private func moveTo(_ point: CGPoint) {
        desktop.moveCursor(by: CGPoint(x: -10_000, y: -10_000))
        desktop.moveCursor(by: point)
    }

    private func click(_ point: CGPoint) {
        moveTo(point)
        desktop.click()
    }

    private func clickDock(_ index: Int, of count: Int = 3) {
        let width = CGFloat(count) * 58 + 16
        click(CGPoint(x: (size.width - width) / 2 + 8 + (CGFloat(index) + 0.5) * (width - 16) / CGFloat(count),
                      y: size.height - 42))
    }

    private func point(_ x: CGFloat, _ y: CGFloat, in view: UIView) -> CGPoint {
        view.convert(CGPoint(x: x, y: y), to: desktop.view)
    }

    private func capture(_ name: String) {
        let image = UIGraphicsImageRenderer(bounds: desktop.view.bounds).image { _ in
            desktop.view.drawHierarchy(in: desktop.view.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func wait(_ what: String, seconds: Double = 60, until done: () async -> Bool) async {
        let limit = Date.now.addingTimeInterval(seconds)
        while Date.now < limit {
            if await done() { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("No ocurrió a tiempo: \(what)")
    }

    // MARK: Pruebas

    func testWindowsMoveResizeZoomMinimizeAndClose() throws {
        clickDock(2)
        XCTAssertEqual(windows.count, 1)
        let window = try XCTUnwrap(windows.first)
        XCTAssertTrue(window.content is FilesView)
        // Las ventanas se abren en cascada: posición fija para no depender del orden de las pruebas.
        window.frame.origin = CGPoint(x: 100, y: 40)

        let start = window.frame
        moveTo(point(200, 18, in: window))
        desktop.pointerDown()
        desktop.moveCursor(by: CGPoint(x: 50, y: 40))
        desktop.pointerUp()
        XCTAssertEqual(window.frame.origin.x, start.origin.x + 50, accuracy: 0.5)
        XCTAssertEqual(window.frame.origin.y, start.origin.y + 40, accuracy: 0.5)

        moveTo(point(window.bounds.width - 5, window.bounds.height - 5, in: window))
        desktop.pointerDown()
        desktop.moveCursor(by: CGPoint(x: -60, y: -30))
        desktop.pointerUp()
        XCTAssertEqual(window.frame.width, start.width - 60, accuracy: 0.5)
        XCTAssertEqual(window.frame.height, start.height - 30, accuracy: 0.5)

        let before = window.frame
        window.layoutIfNeeded()
        click(point(76, 18, in: window))
        XCTAssertEqual(window.frame.width, size.width, accuracy: 0.5)
        window.layoutIfNeeded()
        click(point(76, 18, in: window))
        XCTAssertEqual(window.frame, before)

        window.layoutIfNeeded()
        click(point(48, 18, in: window))
        XCTAssertTrue(window.isHidden)
        clickDock(3, of: 4)
        XCTAssertFalse(window.isHidden)

        click(point(20, 18, in: window))
        XCTAssertTrue(windows.isEmpty)
    }

    func testMouseDragsClicksAndScrolls() throws {
        DesktopSession.shared.isConnected = true
        defer { DesktopSession.shared.isConnected = false }
        let mouse = MouseInput.shared
        clickDock(1)
        let window = try XCTUnwrap(windows.first)
        window.layoutIfNeeded()

        let start = window.frame
        moveTo(point(200, 18, in: window))
        mouse.pressed(true)
        XCTAssertTrue(mouse.isInUse)
        mouse.moved(x: 30, y: -30)
        mouse.pressed(false)
        XCTAssertGreaterThan(window.frame.minX, start.minX)
        XCTAssertGreaterThan(window.frame.minY, start.minY, "bajar el mouse debe bajar la ventana")
        let dropped = window.frame
        mouse.moved(x: 30, y: 30)
        XCTAssertEqual(window.frame, dropped, "al soltar el botón la ventana queda quieta")

        desktop.insertText(String(repeating: "línea\n", count: 100))
        window.content.layoutIfNeeded()
        let text = try XCTUnwrap(all(UITextView.self, in: window).first)
        text.contentOffset.y = 0
        moveTo(point(200, 200, in: window))
        mouse.scrolled(x: 2, y: 0)
        XCTAssertEqual(text.contentOffset.y, 80, accuracy: 0.5)
        mouse.scrolled(x: -1, y: 0)
        XCTAssertEqual(text.contentOffset.y, 40, accuracy: 0.5)

        moveTo(point(20, 18, in: window))
        mouse.pressed(true)
        mouse.pressed(false)
        XCTAssertTrue(windows.isEmpty)
    }

    func testNotesTypeAndSave() throws {
        clickDock(1)
        let notes = try XCTUnwrap(windows.first?.content as? NotesView)
        desktop.insertText("Hola 👍")
        desktop.press(.backspace)
        desktop.press(.enter)
        desktop.insertText("mundo")
        desktop.press(.left)
        desktop.insertText("X")
        let text = try XCTUnwrap(all(UITextView.self, in: notes).first)
        XCTAssertEqual(text.text, "Hola \nmundXo")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "notes"), "Hola \nmundXo")
        capture("notas")
    }

    func testImportedFileOpensInBrowserAndReceivesInput() async throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("prueba.html")
        try """
        <!doctype html><title>Prueba</title><body style="margin:0">
        <button style="position:fixed;left:0;top:0;width:50vw;height:50vh" onclick="document.title='clic'">Botón</button>
        <input id="i" style="position:fixed;left:50vw;top:0;width:50vw;height:50vh">
        """.write(to: source, atomically: true, encoding: .utf8)
        for url in FileStore.list() { try FileManager.default.removeItem(at: url) }
        try FileStore.add(source)
        try FileStore.add(source)
        XCTAssertEqual(FileStore.list().count, 2, "no debe pisar un archivo con el mismo nombre")

        clickDock(2)
        let files = try XCTUnwrap(windows.first)
        files.layoutIfNeeded()
        files.content.layoutIfNeeded()
        capture("archivos")
        click(point(60, DeskWindow.barHeight + 28, in: files))
        let browser = try XCTUnwrap(windows.last?.content as? BrowserView)
        let web = try XCTUnwrap(all(WKWebView.self, in: browser).first)
        await wait("carga del archivo") { web.title == "Prueba" && !web.isLoading }
        browser.layoutIfNeeded()

        click(point(web.bounds.width * 0.25, web.bounds.height * 0.25, in: web))
        await wait("clic en la página") { web.title == "clic" }
        click(point(web.bounds.width * 0.75, web.bounds.height * 0.25, in: web))
        desktop.insertText("a")
        desktop.insertText("ñ")
        await wait("texto en el campo") {
            (try? await web.evaluateJavaScript("document.getElementById('i').value")) as? String == "añ"
        }
        capture("navegador-archivo")
    }

    func testBrowserOpensTypedAddress() async throws {
        clickDock(0)
        let window = try XCTUnwrap(windows.first)
        let web = try XCTUnwrap(all(WKWebView.self, in: window).first)
        window.layoutIfNeeded()
        window.content.layoutIfNeeded()
        click(point(300, DeskWindow.barHeight + 22, in: window))
        desktop.insertText("example.com")
        desktop.press(.enter)
        let loaded = { web.url?.host == "example.com" && web.title == "Example Domain" }
        let limit = Date.now.addingTimeInterval(90)
        while !loaded(), Date.now < limit { try await Task.sleep(for: .milliseconds(200)) }
        if !loaded() {
            // Control: la misma página en un WKWebView sin nada de la app separa un error propio de uno de red.
            let plain = WKWebView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
            desktop.view.addSubview(plain)
            plain.load(URLRequest(url: URL(string: "https://example.com")!))
            try await Task.sleep(for: .seconds(30))
            let labels = all(UILabel.self, in: window).compactMap(\.text)
            let controlLoaded = plain.title == "Example Domain"
            plain.removeFromSuperview()
            XCTAssertEqual(web.url?.host, "example.com")
            // El simulador puede ser tan lento que la página termine de cargar durante el control.
            if loaded() { return capture("navegador-web") }
            if !controlLoaded { throw XCTSkip("WebKit no carga páginas de internet en este simulador") }
            XCTFail("""
                app: url=\(String(describing: web.url)) título=\(web.title ?? "nil") cargando=\(web.isLoading) \
                avance=\(web.estimatedProgress) textos=\(labels)
                """)
        }
        capture("navegador-web")
    }
}
