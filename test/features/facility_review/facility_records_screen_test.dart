import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/features/osm/presentation/v2_data_licenses_screen.dart';

class _FixtureBundle extends CachingAssetBundle {
  final String records = File(
    'assets/external-candidates.ndjson',
  ).readAsStringSync();

  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      key == 'assets/external-candidates.ndjson'
      ? SynchronousFuture(records)
      : super.loadString(key, cache: cache);

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);
}

void main() {
  testWidgets('出典画面から同一施設の別機と撮影時の商品を確認できる', (tester) async {
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: _FixtureBundle(),
        child: const MaterialApp(home: V2DataLicensesScreen()),
      ),
    );
    await tester.tap(find.byKey(const Key('externalInstallationRecords')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    final region = find.text('沖縄県');
    await tester.scrollUntilVisible(
      region,
      170,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(region.last);
    await tester.pumpAndSettle();
    final machine = find.text('海軍壕公園・壕入口案内右');
    await tester.scrollUntilVisible(
      machine,
      220,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('海軍壕公園・壕入口案内左'), findsOneWidget);
    await tester.tap(machine);
    await tester.pumpAndSettle();
    expect(find.text('自販機単位の記録'), findsOneWidget);
    expect(find.text('商品は撮影時の記録です。現在の在庫は未確認です。'), findsOneWidget);
    expect(find.bySemanticsLabel('原資料の自販機写真'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('海軍壕公園・壕入口案内右'), findsOneWidget);
  });

  testWidgets('県立長野図書館の異なる階を一覧から選べる', (tester) async {
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: _FixtureBundle(),
        child: const MaterialApp(home: V2DataLicensesScreen()),
      ),
    );
    await tester.tap(find.byKey(const Key('externalInstallationRecords')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    final nagano = find.text('長野県');
    await tester.scrollUntilVisible(
      nagano,
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(nagano.last);
    await tester.pumpAndSettle();
    for (final location in ['中2階フリースペース', '3階フリースペース']) {
      final listItem = find.textContaining(location);
      await tester.scrollUntilVisible(
        listItem,
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(listItem);
      await tester.pumpAndSettle();
      expect(find.text('県立長野図書館'), findsOneWidget);
      expect(find.text(location), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });
}
