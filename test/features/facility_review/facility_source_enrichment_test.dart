import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/features/facility_review/presentation/facility_detail.dart';

void main() {
  testWidgets('施設リンクに項目別の出典を表示し機器の確認状態を保つ', (tester) async {
    final rows = File(
      'assets/external-candidates.ndjson',
    ).readAsLinesSync().map((line) => jsonDecode(line) as Map<String, dynamic>);
    final row = rows.singleWhere(
      (r) => r['facilityOfficialUrl'] == 'https://ioworld.jp',
    );
    await tester.pumpWidget(MaterialApp(home: FacilityDetail(row)));
    expect(find.text('施設単位の記録'), findsOneWidget);
    expect(find.text('販売商品は未確認です。'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.widgetWithText(TextButton, '施設公式サイト'),
      160,
    );
    await tester.scrollUntilVisible(find.text('施設情報の出典'), 160);
    expect(find.text('ISIL管理台帳 博物館'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('国立国会図書館 ISIL管理台帳（博物館）'), 160);
    expect(find.text('パブリックドメイン（提供者明記）'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('施設資料を開く'), 160);
    expect(find.text('施設資料の利用条件'), findsOneWidget);
  });
  testWidgets('設置事業者の契約資料を機器の運営・在庫と区別する', (tester) async {
    final records = File(
      'assets/external-candidates.ndjson',
    ).readAsLinesSync().map((line) => jsonDecode(line) as Map<String, dynamic>);
    final row = records.firstWhere((r) => r['operatorRole'] != null);
    await tester.pumpWidget(MaterialApp(home: FacilityDetail(row)));
    expect(find.text('原典は設置事業者の契約資料です。個々の自販機の位置と稼働状況は未確認です。'), findsOneWidget);
    expect(find.text('運営会社'), findsNothing);
    await tester.scrollUntilVisible(find.text('設置事業契約の相手方'), 150);
    expect(find.text(row['operator'] as String), findsOneWidget);
    await tester.scrollUntilVisible(find.text('設置事業者の契約資料'), 150);
    expect(find.text('設置事業者の契約資料'), findsOneWidget);
  });
  testWidgets('報告に記載された台数に時点を明示する', (tester) async {
    final records = File(
      'assets/external-candidates.ndjson',
    ).readAsLinesSync().map((line) => jsonDecode(line) as Map<String, dynamic>);
    final row = records.singleWhere((r) => r['reportedMachineCount'] != null);
    await tester.pumpWidget(MaterialApp(home: FacilityDetail(row)));
    expect(find.text('設置台数'), findsNothing);
    await tester.scrollUntilVisible(find.text('過去の報告台数'), 160);
    expect(find.text('2台（2026-03-31時点）'), findsOneWidget);
  });
}
