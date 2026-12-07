import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/app/router/app_router.dart';
import 'package:vending_app/app/router/entry_mode.dart';

import 'package:vending_app/core/result/app_result.dart';
import 'package:vending_app/features/auth/application/providers/auth_providers.dart';
import 'package:vending_app/features/machine_update/application/machine_photo_update_controller.dart';
import 'package:vending_app/features/machine_update/application/machine_photo_update_state.dart';
import 'package:vending_app/features/machine_update/application/providers/machine_photo_update_submit_providers.dart';
import 'package:vending_app/features/machine_update/application/providers/machine_product_update_providers.dart';
import 'package:vending_app/features/machine_update/domain/models/machine_photo_finalization_result.dart';
import 'package:vending_app/features/machine_update/domain/models/machine_product_update_draft.dart';
import 'package:vending_app/features/machine_update/domain/models/machine_product_update_result.dart';
import 'package:vending_app/features/machine_update/domain/repositories/machine_photo_finalization_repository.dart';
import 'package:vending_app/features/machine_update/domain/repositories/machine_product_update_repository.dart';
import 'package:vending_app/features/product_master/data/fixtures/product_master_fixture.dart';
import 'package:vending_app/features/ugc_terms/presentation/ugc_terms_gate.dart';
import 'package:vending_app/features/vending_machine/application/models/vending_machine_detail_data.dart';
import 'package:vending_app/features/vending_machine/application/providers/vending_machine_detail_providers.dart';
import 'package:vending_app/features/vending_machine/domain/entities/vending_machine.dart';
import 'package:vending_app/features/vending_machine/domain/entities/vending_machine_enums.dart';
import 'package:vending_app/features/vending_machine/domain/value_objects/geo_coordinate.dart';
import 'package:vending_app/features/vending_machine/domain/value_objects/vending_machine_id.dart';

import '../../support/session_test_auth.dart';

void main() {
  testWidgets('更新メニューの写真候補を確認し、戻っても選択を保ち、同じ自販機に保存する', (tester) async {
    final machineId = VendingMachineId.parse('machine_photo_target');
    const uploadId = 'temporary-photo-for-existing-machine';
    final product = ProductMasterFixture.products.first;
    final detail = _detailFor(machineId);
    final writes = _PhotoUpdateWrites();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(SessionTestAuth()),
        vendingMachineDetailProvider(
          machineId,
        ).overrideWithValue(AsyncData(AppResult.success(detail))),
        // Capture/upload/recognition have already completed; selections still belong to the real controller.
        machinePhotoUpdateControllerProvider(machineId).overrideWithBuild(
          (_, _) => MachinePhotoUpdateState(
            stage: MachinePhotoUpdateStage.ready,
            uploadId: uploadId,
            products: [product],
            aiProductCandidateIds: [product.id.value],
          ),
        ),
        machineProductUpdateRepositoryProvider.overrideWithValue(writes),
        machinePhotoFinalizationRepositoryProvider.overrideWithValue(writes),
        ugcTermsConsentServiceProvider.overrideWithValue(_AcceptedTerms()),
      ],
    );
    addTearDown(container.dispose);
    final observed = container.listen(
      machinePhotoUpdateControllerProvider(machineId),
      (_, _) {},
    );
    addTearDown(observed.close);
    final router = createAppRouter(
      entryMode: AppEntryMode.v2,
      v2Builder: (_) => const Scaffold(),
      machineDetailBuilder: (_, id) =>
          Scaffold(body: Text('detail:${id.value}')),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    router.go('/v2/machines/${machineId.value}/update');
    await tester.pumpAndSettle();

    Future<void> press(Finder target) async {
      await tester.scrollUntilVisible(target, 300);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await press(find.byKey(const Key('photoProductUpdateMenuItem')));
    final candidate = find.byKey(Key('photoCandidate_${product.id.value}'));
    await press(candidate);
    final review = find.byKey(const Key('photoUpdateReviewButton'));
    await tester.scrollUntilVisible(review, 300);
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(review).onPressed,
      isNotNull,
      reason: '候補が準備できた既存機の写真更新は正式ルートから確認に進める',
    );
    await press(review);
    expect(find.byKey(Key('photoReview_${product.id.value}')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(candidate, -300);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(candidate).value, isTrue);
    expect(
      container.read(machinePhotoUpdateControllerProvider(machineId)).uploadId,
      uploadId,
    );
    expect(writes.productDrafts, isEmpty);
    expect(writes.photos, isEmpty);

    await press(review);
    await press(find.byKey(const Key('submitMachinePhotoUpdateButton')));
    final submitted = writes.productDrafts.single;
    expect(submitted.machineId, machineId);
    expect(submitted.operations.single.productId, product.id.value);
    expect(submitted.temporaryPhotoUploadId, uploadId);
    expect(writes.photos, [(machineId, uploadId)]);
    expect(find.text('detail:${machineId.value}'), findsOneWidget);
    expect(
      container.read(machinePhotoUpdateControllerProvider(machineId)).stage,
      MachinePhotoUpdateStage.idle,
    );
  });

  testWidgets('Aの写真更新を中断してBに移動するとAの撮影内容を表示しない', (tester) async {
    final firstId = VendingMachineId.parse('machine_photo_a');
    final secondId = VendingMachineId.parse('machine_photo_b');
    final product = ProductMasterFixture.products.first;
    final router = createAppRouter(
      entryMode: AppEntryMode.v2,
      v2Builder: (_) => const Scaffold(),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(SessionTestAuth()),
          for (final id in [firstId, secondId])
            vendingMachineDetailProvider(
              id,
            ).overrideWithValue(AsyncData(AppResult.success(_detailFor(id)))),
          machinePhotoUpdateControllerProvider(firstId).overrideWithBuild(
            (_, _) => MachinePhotoUpdateState(
              stage: MachinePhotoUpdateStage.ready,
              uploadId: 'photo-for-A',
              products: [product],
              aiProductCandidateIds: [product.id.value],
              selectedProductIds: {product.id.value},
            ),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    router.go('/v2/machines/${firstId.value}/update');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('photoProductUpdateMenuItem')));
    await tester.pumpAndSettle();
    final candidate = find.byKey(Key('photoCandidate_${product.id.value}'));
    await tester.scrollUntilVisible(candidate, 300);
    expect(tester.widget<CheckboxListTile>(candidate).value, isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    router.go('/v2/machines/${secondId.value}/update');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('photoProductUpdateMenuItem')));
    await tester.pumpAndSettle();
    expect(find.text('カメラで撮影'), findsOneWidget, reason: 'Bは撮影前の状態で開く');
    expect(find.text('AI候補を確認'), findsNothing);
    router.go('/v2/machines/${secondId.value}/update/photo/confirm');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('submitMachinePhotoUpdateButton')),
      findsNothing,
    );
    expect(find.text('更新内容を表示できません'), findsOneWidget);
  });
  testWidgets('v2写真更新routeからmachineIdを受け取れる', (WidgetTester tester) async {
    final router = createAppRouter(
      entryMode: AppEntryMode.v2,
      v2Builder: (_) => const Scaffold(body: Text('home')),
      photoProductUpdateBuilder: (_, machineId) =>
          Scaffold(body: Text('photo-update:${machineId.value}')),
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    router.go('/v2/machines/machine_001/update/photo');
    await tester.pumpAndSettle();

    expect(find.text('photo-update:machine_001'), findsOneWidget);
  });

  testWidgets('不正machineIdの写真更新routeはroute error画面にする', (
    WidgetTester tester,
  ) async {
    final router = createAppRouter(
      entryMode: AppEntryMode.v2,
      v2Builder: (_) => const Scaffold(body: Text('home')),
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    router.go('/v2/machines/a%2Fb/update/photo');
    await tester.pumpAndSettle();

    expect(find.text('画面を表示できませんでした'), findsOneWidget);
  });
}

class _PhotoUpdateWrites
    implements
        MachineProductUpdateRepository,
        MachinePhotoFinalizationRepository {
  final productDrafts = <MachineProductUpdateDraft>[];
  final photos = <(VendingMachineId, String)>[];
  @override
  Future<AppResult<MachineProductUpdateResult>> updateProducts({
    required String requestId,
    required MachineProductUpdateDraft draft,
  }) async {
    productDrafts.add(draft);
    return AppResult.success(
      MachineProductUpdateResult(
        machineId: draft.machineId,
        updated: true,
        changedProductIds: draft.operations
            .map((operation) => operation.productId)
            .toList(),
      ),
    );
  }

  @override
  Future<AppResult<MachinePhotoFinalizationResult>> addPhoto({
    required String requestId,
    required VendingMachineId machineId,
    required String temporaryPhotoUploadId,
  }) async {
    photos.add((machineId, temporaryPhotoUploadId));
    return AppResult.success(
      MachinePhotoFinalizationResult(
        machineId: machineId,
        photoId: 'added-photo',
        added: true,
        primaryPhotoChanged: false,
      ),
    );
  }
}

class _AcceptedTerms implements UgcTermsConsentService {
  @override
  Future<bool> hasAcceptedCurrentTerms() async => true;
  @override
  Future<void> acceptCurrentTerms() async {}
}

VendingMachineDetailData _detailFor(VendingMachineId machineId) =>
    VendingMachineDetailData(
      machine: VendingMachine(
        id: machineId,
        schemaVersion: 2,
        name: '写真更新の対象機',
        manufacturerStatus: ManufacturerStatus.unknown,
        location: GeoCoordinate(latitude: 35, longitude: 139),
        installationType: InstallationType.outdoor,
        status: VendingMachineStatus.active,
      ),
      products: const [],
      manufacturerName: '不明',
    );
