import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/features/auth/application/providers/account_bound_functions.dart';

void main() {
  test(
    'sends the signed-in owner and rejects calls from stale or guest sessions',
    () async {
      final backend = _Functions();
      var active = true;
      final calls = AccountBoundFunctions(backend, 'a', () => active);
      await calls.call<void>('submitMachineReport', {'machineId': 'machine'});
      expect(backend.callable.payload, {
        'machineId': 'machine',
        'expectedUid': 'a',
      });
      active = false;
      await expectLater(
        calls.call<void>('submitMachineReport'),
        throwsA(isA<FirebaseFunctionsException>()),
      );
      final guest = AccountBoundFunctions(backend, null, () => true);
      await expectLater(
        guest.call<void>('acceptUgcTerms'),
        throwsA(isA<FirebaseFunctionsException>()),
      );
      expect(backend.callable.count, 1);
    },
  );
}

class _Functions extends Fake implements FirebaseFunctions {
  final callable = _Callable();

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) =>
      callable;
}

class _Callable extends Fake implements HttpsCallable {
  Object? payload;
  int count = 0;

  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async {
    payload = parameters;
    count++;
    return _Result<T>();
  }
}

class _Result<T> extends Fake implements HttpsCallableResult<T> {}
