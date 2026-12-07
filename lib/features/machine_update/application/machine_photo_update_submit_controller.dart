import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_failure.dart';
import '../../machine_registration/application/draft_session.dart';
import '../../vending_machine/domain/value_objects/vending_machine_id.dart';
import '../domain/models/machine_product_update_draft.dart';
import '../domain/models/machine_product_update_operation.dart';
import 'machine_photo_update_submit_state.dart';
import 'providers/machine_photo_update_submit_providers.dart';
import 'providers/machine_product_update_providers.dart';

final machinePhotoUpdateSubmitControllerProvider = NotifierProvider.autoDispose
    .family<
      MachinePhotoUpdateSubmitController,
      MachinePhotoUpdateSubmitState,
      VendingMachineId
    >(
      MachinePhotoUpdateSubmitController.new,
      name: 'machinePhotoUpdateSubmitControllerProvider',
    );

final class MachinePhotoUpdateSubmitController
    extends Notifier<MachinePhotoUpdateSubmitState> {
  MachinePhotoUpdateSubmitController(this.machineId);
  final VendingMachineId machineId;

  late bool Function() _ownsDraft;

  @override
  MachinePhotoUpdateSubmitState build() {
    _ownsDraft = watchDraftSession(ref);
    return MachinePhotoUpdateSubmitState.initial();
  }

  void reset() {
    if (state.isSubmitting) {
      return;
    }

    state = MachinePhotoUpdateSubmitState.initial();
  }

  Future<bool> submit(MachineProductUpdateDraft draft) async {
    if (!_ownsDraft() || draft.machineId != machineId || state.isSubmitting) {
      return false;
    }

    // Once confirmed, finish both idempotent writes for this machine even if the screen closes.
    final pending = ref.keepAlive();
    try {
      return await _submit(draft);
    } finally {
      pending.close();
    }
  }

  Future<bool> _submit(MachineProductUpdateDraft draft) async {
    final isCurrent = _ownsDraft;
    final uploadId = draft.temporaryPhotoUploadId?.trim();

    if (uploadId == null || uploadId.isEmpty) {
      state = MachinePhotoUpdateSubmitState(
        draft: draft,
        failure: const ValidationFailure(field: 'temporaryPhotoUploadId'),
      );
      return false;
    }

    if (!_sameDraft(state.draft, draft)) {
      state = MachinePhotoUpdateSubmitState(draft: draft);
    }

    if (draft.operations.isNotEmpty && !state.productCompleted) {
      final requestId =
          state.productRequestId ??
          ref.read(machineProductUpdateRequestIdGeneratorProvider).next();

      state = state.copyWith(
        productRequestId: requestId,
        stage: MachinePhotoUpdateSubmitStage.updatingProducts,
        clearFailure: true,
        clearResult: true,
      );

      final result = await ref
          .read(machineProductUpdateRepositoryProvider)
          .updateProducts(requestId: requestId, draft: draft);

      if (!isCurrent()) return false;
      final failure = result.failureOrNull;

      if (failure != null) {
        state = state.copyWith(
          stage: MachinePhotoUpdateSubmitStage.idle,
          failure: failure,
          clearResult: true,
        );
        return false;
      }

      if (result.valueOrNull == null) {
        state = state.copyWith(
          stage: MachinePhotoUpdateSubmitStage.idle,
          failure: const UnknownFailure(),
          clearResult: true,
        );
        return false;
      }

      state = state.copyWith(
        stage: MachinePhotoUpdateSubmitStage.idle,
        productCompleted: true,
        clearFailure: true,
      );
    }

    if (!state.photoCompleted) {
      final requestId =
          state.photoRequestId ??
          ref.read(machinePhotoFinalizationRequestIdGeneratorProvider).next();

      state = state.copyWith(
        photoRequestId: requestId,
        stage: MachinePhotoUpdateSubmitStage.finalizingPhoto,
        clearFailure: true,
        clearResult: true,
      );

      final result = await ref
          .read(machinePhotoFinalizationRepositoryProvider)
          .addPhoto(
            requestId: requestId,
            machineId: draft.machineId,
            temporaryPhotoUploadId: uploadId,
          );

      if (!isCurrent()) return false;
      final failure = result.failureOrNull;

      if (failure != null) {
        state = state.copyWith(
          stage: MachinePhotoUpdateSubmitStage.idle,
          failure: failure,
          clearResult: true,
        );
        return false;
      }

      final value = result.valueOrNull;

      if (value == null) {
        state = state.copyWith(
          stage: MachinePhotoUpdateSubmitStage.idle,
          failure: const UnknownFailure(),
          clearResult: true,
        );
        return false;
      }

      state = state.copyWith(
        stage: MachinePhotoUpdateSubmitStage.completed,
        photoCompleted: true,
        result: value,
        clearFailure: true,
      );
    }

    return state.isCompleted;
  }

  static bool _sameDraft(
    MachineProductUpdateDraft? left,
    MachineProductUpdateDraft right,
  ) {
    if (left == null ||
        left.machineId != right.machineId ||
        left.temporaryPhotoUploadId != right.temporaryPhotoUploadId ||
        left.operations.length != right.operations.length) {
      return false;
    }

    for (var index = 0; index < left.operations.length; index++) {
      if (!_sameOperation(left.operations[index], right.operations[index])) {
        return false;
      }
    }

    return true;
  }

  static bool _sameOperation(
    MachineProductUpdateOperation left,
    MachineProductUpdateOperation right,
  ) {
    return left.type == right.type &&
        left.productId == right.productId &&
        left.source == right.source &&
        left.soldOut == right.soldOut;
  }
}
