import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The confirmed marker is written only after a successful server response.
/// A pending marker survives a crash between request and response. On restart
/// it requires fresh sign-in, without claiming that the account was deleted.
final class ConfirmedDeletedAccounts extends ChangeNotifier {
  ConfirmedDeletedAccounts([this._preferences])
    : _restoredPending = {
        for (final key in _preferences?.getKeys() ?? <String>{})
          if (key.startsWith(_pendingPrefix))
            key.substring(_pendingPrefix.length),
      };

  static const _pendingPrefix = 'v2.accountDeletion.pending.';
  static const _confirmedPrefix = 'v2.accountDeletion.confirmed.';
  final SharedPreferences? _preferences;
  final Set<String> _confirmed = {};
  final Set<String> _restoredPending;

  bool contains(String? uid) =>
      uid != null &&
      (_restoredPending.contains(uid) ||
          _confirmed.contains(uid) ||
          _preferences?.getBool('$_confirmedPrefix$uid') == true);

  Future<bool> prepare(String uid) async {
    try {
      return await _preferences?.setBool('$_pendingPrefix$uid', true) ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearPending(String uid) async {
    // Removing a pending marker never removes a confirmed marker.
    _restoredPending.remove(uid);
    try {
      await _preferences?.remove('$_pendingPrefix$uid');
    } catch (_) {
      // A surviving marker only requires a fresh sign-in on the next launch.
    }
  }

  /// authStateChanges delivers its first event after Firebase restores the
  /// previous session. Pending credentials that are no longer present cannot
  /// be used by this client. Future fresh sign-in with that UID is allowed.
  void reflectNativeSession(String? uid) {
    for (final other in _restoredPending.where((id) => id != uid).toList()) {
      clearPending(other);
    }
  }

  /// Called only after Firebase accepts new credentials, never for a cached
  /// auth-state event. This can resolve uncertainty, not a confirmed deletion.
  Future<bool> acceptVerifiedSignIn(String uid) async {
    if (_restoredPending.contains(uid)) {
      await clearPending(uid);
      notifyListeners();
    }
    return !contains(uid);
  }

  Future<bool> record(String uid) async {
    if (_confirmed.add(uid)) notifyListeners();
    try {
      final saved = await _preferences?.setBool('$_confirmedPrefix$uid', true);
      if (saved == false) return false;
      await clearPending(uid);
      return true;
    } catch (_) {
      // The pending marker remains on disk. Keep isolating this UID in memory.
      return false;
    }
  }
}
