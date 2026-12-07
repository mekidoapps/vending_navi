import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vending_app/features/auth/data/confirmed_deleted_accounts.dart';
import 'package:vending_app/features/auth/data/dto/auth_user_dto.dart';
import 'package:vending_app/features/auth/data/repositories/google_auth_repository_impl.dart';
import 'package:vending_app/features/auth/data/sources/google_firebase_auth_client.dart';
import 'package:vending_app/features/auth/data/sources/google_sign_in_client.dart';
import 'package:vending_app/features/auth/domain/entities/google_sign_in_outcome.dart';

void main() {
  for (final confirmed in [false, true]) {
    test(
      'fresh google credentials can recover uncertainty but cannot reopen a confirmed deletion, confirmed=$confirmed',
      () async {
        SharedPreferences.setMockInitialValues({
          'v2.accountDeletion.pending.google_user': true,
          if (confirmed) 'v2.accountDeletion.confirmed.google_user': true,
        });
        final deleted = ConfirmedDeletedAccounts(
          await SharedPreferences.getInstance(),
        );
        final repository = GoogleAuthRepositoryImpl(
          googleSignInClient: _FakeGoogleSignInClient(
            tokens: const GoogleSignInTokens(
              idToken: 'test',
              accessToken: 'test',
            ),
          ),
          firebaseAuthClient: _FakeGoogleFirebaseAuthClient(),
          deletedAccounts: deleted,
        );
        final result = await repository.signIn();
        expect(result.isSuccess, !confirmed);
        expect(deleted.contains('google_user'), confirmed);
      },
    );
  }

  test('account chooser cancelはCancelled outcomeになる', () async {
    final repository = GoogleAuthRepositoryImpl(
      googleSignInClient: _FakeGoogleSignInClient(),
      firebaseAuthClient: _FakeGoogleFirebaseAuthClient(),
    );

    final result = await repository.signIn();

    expect(result.isSuccess, isTrue);
    expect(result.valueOrNull, isA<GoogleSignInCancelled>());
  });

  test('Google tokenをFirebaseへ渡してDomain sessionへ変換する', () async {
    final firebase = _FakeGoogleFirebaseAuthClient();

    final repository = GoogleAuthRepositoryImpl(
      googleSignInClient: _FakeGoogleSignInClient(
        tokens: const GoogleSignInTokens(
          idToken: 'id-token',
          accessToken: 'access-token',
        ),
      ),
      firebaseAuthClient: firebase,
    );

    final result = await repository.signIn();

    final outcome = result.valueOrNull;

    expect(firebase.signInCallCount, 1);

    expect(outcome, isA<GoogleSignInCompleted>());

    final completed = outcome! as GoogleSignInCompleted;

    expect(completed.session.userOrNull?.uid, 'google_user');
  });

  test(
    'Google reauthentication delegates tokens to current Firebase user',
    () async {
      final firebase = _FakeGoogleFirebaseAuthClient();

      final repository = GoogleAuthRepositoryImpl(
        googleSignInClient: _FakeGoogleSignInClient(
          tokens: const GoogleSignInTokens(
            idToken: 'id-token',
            accessToken: 'access-token',
          ),
        ),
        firebaseAuthClient: firebase,
      );

      final result = await repository.reauthenticate();

      expect(result.isSuccess, isTrue);
      expect(result.valueOrNull, isTrue);
      expect(firebase.reauthCallCount, 1);
    },
  );

  test('Google reauthentication chooser cancel returns false', () async {
    final repository = GoogleAuthRepositoryImpl(
      googleSignInClient: _FakeGoogleSignInClient(),
      firebaseAuthClient: _FakeGoogleFirebaseAuthClient(),
    );

    final result = await repository.reauthenticate();

    expect(result.isSuccess, isTrue);
    expect(result.valueOrNull, isFalse);
  });

  test('Platform cancel exceptionもCancelled outcomeになる', () async {
    final repository = GoogleAuthRepositoryImpl(
      googleSignInClient: _FakeGoogleSignInClient(
        error: PlatformException(code: 'sign_in_canceled'),
      ),
      firebaseAuthClient: _FakeGoogleFirebaseAuthClient(),
    );

    final result = await repository.signIn();

    expect(result.isSuccess, isTrue);
    expect(result.valueOrNull, isA<GoogleSignInCancelled>());
  });

  test('FirebaseAuthExceptionはFailureになる', () async {
    final repository = GoogleAuthRepositoryImpl(
      googleSignInClient: _FakeGoogleSignInClient(
        tokens: const GoogleSignInTokens(
          idToken: 'id-token',
          accessToken: null,
        ),
      ),
      firebaseAuthClient: _FakeGoogleFirebaseAuthClient(
        error: FirebaseAuthException(code: 'network-request-failed'),
      ),
    );

    final result = await repository.signIn();

    expect(result.isFailure, isTrue);
  });
}

final class _FakeGoogleSignInClient implements GoogleSignInClient {
  _FakeGoogleSignInClient({this.tokens, this.error});

  final GoogleSignInTokens? tokens;
  final Object? error;

  @override
  Future<GoogleSignInTokens?> signIn() async {
    final value = error;

    if (value != null) {
      throw value;
    }

    return tokens;
  }
}

final class _FakeGoogleFirebaseAuthClient implements GoogleFirebaseAuthClient {
  _FakeGoogleFirebaseAuthClient({this.error});

  final Object? error;

  int signInCallCount = 0;
  int reauthCallCount = 0;

  @override
  Future<AuthUserDto> signInWithTokens(GoogleSignInTokens tokens) async {
    signInCallCount += 1;

    final value = error;

    if (value != null) {
      throw value;
    }

    return AuthUserDto(
      uid: 'google_user',
      email: 'google@example.com',
      displayName: 'Google User',
      providerIds: const <String>['google.com'],
      emailVerified: true,
    );
  }

  @override
  Future<void> reauthenticateWithTokens(GoogleSignInTokens tokens) async {
    reauthCallCount += 1;

    final value = error;

    if (value != null) {
      throw value;
    }
  }
}
