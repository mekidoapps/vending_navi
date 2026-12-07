import '../../../auth/application/providers/account_bound_functions.dart';

import 'machine_registration_data_source.dart';

final class CallableMachineRegistrationDataSource
    implements MachineRegistrationDataSource {
  CallableMachineRegistrationDataSource(this._functions);

  static const String functionName = 'createVendingMachine';

  final AccountBoundFunctions _functions;

  @override
  Future<Map<String, Object?>> createVendingMachine(
    Map<String, Object?> request,
  ) async {
    final response = await _functions.call<Object?>(functionName, request);
    final data = response.data;

    if (data is! Map) {
      throw const FormatException(
        'createVendingMachine response must be a map',
      );
    }

    return data.map<String, Object?>(
      (key, value) => MapEntry(key.toString(), value),
    );
  }
}
