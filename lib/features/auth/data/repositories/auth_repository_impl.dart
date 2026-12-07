import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/result/app_result.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/repositories/auth_repository.dart';
import '../confirmed_deleted_accounts.dart';
import '../dto/auth_user_dto.dart';
import '../mappers/auth_user_mapper.dart';
import '../mappers/firebase_auth_failure_mapper.dart';
import '../sources/auth_data_source.dart';

final class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl(this._source, [this._deletedAccounts]);

  final ConfirmedDeletedAccounts? _deletedAccounts;

  final AuthDataSource _source;
  // Multiple consumers or resubscriptions share one native cleanup attempt.
  final Set<String> _cleanupStarted = {};

  @override
  AuthSession get currentSession {
    return _visibleSession(_source.currentUser);
  }

  AuthSession _visibleSession(AuthUserDto? user) {
    if (_deletedAccounts?.contains(user?.uid) == true) {
      return const GuestAuthSession();
    }
    return AuthUserMapper.toSession(user);
  }

  @override
  Stream<AuthSession> watchSession() {
    final deleted = _deletedAccounts;
    if (deleted == null) return _source.authStateChanges().map(_visibleSession);
    return Stream.multi((controller) {
      void onNativeSession(AuthUserDto? user) {
        final uid = user?.uid;
        final currentUid = _source.currentUser?.uid;
        if (uid == currentUid) deleted.reflectNativeSession(uid);
        controller.addSync(_visibleSession(user));
        if (uid != null &&
            uid == currentUid &&
            deleted.contains(uid) &&
            _cleanupStarted.add(uid)) {
          unawaited(
            signOut().then((result) {
              if (result.isSuccess) {
                deleted.reflectNativeSession(_source.currentUser?.uid);
              }
            }),
          );
        }
      }

      void onConfirmation() {
        final uid = _source.currentUser?.uid;
        if (uid != null && deleted.contains(uid)) _cleanupStarted.add(uid);
        controller.addSync(currentSession);
      }

      deleted.addListener(onConfirmation);
      final sub = _source.authStateChanges().listen(
        onNativeSession,
        onError: controller.addError,
      );
      controller.onCancel = () {
        deleted.removeListener(onConfirmation);
        return sub.cancel();
      };
    });
  }

  @override
  Future<AppResult<AuthSession>> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final user = await _source.signInWithEmail(
        email: email,
        password: password,
      );
      if (await _deletedAccounts?.acceptVerifiedSignIn(user.uid) == false) {
        return const AppResult.failure(AuthenticationFailure());
      }
      return AppResult<AuthSession>.success(_visibleSession(user));
    } on FirebaseAuthException catch (error) {
      return AppResult<AuthSession>.failure(
        FirebaseAuthFailureMapper.fromException(error),
      );
    } catch (_) {
      return const AppResult<AuthSession>.failure(UnknownFailure());
    }
  }

  @override
  Future<AppResult<AuthSession>> registerWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final user = await _source.registerWithEmail(
        email: email,
        password: password,
      );
      if (await _deletedAccounts?.acceptVerifiedSignIn(user.uid) == false) {
        return const AppResult.failure(AuthenticationFailure());
      }
      return AppResult<AuthSession>.success(_visibleSession(user));
    } on FirebaseAuthException catch (error) {
      return AppResult<AuthSession>.failure(
        FirebaseAuthFailureMapper.fromException(error),
      );
    } catch (_) {
      return const AppResult<AuthSession>.failure(UnknownFailure());
    }
  }

  @override
  Future<AppResult<bool>> reauthenticateWithPassword({
    required String password,
  }) async {
    try {
      await _source.reauthenticateWithEmailPassword(password: password);

      return const AppResult<bool>.success(true);
    } on FirebaseAuthException catch (error) {
      return AppResult<bool>.failure(
        FirebaseAuthFailureMapper.fromException(error),
      );
    } catch (_) {
      return const AppResult<bool>.failure(UnknownFailure());
    }
  }

  @override
  Future<AppResult<AuthSession>> signOut() async {
    try {
      final uid = _source.currentUser?.uid;
      try {
        await _source.signOut();
      } catch (_) {
        // One failed native logout must not prevent signing in as someone else.
        // Never repeat it once the SDK has moved to another account.
        if (uid == null ||
            _deletedAccounts?.contains(uid) != true ||
            _source.currentUser?.uid != uid) {
          rethrow;
        }
        await _source.signOut();
      }
      return const AppResult<AuthSession>.success(GuestAuthSession());
    } on FirebaseAuthException catch (error) {
      return AppResult<AuthSession>.failure(
        FirebaseAuthFailureMapper.fromException(error),
      );
    } catch (_) {
      return const AppResult<AuthSession>.failure(UnknownFailure());
    }
  }

  @override
  Future<AppResult<bool>> sendPasswordResetEmail({
    required String email,
  }) async {
    try {
      await _source.sendPasswordResetEmail(email: email);
      return const AppResult<bool>.success(true);
    } on FirebaseAuthException catch (error) {
      if (error.code.trim().toLowerCase() == 'user-not-found') {
        // Account existence must not be exposed from the password-reset UI.
        return const AppResult<bool>.success(true);
      }

      return AppResult<bool>.failure(
        FirebaseAuthFailureMapper.fromException(error),
      );
    } catch (_) {
      return const AppResult<bool>.failure(UnknownFailure());
    }
  }
}
