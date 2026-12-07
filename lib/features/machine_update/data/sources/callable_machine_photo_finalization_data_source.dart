import '../../../auth/application/providers/account_bound_functions.dart';

import 'machine_photo_finalization_data_source.dart';

final class CallableMachinePhotoFinalizationDataSource
    implements MachinePhotoFinalizationDataSource {
  CallableMachinePhotoFinalizationDataSource(this._functions);

  static const String functionName = 'addVendingMachinePhoto';

  final AccountBoundFunctions _functions;

  @override
  Future<Map<String, Object?>> addVendingMachinePhoto(
    Map<String, Object?> request,
  ) async {
    final response = await _functions.call<Object?>(functionName, request);
    final data = response.data;

    if (data is! Map) {
      throw const FormatException(
        'addVendingMachinePhoto response must be a map',
      );
    }

    return data.map<String, Object?>(
      (key, value) => MapEntry(key.toString(), value),
    );
  }
}
