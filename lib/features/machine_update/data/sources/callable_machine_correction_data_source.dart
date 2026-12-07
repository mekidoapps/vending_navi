import '../../../auth/application/providers/account_bound_functions.dart';

import 'machine_correction_data_source.dart';

final class CallableMachineCorrectionDataSource
    implements MachineCorrectionDataSource {
  CallableMachineCorrectionDataSource(this._functions);

  static const String functionName = 'submitMachineCorrection';

  final AccountBoundFunctions _functions;

  @override
  Future<Map<String, Object?>> submitMachineCorrection(
    Map<String, Object?> request,
  ) async {
    final response = await _functions.call<Object?>(functionName, request);
    final data = response.data;

    if (data is! Map) {
      throw const FormatException(
        'submitMachineCorrection response must be a map',
      );
    }

    return data.map<String, Object?>(
      (key, value) => MapEntry(key.toString(), value),
    );
  }
}
