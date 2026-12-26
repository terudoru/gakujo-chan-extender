import Cocoa
import FlutterMacOS
import Sparkle

final class MacosUpdateBridge {
  // Keep the controller alive for the duration of Sparkle's update session.
  private var updaterController: SPUStandardUpdaterController?

  func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(
      name: "net.yoshida.morebettergakujo/app_update",
      binaryMessenger: messenger
    ).setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "available":
        result(self?.isAvailable == true)
      case "start":
        result(self?.startUpdate() == true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private var isAvailable: Bool {
    let bundle = Bundle.main
    let bundleURL = bundle.bundleURL.resolvingSymlinksInPath()
    guard let key = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
          Data(base64Encoded: key)?.count == 32,
          !bundleURL.path.contains("/AppTranslocation/"),
          let volume = try? bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]) else {
      return false
    }
    return volume.volumeIsReadOnly == false
  }

  private func startUpdate() -> Bool {
    guard isAvailable else { return false }
    let controller = updaterController ?? SPUStandardUpdaterController(
      startingUpdater: true,
      updaterDelegate: nil,
      userDriverDelegate: nil
    )
    updaterController = controller
    guard controller.updater.canCheckForUpdates else { return false }
    // Sparkle's Apple quit event goes through FlutterAppDelegate and can be canceled.
    controller.checkForUpdates(nil)
    return true
  }
}
