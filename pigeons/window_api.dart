import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(PigeonOptions(
  dartOut: 'lib/generated/window_api.g.dart',
  swiftOut: 'macos/Runner/WindowApi.g.swift',
))
@HostApi()
abstract class WindowApi {
  void startDrag();
  /// Runs the user's system double-click-on-titlebar action (zoom/minimise).
  void titlebarDoubleClick();
  void setMenuBarMode(bool enabled);
  bool getMenuBarMode();
  /// The app's marketing version (CFBundleShortVersionString), e.g. "1.2.0".
  String getAppVersion();
}
