import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_failure.dart';
import '../../../core/result/app_result.dart';
import '../../auth/application/providers/auth_providers.dart';
import '../../auth/application/providers/account_session_scope.dart';
import '../../auth/application/providers/google_auth_providers.dart';
import '../../auth/application/providers/apple_auth_providers.dart';
import '../../auth/domain/entities/auth_session.dart';
import '../domain/entities/user_profile.dart';
import 'providers/user_profile_providers.dart';
import 'v2_my_page_state.dart';

final v2MyPageControllerProvider =
    NotifierProvider<V2MyPageController, V2MyPageState>(
      V2MyPageController.new,
      name: 'v2MyPageControllerProvider',
    );

final class V2MyPageController extends Notifier<V2MyPageState> {
  static const int maxDisplayNameLength = 30;
  bool _accountOperationInFlight = false;
  // A profile read may create a missing Firestore document. Finish this
  // device's submitted transactions before asking the server to delete A.
  final _profileRequests = <String, Set<Future<AppResult<UserProfile>>>>{};

  Future<AppResult<UserProfile>> _trackProfileRequest(
    String uid,
    Future<AppResult<UserProfile>> request,
  ) async {
    final pending = _profileRequests.putIfAbsent(uid, () => {});
    pending.add(request);
    try {
      return await request;
    } finally {
      pending.remove(request);
      if (pending.isEmpty) _profileRequests.remove(uid);
    }
  }

  bool _isCurrent(AccountSessionIdentity identity) =>
      ref.mounted &&
      ref.read(accountSessionScopeProvider.notifier).isCurrent(identity);

  void _followCurrentSession() {
    if (!ref.mounted) return;
    final session = ref.read(authRepositoryProvider).currentSession;
    if (state.user?.uid != session.userOrNull?.uid) {
      state = V2MyPageState.initial(session);
    }
  }

  Future<bool> _runAccountOperation(Future<bool> Function() operation) async {
    if (_accountOperationInFlight) return false;
    _accountOperationInFlight = true;
    try {
      return await operation();
    } finally {
      _accountOperationInFlight = false;
    }
  }

  Future<bool> reauthenticateWithPasswordForDeletion(String password) =>
      _runAccountOperation(
        () => _reauthenticateWithPasswordForDeletion(password),
      );
  Future<bool> reauthenticateWithGoogleForDeletion() =>
      _runAccountOperation(_reauthenticateWithGoogleForDeletion);
  Future<bool> reauthenticateWithAppleForDeletion() =>
      _runAccountOperation(_reauthenticateWithAppleForDeletion);
  Future<bool> deleteAccount({String? expectedUid}) =>
      _runAccountOperation(() => _deleteAccount(expectedUid: expectedUid));
  Future<bool> signOut() => _runAccountOperation(_signOut);

  void discardAppleDeletionAuthorization() {
    if (state.user?.hasProvider('apple.com') ?? false) {
      ref.read(appleAuthRepositoryProvider).discardDeletionAuthorization();
    }
  }

  Future<bool> _reauthenticateWithAppleForDeletion() async {
    final identity = ref.read(accountSessionScopeProvider);
    final auth = ref.read(authRepositoryProvider);
    final session = auth.currentSession;
    if (!_isCurrent(identity)) {
      _followCurrentSession();
      return false;
    }
    final uid = session.userOrNull?.uid;
    if (uid == null || !session.userOrNull!.hasProvider('apple.com')) {
      return false;
    }
    state = V2MyPageState(
      session: session,
      profile: state.profile,
      failure: null,
      isLoading: false,
      isSavingDisplayName: false,
      isSigningOut: false,
      isReauthenticating: true,
    );
    final result = await ref
        .read(appleAuthRepositoryProvider)
        .reauthenticateForDeletion();
    if (!ref.mounted) return false;
    if (!_isCurrent(identity)) {
      ref.read(appleAuthRepositoryProvider).discardDeletionAuthorization();
      _followCurrentSession();
      return false;
    }
    state = V2MyPageState(
      session: auth.currentSession,
      profile: state.profile,
      failure: result.failureOrNull,
      isLoading: false,
      isSavingDisplayName: false,
      isSigningOut: false,
    );
    return result.failureOrNull == null && result.valueOrNull == true;
  }

  @override
  V2MyPageState build() {
    ref.listen<AsyncValue<AuthSession>>(authSessionChangesProvider, (_, next) {
      next.when(data: _synchronizeSession, loading: () {}, error: (_, _) {});
    });

    return V2MyPageState.initial(
      ref.read(authRepositoryProvider).currentSession,
    );
  }

  void _synchronizeSession(AuthSession session) {
    final currentUserId = state.user?.uid;
    final nextUserId = session.userOrNull?.uid;

    if (currentUserId != nextUserId) {
      state = V2MyPageState.initial(session);
      return;
    }

    state = V2MyPageState(
      session: session,
      profile: state.profile,
      failure: state.failure,
      isLoading: state.isLoading,
      isSavingDisplayName: state.isSavingDisplayName,
      isSigningOut: state.isSigningOut,
      isReauthenticating: state.isReauthenticating,
      isDeletingAccount: state.isDeletingAccount,
    );
  }

  Future<void> refresh() async {
    if (_accountOperationInFlight) return;
    final identity = ref.read(accountSessionScopeProvider);
    final authRepository = ref.read(authRepositoryProvider);
    final session = authRepository.currentSession;

    if (!session.isAuthenticated) {
      state = V2MyPageState.initial(session);
      return;
    }

    final user = session.userOrNull!;
    final previousProfile = state.profile?.uid == user.uid
        ? state.profile
        : null;

    state = V2MyPageState(
      session: session,
      profile: previousProfile,
      failure: null,
      isLoading: true,
      isSavingDisplayName: false,
      isSigningOut: false,
    );

    if (!_isCurrent(identity)) {
      _followCurrentSession();
      return;
    }
    final result = await _trackProfileRequest(
      user.uid,
      ref.read(userProfileRepositoryProvider).getOrCreateProfile(uid: user.uid),
    );

    if (!_isCurrent(identity) || _accountOperationInFlight) {
      _followCurrentSession();
      return;
    }
    final latestSession = authRepository.currentSession;

    final failure = result.failureOrNull;
    if (failure != null) {
      state = V2MyPageState(
        session: latestSession,
        profile: previousProfile,
        failure: failure,
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return;
    }

    state = V2MyPageState(
      session: latestSession,
      profile: result.valueOrNull,
      failure: null,
      isLoading: false,
      isSavingDisplayName: false,
      isSigningOut: false,
    );
  }

  Future<bool> saveDisplayName(String rawDisplayName) async {
    if (_accountOperationInFlight || state.isSavingDisplayName) return false;
    final identity = ref.read(accountSessionScopeProvider);
    final authRepository = ref.read(authRepositoryProvider);
    final session = authRepository.currentSession;
    if (!_isCurrent(identity)) {
      _followCurrentSession();
      return false;
    }

    if (!session.isAuthenticated) {
      state = V2MyPageState(
        session: session,
        profile: null,
        failure: const AuthenticationFailure(),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }

    final normalized = rawDisplayName.trim();

    if (normalized.length > maxDisplayNameLength ||
        normalized.contains(RegExp(r'[\r\n\t]'))) {
      state = V2MyPageState(
        session: session,
        profile: state.profile,
        failure: const ValidationFailure(
          field: 'displayName',
          userMessage: '表示名は30文字以内の1行で入力してください。',
        ),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }

    state = V2MyPageState(
      session: session,
      profile: state.profile,
      failure: null,
      isLoading: false,
      isSavingDisplayName: true,
      isSigningOut: false,
    );

    final uid = session.userOrNull!.uid;
    final result = await _trackProfileRequest(
      uid,
      ref
          .read(userProfileRepositoryProvider)
          .saveDisplayName(
            uid: uid,
            displayName: normalized.isEmpty ? null : normalized,
          ),
    );

    if (!_isCurrent(identity) || _accountOperationInFlight) {
      _followCurrentSession();
      return false;
    }
    final failure = result.failureOrNull;
    if (failure != null) {
      state = V2MyPageState(
        session: session,
        profile: state.profile,
        failure: failure,
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }

    state = V2MyPageState(
      session: session,
      profile: result.valueOrNull,
      failure: null,
      isLoading: false,
      isSavingDisplayName: false,
      isSigningOut: false,
    );
    return true;
  }

  Future<bool> _reauthenticateWithPasswordForDeletion(String password) async {
    final identity = ref.read(accountSessionScopeProvider);
    final authRepository = ref.read(authRepositoryProvider);
    final session = authRepository.currentSession;
    if (!_isCurrent(identity)) {
      _followCurrentSession();
      return false;
    }

    if (!session.isAuthenticated) {
      state = V2MyPageState(
        session: session,
        profile: null,
        failure: const AuthenticationFailure(),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }

    if (!session.userOrNull!.hasProvider('password')) {
      state = V2MyPageState(
        session: session,
        profile: state.profile,
        failure: const ValidationFailure(
          field: 'accountDeletion',
          userMessage: 'このアカウントではパスワードによる本人確認を利用できません。',
        ),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }

    if (password.isEmpty) {
      state = V2MyPageState(
        session: session,
        profile: state.profile,
        failure: const ValidationFailure(
          field: 'password',
          userMessage: 'パスワードを入力してください。',
        ),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }

    state = V2MyPageState(
      session: session,
      profile: state.profile,
      failure: null,
      isLoading: false,
      isSavingDisplayName: false,
      isSigningOut: false,
      isReauthenticating: true,
    );

    final result = await authRepository.reauthenticateWithPassword(
      password: password,
    );

    if (!_isCurrent(identity)) {
      _followCurrentSession();
      return false;
    }

    final failure = result.failureOrNull;

    state = V2MyPageState(
      session: authRepository.currentSession,
      profile: state.profile,
      failure: failure,
      isLoading: false,
      isSavingDisplayName: false,
      isSigningOut: false,
      isReauthenticating: false,
    );

    return failure == null && result.valueOrNull == true;
  }

  Future<bool> _reauthenticateWithGoogleForDeletion() async {
    final identity = ref.read(accountSessionScopeProvider);
    final authRepository = ref.read(authRepositoryProvider);
    final session = authRepository.currentSession;
    if (!_isCurrent(identity)) {
      _followCurrentSession();
      return false;
    }

    if (!session.isAuthenticated) {
      state = V2MyPageState(
        session: session,
        profile: null,
        failure: const AuthenticationFailure(),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }

    if (!session.userOrNull!.hasProvider('google.com')) {
      state = V2MyPageState(
        session: session,
        profile: state.profile,
        failure: const ValidationFailure(
          field: 'accountDeletion',
          userMessage: 'このアカウントではGoogleによる本人確認を利用できません。',
        ),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }

    state = V2MyPageState(
      session: session,
      profile: state.profile,
      failure: null,
      isLoading: false,
      isSavingDisplayName: false,
      isSigningOut: false,
      isReauthenticating: true,
    );

    final result = await ref
        .read(googleAuthRepositoryProvider)
        .reauthenticate();

    if (!_isCurrent(identity)) {
      _followCurrentSession();
      return false;
    }

    final failure = result.failureOrNull;
    final completed = failure == null && result.valueOrNull == true;

    state = V2MyPageState(
      session: authRepository.currentSession,
      profile: state.profile,
      failure: failure,
      isLoading: false,
      isSavingDisplayName: false,
      isSigningOut: false,
      isReauthenticating: false,
    );

    return completed;
  }

  Future<bool> _deleteAccount({String? expectedUid}) async {
    final identity = ref.read(accountSessionScopeProvider);
    final authRepository = ref.read(authRepositoryProvider);
    final session = authRepository.currentSession;
    if (!_isCurrent(identity)) {
      _followCurrentSession();
      return false;
    }

    if (!session.isAuthenticated ||
        (expectedUid != null && session.userOrNull?.uid != expectedUid)) {
      state = V2MyPageState(
        session: session,
        profile: null,
        failure: const AuthenticationFailure(),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }

    state = V2MyPageState(
      session: session,
      profile: state.profile,
      failure: null,
      isLoading: false,
      isSavingDisplayName: false,
      isSigningOut: false,
      isDeletingAccount: true,
    );

    final uid = session.userOrNull!.uid;
    final outstanding = _profileRequests[uid];
    if (outstanding != null) {
      await Future.wait(outstanding.toList());
      if (!_isCurrent(identity)) {
        _followCurrentSession();
        return false;
      }
    }
    final deletedAccounts = ref.read(confirmedDeletedAccountsProvider);
    final prepared = await deletedAccounts.prepare(uid);
    if (!_isCurrent(identity)) {
      if (prepared) await deletedAccounts.clearPending(uid);
      _followCurrentSession();
      return false;
    }
    if (!prepared) {
      state = V2MyPageState(
        session: session,
        profile: state.profile,
        failure: const ValidationFailure(
          field: 'accountDeletion',
          userMessage: '端末に退会処理を保存できませんでした。空き容量を確認し、もう一度お試しください。',
        ),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }
    final usesApple = session.userOrNull!.hasProvider('apple.com');
    if (usesApple) {
      // Revoke only after the final confirmation. A failed or consumed code
      // must never proceed to deleting Firebase data.
      final revocation = await ref
          .read(appleAuthRepositoryProvider)
          .revokeForDeletion();
      if (!_isCurrent(identity)) {
        await deletedAccounts.clearPending(uid);
        _followCurrentSession();
        return false;
      }
      if (revocation.failureOrNull != null || revocation.valueOrNull != true) {
        await deletedAccounts.clearPending(uid);
        if (!_isCurrent(identity)) {
          _followCurrentSession();
          return false;
        }
        state = V2MyPageState(
          session: authRepository.currentSession,
          profile: state.profile,
          failure: revocation.failureOrNull ?? const AuthenticationFailure(),
          isLoading: false,
          isSavingDisplayName: false,
          isSigningOut: false,
        );
        return false;
      }
    }
    if (!_isCurrent(identity)) {
      await deletedAccounts.clearPending(uid);
      _followCurrentSession();
      return false;
    }

    final result = await ref
        .read(accountDeletionRepositoryProvider)
        .deleteAccount(expectedUid: uid);

    final sessionAfterDeletion = authRepository.currentSession;
    final userAfterDeletion = sessionAfterDeletion.userOrNull;
    final failure = result.failureOrNull;
    if (failure != null || result.valueOrNull != true) {
      // An interrupted callable can finish on the server after the client
      // receives an error. Preserve pending recovery without claiming success.
      if (!ref.mounted) return false;
      if (authRepository.currentSession.isAuthenticated &&
          !_isCurrent(identity)) {
        _followCurrentSession();
        return false;
      }
      state = V2MyPageState(
        session: authRepository.currentSession,
        profile: sessionAfterDeletion.isAuthenticated ? state.profile : null,
        failure:
            (usesApple
                ? const ValidationFailure(
                    field: 'accountDeletion',
                    userMessage:
                        'Apple連携の取消後、削除の完了を確認できませんでした。'
                        '再ログインしてアカウントの状態を確認し、必要なら本人確認からやり直してください。',
                  )
                : failure) ??
            const ValidationFailure(
              field: 'accountDeletion',
              userMessage: 'アカウント削除を完了できませんでした。',
            ),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
        isDeletingAccount: false,
      );
      return false;
    }

    // Record the acknowledged UID even if the screen went away or B signed in.
    // Start cleanup only for A, without yielding between the check and invocation.
    final shouldSignOut = userAfterDeletion?.uid == uid;
    final persisted = deletedAccounts.record(uid);
    final cleanup = shouldSignOut ? authRepository.signOut() : null;
    var durable = await persisted;
    var cleanupFailed = false;
    if (!durable) {
      cleanupFailed = (await cleanup)?.isFailure ?? false;
      durable = await deletedAccounts.record(uid);
    }
    if (!ref.mounted) return false;
    final current = authRepository.currentSession;
    if (current.userOrNull != null && current.userOrNull!.uid != uid) {
      _followCurrentSession();
      return false;
    }

    if (!durable && cleanupFailed) {
      state = const V2MyPageState(
        session: GuestAuthSession(),
        profile: null,
        failure: ValidationFailure(
          field: 'accountDeletionCleanup',
          userMessage:
              'サーバーでアカウントを削除しました。端末のログアウト処理を完了できませんでした。'
              '空き容量を確認してアプリを開き直してください。',
        ),
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }
    state = V2MyPageState.initial(const GuestAuthSession());
    return true;
  }

  Future<bool> _signOut() async {
    discardAppleDeletionAuthorization();
    final identity = ref.read(accountSessionScopeProvider);
    final authRepository = ref.read(authRepositoryProvider);
    final session = authRepository.currentSession;
    if (!_isCurrent(identity)) {
      _followCurrentSession();
      return false;
    }

    state = V2MyPageState(
      session: session,
      profile: state.profile,
      failure: null,
      isLoading: false,
      isSavingDisplayName: false,
      isSigningOut: true,
    );

    final result = await authRepository.signOut();
    if (!ref.mounted) return false;
    final latest = authRepository.currentSession;
    if (latest.isAuthenticated && !_isCurrent(identity)) {
      _followCurrentSession();
      return false;
    }
    final failure = result.failureOrNull;

    if (failure != null) {
      state = V2MyPageState(
        session: authRepository.currentSession,
        profile: state.profile,
        failure: failure,
        isLoading: false,
        isSavingDisplayName: false,
        isSigningOut: false,
      );
      return false;
    }

    state = V2MyPageState.initial(latest);
    return !latest.isAuthenticated;
  }

  void clearFailure() {
    state = V2MyPageState(
      session: state.session,
      profile: state.profile,
      failure: null,
      isLoading: state.isLoading,
      isSavingDisplayName: state.isSavingDisplayName,
      isSigningOut: state.isSigningOut,
      isReauthenticating: state.isReauthenticating,
      isDeletingAccount: state.isDeletingAccount,
    );
  }
}
