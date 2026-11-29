import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  // Window material plugins can replace contentViewController with a wrapper.
  private(set) var flutterViewController: FlutterViewController?

  override func awakeFromNib() {
    // Must run before the WebView plugin assigns its first UI delegate.
    MacosWebViewFileUploadSupport.install()
    MacosWebViewMouseNavigation.install()

    let flutterViewController = FlutterViewController()
    self.flutterViewController = flutterViewController
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.minSize = NSSize(width: 960, height: 600)
    self.setFrame(windowFrame, display: true)
    self.setFrameAutosaveName("MainWindow")

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
