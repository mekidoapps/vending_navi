import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/features/auth/application/providers/account_session_scope.dart';
import 'package:vending_app/features/auth/application/providers/auth_providers.dart';

import '../../../../support/session_test_auth.dart';

void main() {
  test(
    'each continuous sign-in has its own identity, including rapid A/guest/A',
    () async {
      final auth = SessionTestAuth('a');
      final container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
      );
      addTearDown(auth.close);
      addTearDown(container.dispose);
      container.listen(accountSessionScopeProvider, (_, _) {});
      await container.read(authSessionChangesProvider.future);
      await Future<void>.delayed(Duration.zero);
      final scope = container.read(accountSessionScopeProvider.notifier);
      final original = container.read(accountSessionScopeProvider);

      auth.switchTo('a');
      await Future<void>.delayed(Duration.zero);
      expect(scope.isCurrent(original), isTrue);
      auth.switchTo(null);
      expect(scope.isCurrent(original), isFalse);
      auth.switchTo('a');
      await Future<void>.delayed(Duration.zero);
      expect(scope.isCurrent(original), isFalse);
      final newSession = container.read(accountSessionScopeProvider);
      expect(newSession.uid, 'a');
      expect(scope.isCurrent(newSession), isTrue);
      auth.switchTo('b');
      expect(scope.isCurrent(newSession), isFalse);
    },
  );
}
