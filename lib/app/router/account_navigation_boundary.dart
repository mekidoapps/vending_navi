import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/application/providers/account_session_scope.dart';
import 'app_route.dart';

/// Discards dialogs and private editors when their signed-in owner leaves.
class AccountNavigationBoundary extends ConsumerWidget {
  const AccountNavigationBoundary({
    super.key,
    required this.router,
    required this.child,
  });

  final GoRouter router;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(accountSessionScopeProvider, (previous, next) {
      if (previous?.uid == null || identical(previous, next)) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final delegate = router.routerDelegate;
        final navigator = delegate.navigatorKey.currentState;
        if (navigator == null || delegate.currentConfiguration.isEmpty) return;
        navigator.popUntil((route) => route.settings is Page || route.isFirst);
        // A confirmation can also be below a public page in the back stack.
        final hasDraft = delegate.currentConfiguration.matches.any((match) {
          final route = match.route;
          if (route is! GoRoute) return false;
          return route.path.startsWith('/v2/register/') ||
              route.path.startsWith('/v2/machines/:machineId/update');
        });
        if (hasDraft) router.goNamed(AppRoute.v2Foundation.name);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
    return child;
  }
}
