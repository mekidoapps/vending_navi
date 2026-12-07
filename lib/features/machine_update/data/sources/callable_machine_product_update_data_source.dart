import '../../../auth/application/providers/account_bound_functions.dart';

import 'machine_product_update_data_source.dart';

final class CallableMachineProductUpdateDataSource
    implements MachineProductUpdateDataSource {
  CallableMachineProductUpdateDataSource(this._functions);

  static const String functionName = 'updateVendingMachineProducts';

  final AccountBoundFunctions _functions;

  @override
  Future<Map<String, Object?>> updateVendingMachineProducts(
    Map<String, Object?> request,
  ) async {
    final response = await _functions.call<Object?>(functionName, request);
    final data = response.data;

    if (data is! Map) {
      throw const FormatException(
        'updateVendingMachineProducts response must be a map',
      );
    }

    return data.map<String, Object?>(
      (key, value) => MapEntry(key.toString(), value),
    );
  }
}
