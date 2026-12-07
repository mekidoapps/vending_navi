import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/features/auth/domain/entities/auth_session.dart';
import 'package:vending_app/features/auth/domain/entities/auth_user.dart';
import 'package:vending_app/features/auth/domain/repositories/auth_repository.dart';

/// Auth for widget/controller fixtures that do not initialize a Firebase app.
class SessionTestAuth extends Fake implements AuthRepository {
  SessionTestAuth([String? uid = 'fixture-user'])
    : currentSession = _session(uid);

  final _changes = StreamController<AuthSession>.broadcast(sync: true);

  @override
  AuthSession currentSession;

  @override
  Stream<AuthSession> watchSession() async* {
    yield currentSession;
    yield* _changes.stream;
  }

  void switchTo(String? uid) {
    currentSession = _session(uid);
    _changes.add(currentSession);
  }

  Future<void> close() => _changes.close();

  static AuthSession _session(String? uid) => uid == null
      ? const GuestAuthSession()
      : AuthenticatedAuthSession(
          AuthUser(
            uid: uid,
            email: null,
            displayName: null,
            providerIds: const ['password'],
            emailVerified: false,
          ),
        );
}
