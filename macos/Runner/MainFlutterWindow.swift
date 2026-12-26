import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  let nativeBridges = MacosNativeBridges()

  override func awakeFromNib() {
    // Must run before the WebView plugin assigns its first UI delegate.
    MacosWebViewFileUploadSupport.install()
    MacosWebViewMouseNavigation.install()

    let flutterViewController = FlutterViewController()
    // Register before loading the Flutter view or plugins: Dart startup can
    // initialize window materials and replace contentViewController.
    nativeBridges.register(controller: flutterViewController, mainWindow: self)
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    // Small enough to tile beside other windows on a MacBook display.
    self.minSize = NSSize(width: 480, height: 360)
    self.setFrame(windowFrame, display: true)
    self.setFrameAutosaveName("MainWindow")

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
