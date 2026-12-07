import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/firebase/firebase_providers.dart';
import 'account_session_scope.dart';

final accountBoundFunctionsProvider = Provider<AccountBoundFunctions>((ref) {
  final owner = ref.watch(accountSessionScopeProvider);
  final scope = ref.read(accountSessionScopeProvider.notifier);
  return AccountBoundFunctions(
    ref.watch(cloudFunctionsProvider),
    owner.uid,
    () => ref.mounted && scope.isCurrent(owner),
  );
});

/// Keeps the account checked by the UI attached to the callable payload until
/// the server can compare it with the UID on the SDK's actual request token.
class AccountBoundFunctions {
  AccountBoundFunctions(this._functions, this._uid, this._isCurrent);

  final FirebaseFunctions _functions;
  final String? _uid;
  final bool Function() _isCurrent;

  Future<HttpsCallableResult<T>> call<T>(
    String name, [
    Map<String, Object?> data = const {},
  ]) async {
    if (_uid == null || !_isCurrent()) {
      throw FirebaseFunctionsException(
        code: 'unauthenticated',
        message: 'ログイン状態が変わりました。現在のアカウントをご確認ください。',
      );
    }
    return _functions.httpsCallable(name).call<T>({
      ...data,
      'expectedUid': _uid,
    });
  }
}
