import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/app/router/account_navigation_boundary.dart';
import 'package:vending_app/app/router/app_route.dart';
import 'package:vending_app/app/router/app_router.dart';
import 'package:vending_app/app/router/entry_mode.dart';
import 'package:vending_app/features/auth/application/providers/auth_providers.dart';

import '../../support/session_test_auth.dart';

void main() {
  for (final nextUid in <String?>[null, 'account-b']) {
    testWidgets(
      'switch from account A to $nextUid closes the private draft and dialog',
      (tester) async {
        final auth = SessionTestAuth('a');
        addTearDown(auth.close);
        final router = createAppRouter(
          entryMode: AppEntryMode.v2,
          v2Builder: (_) => const Scaffold(body: Text('map')),
          registrationPositionBuilder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) =>
                    const AlertDialog(content: Text('private A photo')),
              ),
              child: const Text('edit A draft'),
            ),
          ),
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [authRepositoryProvider.overrideWithValue(auth)],
            child: MaterialApp.router(
              routerConfig: router,
              builder: (_, child) =>
                  AccountNavigationBoundary(router: router, child: child!),
            ),
          ),
        );
        await tester.pumpAndSettle();
        router.pushNamed(AppRoute.v2RegistrationPosition.name);
        await tester.pumpAndSettle();
        await tester.tap(find.text('edit A draft'));
        await tester.pumpAndSettle();
        expect(find.text('private A photo'), findsOneWidget);
        if (nextUid == 'account-b') {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
        }
        auth.switchTo(nextUid);
        if (nextUid == 'account-b') {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
        await tester.pumpAndSettle();
        expect(find.text('map'), findsOneWidget);
        expect(find.text('private A photo'), findsNothing);
        expect(find.text('edit A draft'), findsNothing);
        expect(router.canPop(), isFalse);
      },
    );
  }
}
