import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/core/errors/app_failure.dart';
import 'package:vending_app/core/result/app_result.dart';
import 'package:vending_app/features/auth/application/providers/auth_providers.dart';
import 'package:vending_app/features/machine_update/application/machine_correction_controller.dart';
import 'package:vending_app/features/machine_update/application/providers/machine_correction_providers.dart';
import 'package:vending_app/features/machine_update/domain/models/machine_correction_draft.dart';
import 'package:vending_app/features/machine_update/domain/models/machine_correction_field.dart';
import 'package:vending_app/features/machine_update/domain/models/machine_correction_result.dart';
import 'package:vending_app/features/machine_update/domain/repositories/machine_correction_repository.dart';
import 'package:vending_app/features/machine_update/domain/services/machine_product_update_request_id_generator.dart';
import 'package:vending_app/features/vending_machine/domain/value_objects/vending_machine_id.dart';

import '../../../support/session_test_auth.dart';

void main() {
  test('guest draft cannot submit a correction to the backend', () async {
    final auth = SessionTestAuth(null);
    final repository = _QueueRepository(<AppResult<MachineCorrectionResult>>[]);
    final container = _container(
      repository: repository,
      generator: _SequenceRequestIdGenerator([]),
      auth: auth,
    );
    addTearDown(auth.close);
    addTearDown(container.dispose);
    final controller = container.read(
      machineCorrectionControllerProvider.notifier,
    );
    controller.begin(_draft('ゲストの下書き'));
    expect(await controller.submit(), isFalse);
    final state = container.read(machineCorrectionControllerProvider);
    expect(state.draft, isNotNull);
    expect(state.failure, isA<AuthenticationFailure>());
    expect(repository.requestIds, isEmpty);
  });

  test(
    'pending correction cannot restore previous draft on account switch',
    () async {
      final auth = SessionTestAuth('a');
      final repository = _BlockingRepository();
      final container = _container(
        repository: repository,
        generator: _SequenceRequestIdGenerator([
          '123e4567-e89b-42d3-a456-426614174000',
        ]),
        auth: auth,
      );
      addTearDown(container.dispose);
      addTearDown(auth.close);
      container.listen(machineCorrectionControllerProvider, (_, _) {});
      final controller = container.read(
        machineCorrectionControllerProvider.notifier,
      );
      await Future<void>.delayed(Duration.zero);
      controller.begin(_draft('Aの下書き'));
      final pending = controller.submit();
      auth.switchTo('b');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(machineCorrectionControllerProvider).draft, isNull);
      expect(
        container.read(machineCorrectionControllerProvider).requestId,
        isNull,
      );
      repository.complete(AppResult.success(_successResult()));
      expect(await pending, isFalse);
      expect(
        container.read(machineCorrectionControllerProvider).result,
        isNull,
      );
    },
  );

  test('failed retry reuses the same correction requestId', () async {
    final repository = _QueueRepository(<AppResult<MachineCorrectionResult>>[
      const AppResult<MachineCorrectionResult>.failure(NetworkFailure()),
      AppResult<MachineCorrectionResult>.success(_successResult()),
    ]);

    final generator = _SequenceRequestIdGenerator(<String>[
      '123e4567-e89b-42d3-a456-426614174000',
      '123e4567-e89b-42d3-a456-426614174001',
    ]);

    final container = _container(repository: repository, generator: generator);
    addTearDown(container.dispose);

    final controller = container.read(
      machineCorrectionControllerProvider.notifier,
    );

    controller.begin(_draft('修正1'));

    expect(await controller.submit(), isFalse);
    expect(await controller.submit(), isTrue);

    expect(repository.requestIds, <String>[
      '123e4567-e89b-42d3-a456-426614174000',
      '123e4567-e89b-42d3-a456-426614174000',
    ]);
    expect(generator.callCount, 1);
  });

  test('editing after failure clears old correction requestId', () async {
    final repository = _QueueRepository(<AppResult<MachineCorrectionResult>>[
      const AppResult<MachineCorrectionResult>.failure(NetworkFailure()),
      AppResult<MachineCorrectionResult>.success(_successResult()),
    ]);

    final generator = _SequenceRequestIdGenerator(<String>[
      '123e4567-e89b-42d3-a456-426614174000',
      '123e4567-e89b-42d3-a456-426614174001',
    ]);

    final container = _container(repository: repository, generator: generator);
    addTearDown(container.dispose);

    final controller = container.read(
      machineCorrectionControllerProvider.notifier,
    );

    controller.begin(_draft('修正1'));

    expect(await controller.submit(), isFalse);

    controller.replaceDraft(_draft('修正2'));

    expect(
      container.read(machineCorrectionControllerProvider).requestId,
      isNull,
    );

    expect(await controller.submit(), isTrue);

    expect(repository.requestIds, <String>[
      '123e4567-e89b-42d3-a456-426614174000',
      '123e4567-e89b-42d3-a456-426614174001',
    ]);
    expect(generator.callCount, 2);
  });

  test('draft without changes is rejected before repository call', () async {
    final repository = _QueueRepository(<AppResult<MachineCorrectionResult>>[]);

    final generator = _SequenceRequestIdGenerator(<String>[
      '123e4567-e89b-42d3-a456-426614174000',
    ]);

    final container = _container(repository: repository, generator: generator);
    addTearDown(container.dispose);

    final controller = container.read(
      machineCorrectionControllerProvider.notifier,
    );

    controller.begin(
      MachineCorrectionDraft(
        machineId: VendingMachineId.tryParse('machine-001')!,
      ),
    );

    expect(await controller.submit(), isFalse);

    final state = container.read(machineCorrectionControllerProvider);

    expect(state.failure, isA<ValidationFailure>());
    expect(state.requestId, isNull);
    expect(repository.requestIds, isEmpty);
    expect(generator.callCount, 0);
  });

  test('successful correction stores result and clears failure', () async {
    final repository = _QueueRepository(<AppResult<MachineCorrectionResult>>[
      AppResult<MachineCorrectionResult>.success(_successResult()),
    ]);

    final generator = _SequenceRequestIdGenerator(<String>[
      '123e4567-e89b-42d3-a456-426614174000',
    ]);

    final container = _container(repository: repository, generator: generator);
    addTearDown(container.dispose);

    final controller = container.read(
      machineCorrectionControllerProvider.notifier,
    );

    controller.begin(_draft('修正1'));

    expect(await controller.submit(), isTrue);

    final state = container.read(machineCorrectionControllerProvider);

    expect(state.isSubmitting, isFalse);
    expect(state.failure, isNull);
    expect(state.result?.correctionId, 'c_1234567890abcdef1234567890abcd');
  });
}

ProviderContainer _container({
  required MachineCorrectionRepository repository,
  required MachineProductUpdateRequestIdGenerator generator,
  SessionTestAuth? auth,
}) {
  return ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(auth ?? SessionTestAuth()),
      machineCorrectionRepositoryProvider.overrideWithValue(repository),
      machineCorrectionRequestIdGeneratorProvider.overrideWithValue(generator),
    ],
  );
}

MachineCorrectionDraft _draft(String name) {
  return MachineCorrectionDraft(
    machineId: VendingMachineId.tryParse('machine-001')!,
    name: MachineCorrectionField<String>.changed(name),
  );
}

MachineCorrectionResult _successResult() {
  return MachineCorrectionResult(
    machineId: VendingMachineId.tryParse('machine-001')!,
    correctionId: 'c_1234567890abcdef1234567890abcd',
  );
}

final class _SequenceRequestIdGenerator
    implements MachineProductUpdateRequestIdGenerator {
  _SequenceRequestIdGenerator(this.values);

  final List<String> values;
  var callCount = 0;

  @override
  String next() {
    if (callCount >= values.length) {
      throw StateError('No requestId fixture remains.');
    }

    final value = values[callCount];
    callCount += 1;
    return value;
  }
}

final class _QueueRepository implements MachineCorrectionRepository {
  _QueueRepository(this.responses);

  final List<AppResult<MachineCorrectionResult>> responses;
  final List<String> requestIds = <String>[];
  var _nextResponse = 0;

  @override
  Future<AppResult<MachineCorrectionResult>> submitCorrection({
    required String requestId,
    required MachineCorrectionDraft draft,
  }) async {
    requestIds.add(requestId);

    if (_nextResponse >= responses.length) {
      throw StateError('No repository response fixture remains.');
    }

    final response = responses[_nextResponse];
    _nextResponse += 1;
    return response;
  }
}

final class _BlockingRepository implements MachineCorrectionRepository {
  final _pending = Completer<AppResult<MachineCorrectionResult>>();

  @override
  Future<AppResult<MachineCorrectionResult>> submitCorrection({
    required String requestId,
    required MachineCorrectionDraft draft,
  }) => _pending.future;

  void complete(AppResult<MachineCorrectionResult> result) =>
      _pending.complete(result);
}
