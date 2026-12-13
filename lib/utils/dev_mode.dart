import 'package:flutter/foundation.dart';

/// Session-only Developer Mode controller.
///
/// Starts `false` on every app start (both release and debug) and is never
/// persisted to disk or Firestore. Toggled strictly by the user via the
/// "Developer mode" switch in Settings.
class DevMode {
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static bool get isEnabled => enabled.value;

  static void setEnabled(bool value) {
    enabled.value = value;
  }

  static void toggle() => setEnabled(!enabled.value);

  @visibleForTesting
  static void resetForTest({bool enabledValue = false}) {
    enabled.value = enabledValue;
  }
}
