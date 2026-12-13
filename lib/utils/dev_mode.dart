import 'package:flutter/foundation.dart';

/// Session-only Developer Mode state.
///
/// Evaluates to `kDebugMode || unlockedAndOn`. In release builds, `enabled`
/// starts `false` and the toggle switch stays hidden in Settings until the
/// user taps the Settings version label 7 times; nothing is persisted across
/// restarts or written to other players' views.
class DevMode {
  static const int tapsToUnlock = 7;

  static final ValueNotifier<bool> unlocked = ValueNotifier<bool>(kDebugMode);
  static final ValueNotifier<bool> _unlockedAndOn = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(kDebugMode);

  static bool get isEnabled => enabled.value;
  static bool get isUnlocked => unlocked.value;

  static void _recompute() {
    enabled.value = kDebugMode || _unlockedAndOn.value;
  }

  /// Registers one tap on the version label. Returns `true` on the tap that
  /// transitions `unlocked` from `false` to `true`.
  static bool registerVersionTap(ValueNotifier<int> tapCount) {
    if (unlocked.value) return false;
    final int next = tapCount.value + 1;
    tapCount.value = next;
    if (next >= tapsToUnlock) {
      unlocked.value = true;
      return true;
    }
    return false;
  }

  /// Updates the session Developer Mode toggle.
  static void setEnabled(bool value) {
    if (!unlocked.value && !kDebugMode) return;
    _unlockedAndOn.value = value;
    if (kDebugMode) {
      // Allow interactive OFF/ON toggling inside debug builds and widget tests.
      enabled.value = value;
    } else {
      _recompute();
    }
  }

  static void toggle() => setEnabled(!enabled.value);

  @visibleForTesting
  static void resetForTest({
    bool unlockedValue = false,
    bool enabledValue = false,
  }) {
    unlocked.value = unlockedValue;
    _unlockedAndOn.value = enabledValue;
    enabled.value = enabledValue;
  }
}
