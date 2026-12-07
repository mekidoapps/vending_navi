import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/core/errors/app_failure.dart';
import 'package:vending_app/core/result/app_result.dart';
import 'package:vending_app/features/auth/application/providers/auth_providers.dart';
import 'package:vending_app/features/machine_registration/application/machine_registration_controller.dart';
import 'package:vending_app/features/machine_registration/application/providers/machine_registration_providers.dart';
import 'package:vending_app/features/machine_registration/application/registration_photo_controller.dart';
import 'package:vending_app/features/machine_registration/application/registration_photo_recognition_controller.dart';
import 'package:vending_app/features/machine_registration/domain/entities/machine_registration_draft.dart';
import 'package:vending_app/features/machine_registration/domain/entities/machine_registration_result.dart';
import 'package:vending_app/features/machine_registration/domain/entities/photo_recognition_result.dart';
import 'package:vending_app/features/machine_registration/domain/repositories/machine_registration_repository.dart';
import 'package:vending_app/features/machine_registration/domain/repositories/photo_recognition_repository.dart';
import 'package:vending_app/features/machine_registration/domain/services/registration_photo_capture_source.dart';
import 'package:vending_app/features/machine_registration/domain/services/registration_photo_normalizer.dart';
import 'package:vending_app/features/machine_registration/domain/models/normalized_registration_photo.dart';
import 'package:vending_app/features/machine_registration/domain/models/temporary_registration_photo_upload.dart';
import 'package:vending_app/features/machine_registration/domain/services/temporary_registration_photo_uploader.dart';
import 'package:vending_app/features/machine_update/application/machine_photo_update_controller.dart';
import 'package:vending_app/features/machine_update/application/machine_photo_update_submit_controller.dart';
import 'package:vending_app/features/machine_update/application/machine_product_update_controller.dart';
import 'package:vending_app/features/machine_update/application/providers/machine_photo_update_submit_providers.dart';
import 'package:vending_app/features/machine_update/application/providers/machine_product_update_providers.dart';
import 'package:vending_app/features/machine_update/domain/models/machine_product_update_draft.dart';
import 'package:vending_app/features/machine_update/domain/models/machine_product_update_operation.dart';
import 'package:vending_app/features/machine_update/domain/models/machine_product_update_result.dart';
import 'package:vending_app/features/machine_update/domain/models/machine_photo_finalization_result.dart';
import 'package:vending_app/features/machine_update/domain/repositories/machine_product_update_repository.dart';
import 'package:vending_app/features/machine_update/domain/repositories/machine_photo_finalization_repository.dart';
import 'package:vending_app/features/vending_machine/domain/value_objects/geo_coordinate.dart';
import 'package:vending_app/features/vending_machine/domain/value_objects/vending_machine_id.dart';

import '../../../support/session_test_auth.dart';

void main() {
  final machine = VendingMachineId.parse('fixture-machine');
  late SessionTestAuth auth;
  late ProviderContainer container;
  late _Captured captured;
  late _Normalizer normalizer;
  late _Upload upload;
  late _Recognition recognition;
  late _Registration registration;
  late _ProductWrite products;
  late _PhotoWrite photos;

  setUp(() {
    auth = SessionTestAuth('A');
    captured = _Captured();
    normalizer = _Normalizer();
    upload = _Upload();
    recognition = _Recognition();
    registration = _Registration();
    products = _ProductWrite();
    photos = _PhotoWrite();
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        registrationPhotoCaptureSourceProvider.overrideWithValue(captured),
        registrationPhotoNormalizerProvider.overrideWithValue(normalizer),
        photoRecognitionRepositoryProvider.overrideWithValue(recognition),
        temporaryRegistrationPhotoUploaderProvider.overrideWithValue(upload),
        machineRegistrationRepositoryProvider.overrideWithValue(registration),
        machineProductUpdateRepositoryProvider.overrideWithValue(products),
        machinePhotoFinalizationRepositoryProvider.overrideWithValue(photos),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await auth.close();
  });

  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
    await container.pump();
  }

  for (final registering in [true, false]) {
    test('${registering ? '新規登録' : '既存機更新'}のカメラ結果は別アカウントで処理しない', () async {
      final Future<Object?> pending;
      if (registering) {
        container.listen(registrationPhotoControllerProvider, (_, _) {});
        pending = container
            .read(registrationPhotoControllerProvider.notifier)
            .captureNormalizeAndUpload();
      } else {
        final provider = machinePhotoUpdateControllerProvider(machine);
        container.listen(provider, (_, _) {});
        pending = container.read(provider.notifier).captureAndRecognize();
      }
      await flush();
      auth.switchTo('B');
      upload.pending.complete(
        const TemporaryRegistrationPhotoUpload(
          uploadId: 'fixture-A',
          objectPath: 'fixture-only',
        ),
      );
      recognition.pending.complete(const AppResult.failure(UnknownFailure()));
      captured.pending.complete(Uint8List.fromList([1, 2, 3]));
      expect(await pending, registering ? isNull : isFalse);
      expect(normalizer.calls, 0);
      await flush();
      if (registering) {
        expect(
          container.read(registrationPhotoControllerProvider).previewBytes,
          isNull,
        );
      } else {
        expect(
          container
              .read(machinePhotoUpdateControllerProvider(machine))
              .previewBytes,
          isNull,
        );
      }
    });
  }

  for (final registering in [true, false]) {
    test(
      '${registering ? '新規登録' : '既存機更新'}で一時写真送信中に退会すると写真と候補を引き継がない',
      () async {
        final Future<Object?> pending;
        if (registering) {
          container.listen(registrationPhotoControllerProvider, (_, _) {});
          pending = container
              .read(registrationPhotoControllerProvider.notifier)
              .captureNormalizeAndUpload();
        } else {
          final provider = machinePhotoUpdateControllerProvider(machine);
          container.listen(provider, (_, _) {});
          pending = container.read(provider.notifier).captureAndRecognize();
        }
        captured.pending.complete(Uint8List.fromList([1, 2, 3]));
        await flush();
        expect(upload.calls, 1);
        auth.switchTo(null);
        await flush();
        auth.switchTo('B');
        await flush();
        recognition.pending.complete(const AppResult.failure(UnknownFailure()));
        upload.pending.complete(
          const TemporaryRegistrationPhotoUpload(
            uploadId: 'fixture-A',
            objectPath: 'fixture-only',
          ),
        );
        expect(await pending, registering ? isNull : isFalse);
        expect(recognition.calls, 0);
        if (registering) {
          expect(
            container.read(registrationPhotoControllerProvider).previewBytes,
            isNull,
          );
        } else {
          expect(
            container
                .read(machinePhotoUpdateControllerProvider(machine))
                .previewBytes,
            isNull,
          );
        }
      },
    );
  }

  test('論理ゲストの端末では下書きを編集でき、撮影・認識・登録・更新の入出力は0件', () async {
    auth.switchTo(null);
    await flush();
    final reg = container.read(machineRegistrationControllerProvider.notifier);
    reg.setLocation(GeoCoordinate(latitude: 35, longitude: 139));
    reg.chooseLocationOnly();
    expect(
      container.read(machineRegistrationControllerProvider).draft.location,
      isNotNull,
    );
    captured.pending.complete(null);
    recognition.pending.complete(const AppResult.failure(UnknownFailure()));
    registration.pending.complete(const AppResult.failure(UnknownFailure()));
    products.pending.complete(const AppResult.failure(UnknownFailure()));
    expect(
      await container
          .read(registrationPhotoControllerProvider.notifier)
          .captureNormalizeAndUpload(),
      isNull,
    );
    final updatePhoto = machinePhotoUpdateControllerProvider(machine);
    container.listen(updatePhoto, (_, _) {});
    expect(
      await container.read(updatePhoto.notifier).captureAndRecognize(),
      isFalse,
    );
    await container
        .read(registrationPhotoRecognitionControllerProvider.notifier)
        .recognize('old-photo');
    expect(await reg.submit(), isFalse);
    final draft = MachineProductUpdateDraft(
      machineId: machine,
      temporaryPhotoUploadId: 'old-photo',
      operations: [
        MachineProductUpdateOperation.addConfirmed(
          productId: 'fixture-product',
          source: MachineProductUpdateSource.photo,
        ),
      ],
    );
    final manual = container.read(
      machineProductUpdateControllerProvider.notifier,
    );
    manual.begin(draft);
    expect(await manual.submit(), isFalse);
    final submit = machinePhotoUpdateSubmitControllerProvider(machine);
    container.listen(submit, (_, _) {});
    expect(await container.read(submit.notifier).submit(draft), isFalse);
    expect(
      await container
          .read(submit.notifier)
          .submit(
            MachineProductUpdateDraft(
              machineId: machine,
              temporaryPhotoUploadId: 'old-photo',
              operations: [],
            ),
          ),
      isFalse,
    );
    expect([
      captured.calls,
      recognition.calls,
      registration.calls,
      products.calls,
      photos.calls,
    ], everyElement(0));
  });

  test('旧写真の認識応答はログアウト後に同じUIDへ戻っても新しい候補を上書きしない', () async {
    container.listen(registrationPhotoRecognitionControllerProvider, (_, _) {});
    final notifier = container.read(
      registrationPhotoRecognitionControllerProvider.notifier,
    );
    final pending = notifier.recognize('photo-A');
    await flush();
    auth.switchTo(null);
    await flush();
    auth.switchTo('A');
    await flush();
    recognition.pending.complete(const AppResult.failure(UnknownFailure()));
    await pending;
    final current = container.read(
      registrationPhotoRecognitionControllerProvider,
    );
    expect(current.uploadId, isNull);
    expect(current.failureMessage, isNull);
  });

  test('Aで送信済みの登録完了はBの新規下書き・登録先に反映しない', () async {
    container.listen(machineRegistrationControllerProvider, (_, _) {});
    final notifier = container.read(
      machineRegistrationControllerProvider.notifier,
    );
    notifier.setLocation(GeoCoordinate(latitude: 35.3, longitude: 139.1));
    notifier.chooseLocationOnly();
    final oldId = container
        .read(machineRegistrationControllerProvider)
        .draft
        .requestId;
    final pending = notifier.submit();
    await flush();
    auth.switchTo('B');
    await flush();
    final current = container.read(machineRegistrationControllerProvider);
    expect(current.draft.requestId, isNot(oldId));
    expect(current.draft.location, isNull);
    notifier.setName('Bの登録');
    registration.pending.complete(
      AppResult.success(
        MachineRegistrationResult(machineId: machine, created: true),
      ),
    );
    expect(await pending, isFalse);
    expect(
      container.read(machineRegistrationControllerProvider).draft.name,
      'Bの登録',
    );
    expect(
      container.read(machineRegistrationControllerProvider).createdMachineId,
      isNull,
    );
  });

  for (final photo in [false, true]) {
    test('${photo ? '写真の2段階更新' : '手動更新'}の送信完了は別アカウントに引き継がない', () async {
      final draft = MachineProductUpdateDraft(
        machineId: machine,
        temporaryPhotoUploadId: photo ? 'photo-A' : null,
        operations: [
          MachineProductUpdateOperation.addConfirmed(
            productId: 'fixture-product',
            source: photo
                ? MachineProductUpdateSource.photo
                : MachineProductUpdateSource.manual,
          ),
        ],
      );
      final Future<bool> pending;
      if (photo) {
        final provider = machinePhotoUpdateSubmitControllerProvider(machine);
        container.listen(provider, (_, _) {});
        pending = container.read(provider.notifier).submit(draft);
      } else {
        container.listen(machineProductUpdateControllerProvider, (_, _) {});
        final update = container.read(
          machineProductUpdateControllerProvider.notifier,
        );
        update.begin(draft);
        pending = update.submit();
      }
      await flush();
      expect(products.calls, 1);
      auth.switchTo('B');
      products.pending.complete(
        AppResult.success(
          MachineProductUpdateResult(
            machineId: machine,
            updated: true,
            changedProductIds: ['fixture-product'],
          ),
        ),
      );
      expect(await pending, isFalse);
      expect(photos.calls, 0);
      await flush();
      if (photo) {
        expect(
          container
              .read(machinePhotoUpdateSubmitControllerProvider(machine))
              .draft,
          isNull,
        );
      } else {
        expect(
          container.read(machineProductUpdateControllerProvider).draft,
          isNull,
        );
      }
    });
  }
}

class _Captured extends Fake implements RegistrationPhotoCaptureSource {
  final pending = Completer<Uint8List?>();
  var calls = 0;
  @override
  Future<Uint8List?> capture() {
    calls++;
    return pending.future;
  }
}

class _Normalizer extends Fake implements RegistrationPhotoNormalizer {
  var calls = 0;
  @override
  Future<NormalizedRegistrationPhoto> normalize(Uint8List source) async {
    calls++;
    return NormalizedRegistrationPhoto(bytes: source, width: 1, height: 1);
  }
}

class _Upload extends Fake implements TemporaryRegistrationPhotoUploader {
  var calls = 0;
  final pending = Completer<TemporaryRegistrationPhotoUpload>();
  @override
  Future<TemporaryRegistrationPhotoUpload> upload({
    required String uploadId,
    required Uint8List jpegBytes,
  }) {
    calls++;
    return pending.future;
  }
}

class _Recognition extends Fake implements PhotoRecognitionRepository {
  var calls = 0;
  final pending = Completer<AppResult<PhotoRecognitionResult>>();
  @override
  Future<AppResult<PhotoRecognitionResult>> recognize({
    required String recognitionRequestId,
    required String uploadId,
  }) {
    calls++;
    return pending.future;
  }
}

class _Registration extends Fake implements MachineRegistrationRepository {
  var calls = 0;
  final pending = Completer<AppResult<MachineRegistrationResult>>();
  @override
  Future<AppResult<MachineRegistrationResult>> createVendingMachine(
    MachineRegistrationDraft draft,
  ) {
    calls++;
    return pending.future;
  }
}

class _ProductWrite extends Fake implements MachineProductUpdateRepository {
  int calls = 0;
  final pending = Completer<AppResult<MachineProductUpdateResult>>();
  @override
  Future<AppResult<MachineProductUpdateResult>> updateProducts({
    required String requestId,
    required MachineProductUpdateDraft draft,
  }) {
    calls++;
    return pending.future;
  }
}

class _PhotoWrite extends Fake implements MachinePhotoFinalizationRepository {
  int calls = 0;
  @override
  Future<AppResult<MachinePhotoFinalizationResult>> addPhoto({
    required String requestId,
    required VendingMachineId machineId,
    required String temporaryPhotoUploadId,
  }) async {
    calls++;
    return const AppResult.failure(UnknownFailure());
  }
}
