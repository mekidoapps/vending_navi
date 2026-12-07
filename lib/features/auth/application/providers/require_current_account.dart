import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account_session_scope.dart';

/// Binds a private data source to the session that created it. Recheck this
/// guard in each transaction attempt and after reads that precede a write.
final requireCurrentAccountProvider = Provider<void Function(String)>((ref) {
  final owner = ref.watch(accountSessionScopeProvider);
  final sessions = ref.watch(accountSessionScopeProvider.notifier);
  return (String uid) {
    if (!ref.mounted || owner.uid != uid || !sessions.isCurrent(owner)) {
      throw StateError('Account session changed');
    }
  };
});
