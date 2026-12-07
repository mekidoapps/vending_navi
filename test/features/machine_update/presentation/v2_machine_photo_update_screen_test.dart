import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vending_app/features/auth/application/providers/auth_providers.dart';
import 'package:vending_app/features/machine_registration/application/providers/machine_registration_providers.dart';
import 'package:vending_app/features/machine_registration/domain/services/registration_photo_capture_source.dart';
import 'package:vending_app/features/machine_update/presentation/v2_machine_photo_update_screen.dart';
import 'package:vending_app/features/vending_machine/domain/value_objects/vending_machine_id.dart';

import '../../../support/session_test_auth.dart';

void main() {
  testWidgets('写真更新画面はAIが自動確定しないことを表示する', (tester) async {
    final machineId = VendingMachineId.tryParse('machine-test-001')!;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(SessionTestAuth()),
        ],
        child: MaterialApp(
          home: V2MachinePhotoUpdateScreen(machineId: machineId),
        ),
      ),
    );

    expect(find.text('写真から商品情報を更新'), findsOneWidget);
    expect(find.text('今の自販機を撮影してください'), findsOneWidget);
    expect(find.textContaining('AIの結果だけでは自動更新しません'), findsOneWidget);
    expect(
      find.byKey(const Key('machinePhotoUpdateCaptureButton')),
      findsOneWidget,
    );
    expect(find.text('カメラで撮影'), findsOneWidget);
  });

  for (final action in ['cancel', 'dismiss']) {
    testWidgets('$action does not start the camera or upload', (tester) async {
      final camera = _CountingCamera();
      await _openCaptureConsent(tester, camera);
      expect(find.textContaining('Firebase Storage'), findsOneWidget);
      expect(find.textContaining('Google CloudのVertex AI'), findsOneWidget);
      expect(camera.calls, 0);

      if (action == 'cancel') {
        await tester.tap(
          find.byKey(const Key('machinePhotoUpdateConsentCancel')),
        );
      } else {
        await tester.tapAt(const Offset(4, 4));
      }
      await tester.pumpAndSettle();

      expect(camera.calls, 0);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('カメラで撮影'), findsOneWidget);
    });
  }

  testWidgets('機器を切り替えた後は元の撮影同意を引き継がない', (tester) async {
    final camera = _CountingCamera();
    final target = ValueNotifier(VendingMachineId.parse('machine-first'));
    addTearDown(target.dispose);
    await _openCaptureConsent(
      tester,
      camera,
      home: ValueListenableBuilder<VendingMachineId>(
        valueListenable: target,
        builder: (_, machineId, _) =>
            V2MachinePhotoUpdateScreen(machineId: machineId),
      ),
    );
    target.value = VendingMachineId.parse('machine-second');
    await tester.pump();
    final agree = find.byKey(const Key('machinePhotoUpdateConsentAgree'));
    await tester.tap(agree);
    await tester.pumpAndSettle();
    expect(camera.calls, 0);

    final capture = find.byKey(const Key('machinePhotoUpdateCaptureButton'));
    await tester.ensureVisible(capture);
    await tester.tap(capture);
    await tester.pumpAndSettle();
    await tester.tap(agree);
    await tester.pumpAndSettle();
    expect(camera.calls, 1);
  });

  testWidgets('Aの同意ダイアログをBで確定してもカメラを開かない', (tester) async {
    final auth = SessionTestAuth('A');
    addTearDown(auth.close);
    final camera = _CountingCamera();
    await _openCaptureConsent(tester, camera, auth: auth);
    auth.switchTo('B');
    await tester.tap(find.byKey(const Key('machinePhotoUpdateConsentAgree')));
    await tester.pumpAndSettle();
    expect(camera.calls, 0);
  });

  testWidgets('explicit consent starts the camera once', (tester) async {
    final camera = _CountingCamera();
    await _openCaptureConsent(tester, camera);
    expect(camera.calls, 0);

    final agree = find.byKey(const Key('machinePhotoUpdateConsentAgree'));
    final onAgree = tester.widget<FilledButton>(agree).onPressed!;
    onAgree();
    onAgree();
    await tester.pumpAndSettle();

    expect(camera.calls, 1);
    expect(find.byType(AlertDialog), findsNothing);
  });
}

Future<void> _openCaptureConsent(
  WidgetTester tester,
  _CountingCamera camera, {
  Widget? home,
  SessionTestAuth? auth,
}) async {
  final machineId = VendingMachineId.tryParse('machine-test-001')!;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth ?? SessionTestAuth()),
        registrationPhotoCaptureSourceProvider.overrideWithValue(camera),
      ],
      child: MaterialApp(
        home: home ?? V2MachinePhotoUpdateScreen(machineId: machineId),
      ),
    ),
  );
  final capture = find.byKey(const Key('machinePhotoUpdateCaptureButton'));
  await tester.ensureVisible(capture);
  await tester.tap(capture);
  await tester.pumpAndSettle();
}

final class _CountingCamera implements RegistrationPhotoCaptureSource {
  int calls = 0;

  @override
  Future<Uint8List?> capture() async {
    calls++;
    return null;
  }
}
