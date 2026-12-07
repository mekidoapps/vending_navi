import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/services/registration_photo_exception.dart';
import 'draft_session.dart';
import 'providers/machine_registration_providers.dart';
import 'registration_photo_state.dart';

final registrationPhotoControllerProvider =
    NotifierProvider<RegistrationPhotoController, RegistrationPhotoState>(
      RegistrationPhotoController.new,
      name: 'registrationPhotoControllerProvider',
    );

final class RegistrationPhotoController
    extends Notifier<RegistrationPhotoState> {
  late bool Function() _ownsDraft;

  @override
  RegistrationPhotoState build() {
    _ownsDraft = watchDraftSession(ref);
    return const RegistrationPhotoState();
  }

  Future<String?> captureNormalizeAndUpload({
    bool Function()? canContinue,
  }) async {
    final isCurrent = _ownsDraft;
    if (!isCurrent() || state.isBusy) {
      return null;
    }

    state = const RegistrationPhotoState(
      stage: RegistrationPhotoStage.capturing,
    );

    try {
      final sourceBytes = await ref
          .read(registrationPhotoCaptureSourceProvider)
          .capture();
      if (!isCurrent()) return null;

      if (sourceBytes == null || canContinue?.call() == false) {
        state = const RegistrationPhotoState();
        return null;
      }

      state = const RegistrationPhotoState(
        stage: RegistrationPhotoStage.normalizing,
      );

      final normalized = await ref
          .read(registrationPhotoNormalizerProvider)
          .normalize(sourceBytes);
      if (!isCurrent()) return null;

      if (canContinue?.call() == false) {
        state = const RegistrationPhotoState();
        return null;
      }

      final uploadId = ref.read(photoUploadIdGeneratorProvider).generate();

      state = RegistrationPhotoState(
        stage: RegistrationPhotoStage.uploading,
        previewBytes: normalized.bytes,
      );

      final upload = await ref
          .read(temporaryRegistrationPhotoUploaderProvider)
          .upload(uploadId: uploadId, jpegBytes: normalized.bytes);
      if (!isCurrent()) return null;

      if (canContinue?.call() == false) {
        state = const RegistrationPhotoState();
        return null;
      }
      state = RegistrationPhotoState(
        stage: RegistrationPhotoStage.ready,
        previewBytes: normalized.bytes,
        uploadId: upload.uploadId,
      );
      return upload.uploadId;
    } on RegistrationPhotoException catch (error) {
      if (!isCurrent()) return null;
      state = RegistrationPhotoState(
        stage: RegistrationPhotoStage.failed,
        failureMessage: error.userMessage,
        failureCode: error.code,
      );
      return null;
    } catch (_) {
      if (!isCurrent()) return null;
      state = const RegistrationPhotoState(
        stage: RegistrationPhotoStage.failed,
        failureMessage: '写真を準備できませんでした。もう一度お試しください。',
      );
      return null;
    }
  }

  void reset() {
    if (state.isBusy) {
      return;
    }
    state = const RegistrationPhotoState();
  }
}
