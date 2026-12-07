import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/providers/account_session_scope.dart';

/// Keep this check with the operation that started in this provider lifecycle.
/// On rebuild, older operations retain the previous ref and sign-in identity.
bool Function() watchDraftSession(Ref ref, {bool requireUser = true}) {
  return guardDraftSession(
    ref,
    ref.watch(accountSessionScopeProvider),
    requireUser: requireUser,
  );
}

bool Function() guardDraftSession(
  Ref ref,
  AccountSessionIdentity identity, {
  bool requireUser = true,
}) {
  return () =>
      (!requireUser || identity.uid != null) &&
      ref.mounted &&
      ref.read(accountSessionScopeProvider.notifier).isCurrent(identity);
}

/// Guard a delayed dialog result or navigation that belongs to the caller.
bool Function() captureDraftAction(WidgetRef ref) {
  final identity = ref.read(accountSessionScopeProvider);
  return () =>
      ref.context.mounted &&
      ref.read(accountSessionScopeProvider.notifier).isCurrent(identity);
}
