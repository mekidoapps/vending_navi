import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

String? displayText(dynamic value) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  if (value is num) return value.toString();
  return null;
}

String placeName(Map<String, dynamic> row) =>
    displayText(row['facility']) ??
    displayText(row['installationPlace']) ??
    displayText(row['address']) ??
    '自販機の設置記録';

String area(Map<String, dynamic> row) => [
  displayText(row['prefecture']),
  displayText(row['city']),
].whereType<String>().join(' ');

String facilityListLocation(Map<String, dynamic> row) {
  final location = displayText(row['installationPlace']);
  final region = area(row);
  if (location == null || placeName(row).contains(location)) return region;
  return [region, location].where((text) => text.isNotEmpty).join(' · ');
}

String placeLabel(Map<String, dynamic> row) =>
    row['A'] == true ? '自販機単位の記録' : '施設単位の記録';

class FacilityDetail extends StatelessWidget {
  const FacilityDetail(this.row, {super.key});
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = row;
    final product = data['D'] == true ? data['products'] : null;
    final prices = data['D'] == true ? data['priceObservations'] : null;
    final priceLabels = prices is Map
        ? prices.entries
              .where(
                (e) =>
                    product is List &&
                    product.contains(e.key) &&
                    e.value is int,
              )
              .map((e) => '${e.key} ${e.value}円')
              .join('、')
        : null;
    final sourceDateLabel = switch (data['dateKind']) {
      'resource_modified' || 'source_page_updated' => '資料更新日',
      'notice_publication' => '公告日',
      'source_row_updated' => '原資料の行更新日',
      'source_filename_month' => '資料ファイルの年月',
      '運用一覧の基準日' => '運用一覧の基準日',
      _ => '資料時点',
    };
    final otherSources = data['supplementarySources'];
    final enrichmentSources = data['enrichmentSources'];
    final values = <String, String?>{
      '所在地':
          displayText(data['address']) ??
          displayText(data['facilityAddress']) ??
          displayText(area(data)),
      if (data['facilityCoordinates'] is Map) '施設の位置': '原資料に施設の代表座標があります。',
      '設置場所': displayText(data['installationPlace']),
      '現地確認日': displayText(data['surveyDate']),
      if (data['reportedMachineCount'] is int &&
          data['countReportingDate'] is String)
        '過去の報告台数':
            '${data['reportedMachineCount']}台（${data['countReportingDate']}時点）',
      '設置台数': data['machineCount'] is int ? '${data['machineCount']}台' : null,
      if (data['C'] == true) ...{
        'ブランド': displayText(data['brand']),
        (data['operatorRole'] == null ? '運営会社' : '設置事業契約の相手方'): displayText(
          data['operator'],
        ),
      },
      '設置実績の対象期間': displayText(
        data['installationEvidencePeriod'],
      )?.replaceAll('/', ' ～ '),
      '契約の対象期間・役割': displayText(data['operatorRole']),
      'メーカー（原典表記）': displayText(data['manufacturer']),
      '設置環境': data['indoor'] is bool
          ? (data['indoor'] ? '屋内' : '屋外')
          : displayText(data['indoor']),
      '自販機の利用可能時間': displayText(data['hours']),
      '施設の開館時間': displayText(data['facilityHours']),
      '利用条件': displayText(data['accessNote']),
      '一般の利用可否': displayText(data['publicAccess']),
      '設置協力企業': displayText(data['cooperatingCompany']),
      '決済': data['cashless'] == true
          ? 'キャッシュレス対応の記録あり'
          : displayText(data['cashless']),
      '災害時': data['disasterResponse'] == true
          ? '災害対応型'
          : displayText(data['disasterResponse']),
      if (product != null)
        (data['photoAsset'] != null ? '撮影時の商品' : '資料時点の商品'): product is List
            ? displayText(product.whereType<String>().join('、'))
            : displayText(product),
      '撮影時の表示価格': displayText(priceLabels),
    };
    return Scaffold(
      appBar: AppBar(title: const Text('設置資料の詳細')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(17),
            decoration: BoxDecoration(
              color: const Color(0xffedf5f8),
              border: Border.all(color: const Color(0xffd4e4ed)),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      data['A'] == true
                          ? Icons.local_drink_outlined
                          : Icons.apartment_outlined,
                      size: 19,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        placeLabel(data),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  placeName(data),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  data['A'] == true
                      ? (data['coordinateKind'] == 'machine'
                            ? '原典に自販機の設置位置があります。'
                            : '原典で個々の自販機を特定できます。')
                      : data['operatorRole'] != null
                      ? '原典は設置事業者の契約資料です。個々の自販機の位置と稼働状況は未確認です。'
                      : '原典にこの施設への設置記載があります。個々の自販機の位置は未特定です。',
                ),
              ],
            ),
          ),
          if (data['D'] != true)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xfffff6e7),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xffead9b5)),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.inventory_2_outlined,
                    color: Color(0xff895e29),
                    size: 20,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '販売商品は未確認です。',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          if (data['photoAsset'] case final String asset) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                asset,
                width: double.infinity,
                height: 210,
                fit: BoxFit.contain,
                semanticLabel: '原資料の自販機写真',
                errorBuilder: (_, _, _) => const SizedBox(
                  height: 100,
                  child: Center(child: Text('写真を表示できませんでした')),
                ),
              ),
            ),
            if (displayText(data['observedAt']) case final date?)
              Text('撮影日　$date'),
            Text(
              '${data['photoAuthor']}　${data['license']}（縮小表示）',
              style: theme.textTheme.bodySmall,
            ),
            if (data['D'] == true) const Text('商品は撮影時の記録です。現在の在庫は未確認です。'),
          ],
          if (values.values.any((v) => v != null))
            Container(
              margin: const EdgeInsets.only(top: 16, bottom: 12),
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border.all(color: theme.colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '設置情報',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final item in values.entries)
                    if (item.value != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 2,
                              child: Text(
                                item.key,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(flex: 4, child: Text(item.value!)),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          if (displayText(data['facilityOfficialUrl']) case final url?)
            Align(
              alignment: Alignment.centerLeft,
              child: _ReferenceButton(url: url, label: '施設公式サイト'),
            ),
          const Divider(),
          Text('出典', style: theme.textTheme.titleMedium),
          if (displayText(data['date']) case final value?)
            Text('$sourceDateLabel　$value'),
          if (displayText(data['agreementMonth']) case final month?)
            Text('協定年月　$month'),
          if (displayText(data['operatorSourceDate']) case final date?)
            Text('設置事業者の資料日　$date'),
          if (data['sourceUpdatedAt'] != data['date'])
            if (displayText(data['sourceUpdatedAt']) case final date?)
              Text('資料更新日　$date'),
          if (displayText(data['source']) case final value?) Text(value),
          if (data['source'] != data['attribution'])
            if (displayText(data['attribution']) case final value?) Text(value),
          if (displayText(data['license']) case final value?)
            Text('利用条件　$value'),
          const Text('原資料の設置情報を抽出・整理して表示しています。'),
          Wrap(
            spacing: 12,
            children: [
              _ReferenceButton(url: data['sourceUrl'], label: '原資料を開く'),
              if (displayText(data['operatorEvidenceUrl']) case final url?)
                _ReferenceButton(url: url, label: '設置事業者の契約資料'),
              if (otherSources is List)
                for (final url in otherSources.whereType<String>())
                  _ReferenceButton(url: url, label: '関連資料を開く'),
              if (displayText(data['licenseUrl']) case final url?)
                _ReferenceButton(url: url, label: '利用条件を開く'),
            ],
          ),
          if (enrichmentSources is List)
            for (final entry in enrichmentSources.whereType<Map>())
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(),
                  Text('施設情報の出典', style: theme.textTheme.titleMedium),
                  if (entry['fields'] is List)
                    Text(
                      (entry['fields'] as List)
                          .map(
                            (f) => const {
                              'facility': '施設名',
                              'address': '住所',
                              'city': '市区町村',
                              'prefecture': '都道府県',
                              'facilityOfficialUrl': '施設公式サイト',
                              'facilityAddress': '施設の所在地',
                              'facilityCoordinates': '施設の代表座標',
                            }[f],
                          )
                          .whereType<String>()
                          .join('・'),
                    ),
                  if (displayText(entry['title']) case final title?)
                    Text(title),
                  if (entry['title'] != entry['attribution'])
                    if (displayText(entry['attribution']) case final credit?)
                      Text(credit),
                  if (displayText(entry['license']) case final term?)
                    Text(term),
                  if (displayText(entry['change']) case final change?)
                    Text(change),
                  if (displayText(entry['conditions']) case final text?)
                    Text(text),
                  Wrap(
                    spacing: 12,
                    children: [
                      if (displayText(entry['sourceUrl']) case final url?)
                        _ReferenceButton(url: url, label: '施設資料を開く'),
                      if (displayText(entry['licenseUrl']) case final url?)
                        _ReferenceButton(url: url, label: '施設資料の利用条件'),
                    ],
                  ),
                ],
              ),
        ],
      ),
    );
  }
}

class _ReferenceButton extends StatelessWidget {
  const _ReferenceButton({required this.url, required this.label});
  final String url;
  final String label;
  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      icon: const Icon(Icons.open_in_new),
      label: Text(label),
      onPressed: () async {
        final uri = Uri.tryParse(url);
        final ok =
            uri != null &&
            ['https', 'http'].contains(uri.scheme) &&
            await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!ok && context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('リンクを開けませんでした')));
        }
      },
    );
  }
}
