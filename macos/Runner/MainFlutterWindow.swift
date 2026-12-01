import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var lastMouseDownEvent: NSEvent?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Small enough for a side-by-side layout, large enough for the
    // single-pane layout to stay usable. Remember size/position across launches.
    self.minSize = NSSize(width: 420, height: 460)
    self.setFrameAutosaveName("ProtonifyMainWindow")

    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.styleMask.insert(.fullSizeContentView)

    WindowApiSetup.setUp(
      binaryMessenger: flutterViewController.engine.binaryMessenger,
      api: self
    )

    super.awakeFromNib()

    // Once the run loop is up, restore menu bar mode if it was left on.
    DispatchQueue.main.async {
      (NSApp.delegate as? AppDelegate)?.restoreMenuBarMode()
    }
  }

  /// True while AppKit is processing a multi-click. The content view extends
  /// under the transparent titlebar, so AppKit would otherwise zoom/minimise
  /// the window when e.g. double-clicking a word in the search field.
  private var handlingMultiClick = false
  private var allowTitlebarAction = false

  private var suppressTitlebarAction: Bool { handlingMultiClick && !allowTitlebarAction }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown {
      lastMouseDownEvent = event
    }
    let multiClick =
      (event.type == .leftMouseDown || event.type == .leftMouseUp) && event.clickCount >= 2
    if multiClick { handlingMultiClick = true }
    super.sendEvent(event)
    if multiClick { handlingMultiClick = false }
  }

  /// ⌘W closes the window, same as the red button: in menu bar mode the app
  /// keeps running behind its status item. Handled here because there is no
  /// main menu (and so no Close item) while the app is in menu bar mode.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
      .subtracting([.capsLock, .numericPad, .function])
    if event.type == .keyDown, mods == .command,
       event.charactersIgnoringModifiers?.lowercased() == "w" {
      close()
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func performZoom(_ sender: Any?) {
    if suppressTitlebarAction { return }
    super.performZoom(sender)
  }

  override func zoom(_ sender: Any?) {
    if suppressTitlebarAction { return }
    super.zoom(sender)
  }

  override func performMiniaturize(_ sender: Any?) {
    if suppressTitlebarAction { return }
    super.performMiniaturize(sender)
  }

  override func miniaturize(_ sender: Any?) {
    if suppressTitlebarAction { return }
    super.miniaturize(sender)
  }
}

extension MainFlutterWindow: WindowApi {
  func startDrag() throws {
    guard let event = lastMouseDownEvent else { return }
    performDrag(with: event)
  }

  func titlebarDoubleClick() throws {
    allowTitlebarAction = true
    defer { allowTitlebarAction = false }
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
    case "None": break
    case "Minimize": performMiniaturize(nil)
    default: performZoom(nil)
    }
  }

  func setMenuBarMode(enabled: Bool) throws {
    guard let appDelegate = NSApp.delegate as? AppDelegate else { return }
    appDelegate.applyMenuBarMode(enabled: enabled)
  }

  func getAppVersion() throws -> String {
    return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  }

  func getMenuBarMode() throws -> Bool {
    guard let appDelegate = NSApp.delegate as? AppDelegate else { return false }
    return appDelegate.isMenuBarMode
  }
}
