import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let external = session.role == .windowExternalDisplayNonInteractive
        let config = UISceneConfiguration(name: external ? "External" : "Phone", sessionRole: session.role)
        config.delegateClass = external ? ExternalSceneDelegate.self : PhoneSceneDelegate.self
        return config
    }
}

/// Estado compartido entre la escena del iPhone y la del monitor.
@MainActor
final class DesktopSession {
    static let shared = DesktopSession()
    static let changed = Notification.Name("DesktopSessionChanged")

    /// Se conserva al desconectar el monitor, así las ventanas siguen abiertas al reconectarlo.
    let desktop = DesktopViewController()

    var isConnected = false {
        didSet {
            UIApplication.shared.isIdleTimerDisabled = isConnected
            NotificationCenter.default.post(name: Self.changed, object: nil)
        }
    }
}

final class PhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = TrackpadViewController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class ExternalSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = DesktopSession.shared.desktop
        window.isHidden = false
        self.window = window
        DesktopSession.shared.isConnected = true
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window?.rootViewController = nil
        window = nil
        DesktopSession.shared.isConnected = false
    }
}
