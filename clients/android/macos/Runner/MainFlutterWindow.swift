import Cocoa
import FlutterMacOS

/// The tablet's deck on the Mac: one black window over the whole screen,
/// which goes full screen (its own Space) once it is up (AppDelegate).
/// Esc leaves full screen, ⌘Q quits.
class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    flutterViewController.backgroundColor = .black
    self.contentViewController = flutterViewController
    self.backgroundColor = .black
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.collectionBehavior.insert(.fullScreenPrimary)
    if let screen = NSScreen.main {
      self.setFrame(screen.visibleFrame, display: true)
    }
    RegisterGeneratedPlugins(registry: flutterViewController)
    super.awakeFromNib()
  }

  /// Full screen, once the window is on screen (asking earlier is ignored).
  func goFullScreen() {
    if !styleMask.contains(.fullScreen) { toggleFullScreen(nil) }
  }
}
