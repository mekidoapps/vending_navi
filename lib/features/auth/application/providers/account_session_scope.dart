import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/auth_session.dart';
import 'auth_providers.dart';

/// An account's continuous sign-in period. Signing out and signing back in
/// with the same UID produces a different identity.
final class AccountSessionIdentity {
  const AccountSessionIdentity(this.uid);

  final String? uid;
}

final accountSessionScopeProvider =
    NotifierProvider<AccountSessionScope, AccountSessionIdentity>(
      AccountSessionScope.new,
    );

class AccountSessionScope extends Notifier<AccountSessionIdentity> {
  @override
  AccountSessionIdentity build() {
    final auth = ref.watch(authRepositoryProvider);
    ref.listen(authSessionChangesProvider, (_, next) {
      if (next case AsyncData<AuthSession>(:final value)) {
        final uid = value.userOrNull?.uid;
        if (state.uid != uid) state = AccountSessionIdentity(uid);
      } else if (next.hasError && state.uid != null) {
        state = const AccountSessionIdentity(null);
      }
    });
    return AccountSessionIdentity(auth.currentSession.userOrNull?.uid);
  }

  bool isCurrent(AccountSessionIdentity identity) {
    return identical(state, identity) &&
        ref.read(authRepositoryProvider).currentSession.userOrNull?.uid ==
            identity.uid;
  }
}
