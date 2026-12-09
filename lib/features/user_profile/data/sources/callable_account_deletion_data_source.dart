import 'package:cloud_functions/cloud_functions.dart';

import 'account_deletion_data_source.dart';

final class CallableAccountDeletionDataSource
    implements AccountDeletionDataSource {
  CallableAccountDeletionDataSource(this._functions);

  static const String functionName = 'deleteAccount';

  static const String confirmation = 'DELETE_ACCOUNT';

  final FirebaseFunctions _functions;

  @override
  Future<Map<String, Object?>> deleteAccount({
    required String expectedUid,
  }) async {
    // Let the server finish within its 120-second limit and return the result.
    // The SDK default is 60 seconds, so it can time out after deletion starts.
    final callable = _functions.httpsCallable(
      functionName,
      options: HttpsCallableOptions(timeout: const Duration(seconds: 130)),
    );

    final response = await callable.call<Object?>(<String, Object?>{
      'confirmation': confirmation,
      'expectedUid': expectedUid,
    });

    final data = response.data;

    if (data is! Map) {
      throw const FormatException('deleteAccount response must be a map');
    }

    return data.map<String, Object?>(
      (key, value) => MapEntry(key.toString(), value),
    );
  }
}
