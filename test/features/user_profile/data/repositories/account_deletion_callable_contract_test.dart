import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:vending_app/features/user_profile/data/repositories/account_deletion_repository_impl.dart';
import 'package:vending_app/features/user_profile/data/sources/callable_account_deletion_data_source.dart';

class _Functions extends Mock implements FirebaseFunctions {}

class _Callable extends Mock implements HttpsCallable {}

class _Response extends Mock implements HttpsCallableResult<Object?> {}

void main() {
  late _Functions functions;
  late _Callable callable;
  late AccountDeletionRepositoryImpl repository;
  setUp(() {
    functions = _Functions();
    callable = _Callable();
    registerFallbackValue(HttpsCallableOptions());
    when(
      () => functions.httpsCallable(
        'deleteAccount',
        options: any(named: 'options'),
      ),
    ).thenReturn(callable);
    repository = AccountDeletionRepositoryImpl(
      CallableAccountDeletionDataSource(functions),
    );
  });

  void reply(Object? value) {
    final response = _Response();
    when(() => response.data).thenReturn(value);
    when(() => callable.call<Object?>(any())).thenAnswer((_) async => response);
  }

  test(
    'native SDK receives confirmation and the UID that was verified in the UI',
    () async {
      reply({
        'deleted': true,
        'summary': {
          'deletedDocuments': 0,
          'anonymizedDocuments': 0,
          'anonymizedFields': 0,
          'temporaryStorageDeleted': true,
          'authenticationDeleted': true,
        },
      });
      final result = await repository.deleteAccount(expectedUid: 'A');
      expect(result.valueOrNull, isTrue);
      final captured = verify(
        () => callable.call<Object?>(captureAny()),
      ).captured;
      expect(captured, [
        {'confirmation': 'DELETE_ACCOUNT', 'expectedUid': 'A'},
      ]);
    },
  );

  test(
    'waits beyond the server deadline for deletion acknowledgement',
    () async {
      reply({
        'deleted': true,
        'summary': {
          'temporaryStorageDeleted': true,
          'authenticationDeleted': true,
        },
      });
      final result = await repository.deleteAccount(expectedUid: 'A');
      expect(result.valueOrNull, isTrue);
      final options =
          verify(
                () => functions.httpsCallable(
                  'deleteAccount',
                  options: captureAny(named: 'options'),
                ),
              ).captured.single
              as HttpsCallableOptions;
      expect(options.timeout, const Duration(seconds: 130));
      expect(options.limitedUseAppCheckToken, isFalse);
    },
  );

  for (final code in [
    'invalid-argument',
    'failed-precondition',
    'unavailable',
    'deadline-exceeded',
  ]) {
    test(
      'old service, changed token or interrupted response ($code) never retries without the UID',
      () async {
        when(
          () => callable.call<Object?>(any()),
        ).thenThrow(FirebaseFunctionsException(code: code, message: 'test'));
        final result = await repository.deleteAccount(expectedUid: 'A');
        expect(result.isFailure, isTrue);
        final captured = verify(
          () => callable.call<Object?>(captureAny()),
        ).captured;
        expect(captured, [
          {'confirmation': 'DELETE_ACCOUNT', 'expectedUid': 'A'},
        ]);
      },
    );
  }

  for (final invalid in [
    null,
    'ok',
    {},
    {'deleted': 'true'},
    {'deleted': true},
    {'deleted': true, 'summary': null},
    {
      'deleted': true,
      'summary': {
        'authenticationDeleted': false,
        'temporaryStorageDeleted': true,
      },
    },
    {
      'deleted': true,
      'summary': {
        'authenticationDeleted': true,
        'temporaryStorageDeleted': false,
      },
    },
  ]) {
    test(
      'incomplete or contradictory server response is not acknowledged ($invalid)',
      () async {
        reply(invalid);
        expect(
          (await repository.deleteAccount(expectedUid: 'A')).isFailure,
          isTrue,
        );
      },
    );
  }
}
