import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private weak var protectedScene: UIWindowScene?
  private var workspaceShield: UIView?

  func armWorkspaceCapture() -> Bool {
    guard let window, let scene = window.windowScene else { return false }
    if protectedScene !== scene {
      removePrivacyObservers()
      protectedScene = scene
      let center = NotificationCenter.default
      center.addObserver(self, selector: #selector(coverPrivateWorkspace(_:)),
                         name: UIScene.willDeactivateNotification, object: scene)
      center.addObserver(self, selector: #selector(coverPrivateWorkspace(_:)),
                         name: UIScene.didEnterBackgroundNotification, object: scene)
    }
    if scene.activationState != .foregroundActive {
      installWorkspaceShield(in: window)
    }
    return true
  }

  func revealWorkspaceForeground() -> Bool {
    guard let scene = protectedScene,
          scene.activationState == .foregroundActive,
          window?.windowScene === scene else { return false }
    removeWorkspaceShield()
    return true
  }

  func disarmWorkspaceCapture() -> Bool {
    guard let scene = window?.windowScene,
          scene.activationState == .foregroundActive else { return false }
    removePrivacyObservers()
    protectedScene = nil
    removeWorkspaceShield()
    return true
  }

  @objc private func coverPrivateWorkspace(_ notification: Notification) {
    // Scene notifications arrive on UIKit's main thread. Replace the visible
    // surface synchronously; do not wait for Flutter or animate this change.
    guard let scene = protectedScene,
          let eventScene = notification.object as? UIWindowScene,
          eventScene === scene,
          let window, window.windowScene === scene else { return }
    installWorkspaceShield(in: window)
  }

  private func installWorkspaceShield(in window: UIWindow) {
    let cover = workspaceShield ?? UIView(frame: window.bounds)
    cover.frame = window.bounds
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    cover.backgroundColor = .black
    cover.isUserInteractionEnabled = true
    cover.isAccessibilityElement = true
    cover.accessibilityLabel = "Workspace hidden"
    cover.accessibilityViewIsModal = true
    if cover.superview !== window {
      cover.removeFromSuperview()
      window.addSubview(cover)
    }
    window.bringSubviewToFront(cover)
    workspaceShield = cover
  }

  private func removeWorkspaceShield() {
    workspaceShield?.removeFromSuperview()
    workspaceShield = nil
  }

  private func removePrivacyObservers() {
    let center = NotificationCenter.default
    center.removeObserver(self, name: UIScene.willDeactivateNotification, object: nil)
    center.removeObserver(self, name: UIScene.didEnterBackgroundNotification, object: nil)
  }
}
