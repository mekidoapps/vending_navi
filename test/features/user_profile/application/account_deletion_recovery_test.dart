import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vending_app/app/theme/v2_theme.dart';
import 'package:vending_app/core/errors/app_failure.dart';
import 'package:vending_app/core/result/app_result.dart';
import 'package:vending_app/features/auth/application/providers/auth_providers.dart';
import 'package:vending_app/features/auth/data/confirmed_deleted_accounts.dart';
import 'package:vending_app/features/auth/data/dto/auth_user_dto.dart';
import 'package:vending_app/features/auth/data/sources/auth_data_source.dart';
import 'package:vending_app/features/user_profile/application/providers/user_profile_providers.dart';
import 'package:vending_app/features/user_profile/application/v2_my_page_controller.dart';
import 'package:vending_app/features/user_profile/domain/entities/user_profile.dart';
import 'package:vending_app/features/user_profile/domain/repositories/account_deletion_repository.dart';
import 'package:vending_app/features/user_profile/domain/repositories/user_profile_repository.dart';
import 'package:vending_app/features/user_profile/presentation/v2_my_page_screen.dart';

class _Preferences extends Fake implements SharedPreferences {
  final values = <String, bool>{};
  bool savePending = true;
  bool saveConfirmed = true;
  @override
  Set<String> getKeys() => values.keys.toSet();
  @override
  bool? getBool(String key) => values[key];
  @override
  Future<bool> setBool(String key, bool value) async {
    if (key.contains('.pending.') ? !savePending : !saveConfirmed) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

AuthUserDto _user(String uid) => AuthUserDto(
  uid: uid,
  email: null,
  displayName: uid,
  providerIds: ['password'],
  emailVerified: true,
);

class _Native extends Fake implements AuthDataSource {
  _Native(String uid) : currentUser = _user(uid);
  @override
  AuthUserDto? currentUser;
  final events = StreamController<AuthUserDto?>.broadcast(sync: true);
  final signOutAttempts = <String?>[];
  Future<void> Function()? cleanup;
  Completer<void>? passwordVerification;
  void switchTo(String? uid) {
    currentUser = uid == null ? null : _user(uid);
    events.add(currentUser);
  }

  @override
  Stream<AuthUserDto?> authStateChanges() async* {
    yield currentUser;
    yield* events.stream;
  }

  @override
  Future<void> signOut() async {
    signOutAttempts.add(currentUser?.uid);
    if (cleanup != null) return cleanup!();
    switchTo(null);
  }

  @override
  Future<void> reauthenticateWithEmailPassword({
    required String password,
  }) async {
    await passwordVerification?.future;
  }

  @override
  Future<AuthUserDto> signInWithEmail({
    required String email,
    required String password,
  }) async {
    switchTo('A');
    return currentUser!;
  }
}

class _Deletion extends Fake implements AccountDeletionRepository {
  final entered = Completer<void>();
  String? sentUid;
  final response = Completer<AppResult<bool>>();
  @override
  Future<AppResult<bool>> deleteAccount({required String expectedUid}) {
    sentUid = expectedUid;
    entered.complete();
    return response.future;
  }
}

class _Profiles extends Mock implements UserProfileRepository {}

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  late _Preferences preferences;
  late _Native native;
  late _Deletion server;
  late _Profiles profiles;
  late ProviderContainer app;
  late V2MyPageController myPage;

  void createApp() {
    app = ProviderContainer(
      overrides: [
        authDataSourceProvider.overrideWithValue(native),
        confirmedDeletedAccountsProvider.overrideWithValue(
          ConfirmedDeletedAccounts(preferences),
        ),
        accountDeletionRepositoryProvider.overrideWithValue(server),
        userProfileRepositoryProvider.overrideWithValue(profiles),
      ],
    );
    app.listen(v2MyPageControllerProvider, (_, _) {});
    myPage = app.read(v2MyPageControllerProvider.notifier);
  }

  Future<void> startApp() async {
    createApp();
    await app.read(authSessionChangesProvider.future);
    await _tick();
  }

  setUp(() async {
    preferences = _Preferences();
    native = _Native('A');
    server = _Deletion();
    profiles = _Profiles();
    await startApp();
  });
  tearDown(() async {
    app.dispose();
    await native.events.close();
  });

  for (final acknowledged in [true, false]) {
    testWidgets(
      'My Page signals completion only for acknowledged deletion after native auth disappears, ack=$acknowledged',
      (tester) async {
        app.dispose();
        await native.events.close();
        native = _Native('A');
        server = _Deletion();
        createApp();
        tester.view.physicalSize = const Size(800, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        when(
          () => profiles.getOrCreateProfile(uid: 'A'),
        ).thenAnswer((_) async => AppResult.success(UserProfile(uid: 'A')));
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: app,
            child: MaterialApp(
              theme: V2Theme.light(),
              home: const V2MyPageScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final delete = find.byKey(const Key('myPageDeleteAccountButton'));
        await tester.scrollUntilVisible(delete, 200);
        await tester.tap(delete);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('myPageDeleteStartConfirm')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('myPageDeletePasswordField')),
          'test',
        );
        await tester.tap(find.byKey(const Key('myPageDeletePasswordContinue')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('myPageDeleteFinalConfirm')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(server.sentUid, 'A');
        native.switchTo(null);
        await tester.pump();
        expect(find.text('アカウントを削除しました'), findsNothing);
        server.response.complete(
          acknowledged
              ? const AppResult.success(true)
              : const AppResult.failure(NetworkFailure()),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('v2MyPageGuestView')), findsOneWidget);
        expect(
          find.text('アカウントを削除しました'),
          acknowledged ? findsOneWidget : findsNothing,
        );
        if (!acknowledged) {
          expect(app.read(v2MyPageControllerProvider).failure, isNotNull);
        }
        expect(native.signOutAttempts, isEmpty);
      },
    );
  }

  test(
    'acknowledgement returns guest before a slow native logout; cold start masks the restored UID',
    () async {
      final delayedLogout = Completer<void>();
      native.cleanup = () => delayedLogout.future;
      final deletion = myPage.deleteAccount(expectedUid: 'A');
      await server.entered.future;
      server.response.complete(const AppResult.success(true));
      expect(await deletion, isTrue);
      expect(native.currentUser?.uid, 'A');
      expect(
        app.read(authRepositoryProvider).currentSession.isAuthenticated,
        isFalse,
      );
      expect(app.read(v2MyPageControllerProvider).profile, isNull);
      expect(preferences.values.keys, ['v2.accountDeletion.confirmed.A']);
      delayedLogout.complete();
      app.dispose();

      native.cleanup = null;
      await startApp();
      expect(app.read(v2MyPageControllerProvider).isAuthenticated, isFalse);
      expect(native.signOutAttempts, ['A', 'A']);
      expect(native.currentUser, isNull);
    },
  );

  test(
    'failed native logout retries only A, then guest can immediately sign in as B',
    () async {
      native.cleanup = () async {
        if (native.signOutAttempts.length == 1) {
          throw StateError('test failure');
        }
        native.switchTo(null);
      };
      final deletion = myPage.deleteAccount(expectedUid: 'A');
      await server.entered.future;
      server.response.complete(const AppResult.success(true));
      expect(await deletion, isTrue);
      await _tick();
      expect(native.signOutAttempts, ['A', 'A']);
      native.switchTo('B');
      await _tick();
      expect(
        app.read(authRepositoryProvider).currentSession.userOrNull?.uid,
        'B',
      );
      expect(app.read(v2MyPageControllerProvider).user?.uid, 'B');
    },
  );

  test('failed pending-marker write stops before the server', () async {
    preferences.savePending = false;
    expect(await myPage.deleteAccount(), isFalse);
    expect(server.entered.isCompleted, isFalse);
    expect(native.signOutAttempts, isEmpty);
    expect(
      app.read(authRepositoryProvider).currentSession.userOrNull?.uid,
      'A',
    );
  });

  test(
    'dual failure distinguishes confirmed deletion and local cleanup; restart and resubscribe remain safe',
    () async {
      preferences.saveConfirmed = false;
      native.cleanup = () async => throw StateError('simulated native failure');
      final deletion = myPage.deleteAccount();
      await server.entered.future;
      server.response.complete(const AppResult.success(true));
      expect(await deletion, isFalse);
      expect(
        app.read(v2MyPageControllerProvider).failure!.userMessage,
        contains('サーバーでアカウントを削除しました'),
      );
      expect(
        app.read(authRepositoryProvider).currentSession.isAuthenticated,
        isFalse,
      );
      expect(preferences.values.keys, ['v2.accountDeletion.pending.A']);
      app.dispose();
      await startApp();
      expect(
        app.read(authRepositoryProvider).currentSession.isAuthenticated,
        isFalse,
      );
      final attempts = [...native.signOutAttempts];
      final extra = app
          .read(authRepositoryProvider)
          .watchSession()
          .listen((_) {});
      await _tick();
      expect(native.signOutAttempts, attempts);
      await extra.cancel();
    },
  );

  test(
    'unknown response keeps current user and never reports deletion; cold-start pending UID may freshly sign in',
    () async {
      final deletion = myPage.deleteAccount();
      await server.entered.future;
      server.response.complete(const AppResult.failure(NetworkFailure()));
      expect(await deletion, isFalse);
      expect(
        app.read(authRepositoryProvider).currentSession.userOrNull?.uid,
        'A',
      );
      expect(native.signOutAttempts, isEmpty);
      expect(preferences.values.keys, ['v2.accountDeletion.pending.A']);
      app.dispose();
      await startApp();
      expect(
        app.read(authRepositoryProvider).currentSession.isAuthenticated,
        isFalse,
      );
      expect(preferences.values, isEmpty);
      final signedIn = await app
          .read(authRepositoryProvider)
          .signInWithEmail(email: 'a@example.test', password: 'test');
      expect(signedIn.valueOrNull?.userOrNull?.uid, 'A');
      await _tick();
      expect(app.read(v2MyPageControllerProvider).user?.uid, 'A');
    },
  );

  test(
    'B signs in during pending deletion; B stays signed in and A remains isolated across restart',
    () async {
      final deletion = myPage.deleteAccount();
      await server.entered.future;
      expect(server.sentUid, 'A');
      native.switchTo('B');
      await _tick();
      server.response.complete(const AppResult.success(true));
      expect(await deletion, isFalse);
      expect(native.signOutAttempts, isEmpty);
      expect(
        app.read(authRepositoryProvider).currentSession.userOrNull?.uid,
        'B',
      );
      app.dispose();
      await startApp();
      expect(app.read(v2MyPageControllerProvider).user?.uid, 'B');
      expect(preferences.values.keys, ['v2.accountDeletion.confirmed.A']);
      expect(native.signOutAttempts, isEmpty);
    },
  );

  test(
    'B signs in while A logout is returning an error; no retry for B',
    () async {
      final logout = Completer<void>();
      native.cleanup = () => logout.future;
      final deletion = myPage.deleteAccount();
      await server.entered.future;
      server.response.complete(const AppResult.success(true));
      expect(await deletion, isTrue);
      native.switchTo('B');
      logout.completeError(StateError('stale completion'));
      await _tick();
      expect(native.signOutAttempts, ['A']);
      expect(app.read(v2MyPageControllerProvider).user?.uid, 'B');
    },
  );

  test(
    'server deletion starts after this device finishes its profile transaction',
    () async {
      final pending = Completer<AppResult<UserProfile>>();
      when(
        () => profiles.getOrCreateProfile(uid: 'A'),
      ).thenAnswer((_) => pending.future);
      final refresh = myPage.refresh();
      final deletion = myPage.deleteAccount(expectedUid: 'A');
      await _tick();
      expect(server.entered.isCompleted, isFalse);
      pending.complete(
        AppResult.success(UserProfile(uid: 'A', appDisplayName: 'private')),
      );
      await refresh;
      await server.entered.future;
      expect(server.sentUid, 'A');
      server.response.complete(const AppResult.success(true));
      expect(await deletion, isTrue);
      expect(app.read(v2MyPageControllerProvider).profile, isNull);
    },
  );

  test(
    'fresh Firebase email login resolves an uncertain persisted UID even if native cleanup failed',
    () async {
      final deletion = myPage.deleteAccount();
      await server.entered.future;
      server.response.complete(const AppResult.failure(NetworkFailure()));
      expect(await deletion, isFalse);
      app.dispose();
      native.cleanup = () async => throw StateError('native storage error');
      await startApp();
      expect(
        app.read(authRepositoryProvider).currentSession.isAuthenticated,
        isFalse,
      );
      final result = await app
          .read(authRepositoryProvider)
          .signInWithEmail(email: 'a@example.test', password: 'test');
      expect(result.valueOrNull?.userOrNull?.uid, 'A');
      await _tick();
      expect(app.read(v2MyPageControllerProvider).user?.uid, 'A');
      expect(preferences.values, isEmpty);
    },
  );

  for (final reopenSameUid in [false, true]) {
    test(
      'old profile load and save cannot overwrite a fresh session, same UID=$reopenSameUid',
      () async {
        final loaded = Completer<AppResult<UserProfile>>();
        final saved = Completer<AppResult<UserProfile>>();
        when(
          () => profiles.getOrCreateProfile(uid: 'A'),
        ).thenAnswer((_) => loaded.future);
        when(
          () => profiles.saveDisplayName(uid: 'A', displayName: 'old'),
        ).thenAnswer((_) => saved.future);
        final load = myPage.refresh();
        final save = myPage.saveDisplayName('old');
        native.switchTo(null);
        await _tick();
        final active = reopenSameUid ? 'A' : 'B';
        native.switchTo(active);
        await _tick();
        when(() => profiles.getOrCreateProfile(uid: active)).thenAnswer(
          (_) async => AppResult.success(
            UserProfile(uid: active, appDisplayName: 'fresh'),
          ),
        );
        await myPage.refresh();
        loaded.complete(
          AppResult.success(UserProfile(uid: 'A', appDisplayName: 'private')),
        );
        saved.complete(
          AppResult.success(UserProfile(uid: 'A', appDisplayName: 'old')),
        );
        await load;
        expect(await save, isFalse);
        final state = app.read(v2MyPageControllerProvider);
        expect(state.user?.uid, active);
        expect(state.resolvedDisplayName, 'fresh');
      },
    );
  }
  test(
    'password verification completion cannot authorize B or a new session of A',
    () async {
      final verify = native.passwordVerification = Completer<void>();
      final result = myPage.reauthenticateWithPasswordForDeletion('test');
      native.switchTo(null);
      await _tick();
      native.switchTo('A');
      await _tick();
      verify.complete();
      expect(await result, isFalse);
      expect(server.entered.isCompleted, isFalse);
    },
  );
}
