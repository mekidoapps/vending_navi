import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../vending_machine/presentation/open_machine_directions.dart';
import '../application/osm_map_controller.dart';
import '../data/osm_map_repository.dart';
import 'v2_osm_machine_source_label.dart';

/// Read-only OSM detail. Native product/photo/update flows are not available.
class V2OsmMachineDetailScreen extends ConsumerStatefulWidget {
  const V2OsmMachineDetailScreen({required this.sourceId, super.key});

  final String sourceId;

  @override
  ConsumerState<V2OsmMachineDetailScreen> createState() =>
      _V2OsmMachineDetailScreenState();
}

class _V2OsmMachineDetailScreenState
    extends ConsumerState<V2OsmMachineDetailScreen> {
  late Future<OsmMapPoint?> _point;

  @override
  void initState() {
    super.initState();
    _point = ref.read(osmMapRepositoryProvider).getPoint(widget.sourceId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('自販機の位置情報')),
      body: FutureBuilder<OsmMapPoint?>(
        future: _point,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('位置情報を再読み込み'),
                onPressed: () => setState(() {
                  _point = ref
                      .read(osmMapRepositoryProvider)
                      .getPoint(widget.sourceId);
                }),
              ),
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final point = snapshot.data;
          if (point == null) {
            return const Center(child: Text('位置情報がありません'));
          }
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final hasFacts =
              point.manufacturer != null ||
              point.indoor != null ||
              point.electronicMoney != null ||
              point.surveyDate != null;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xffeef7f0),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xffcce2d2)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.layers_outlined,
                          size: 18,
                          color: Color(0xff397154),
                        ),
                        SizedBox(width: 6),
                        Text(
                          'OpenStreetMap',
                          style: TextStyle(
                            color: Color(0xff397154),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      point.brand ?? '飲料自販機',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (point.operator != null) Text('運営者　${point.operator}'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                color: const Color(0xfffff6e7),
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: Color(0xffead9b5)),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    leading: Icon(
                      Icons.inventory_2_outlined,
                      color: Color(0xff895e29),
                    ),
                    title: Text(
                      '商品は未確認',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text('設置場所が登録されています。販売商品・在庫は現地でご確認ください。'),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (hasFacts)
                Container(
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border.all(color: scheme.outlineVariant),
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
                      if (point.manufacturer case final manufacturer?)
                        _OsmFact(
                          Icons.precision_manufacturing_outlined,
                          '筐体メーカー　$manufacturer',
                        ),
                      if (point.indoor case final indoor?)
                        _OsmFact(Icons.place_outlined, indoor ? '屋内' : '屋外'),
                      if (point.electronicMoney case final supported?)
                        _OsmFact(
                          Icons.payment,
                          supported ? '電子マネー対応の記録あり' : '電子マネー非対応の記録あり',
                        ),
                      if (point.surveyDate case final date?)
                        _OsmFact(Icons.event_outlined, 'OSMの現地確認日　$date'),
                    ],
                  ),
                ),
              FilledButton.icon(
                onPressed: () => openMachineDirections(
                  context,
                  ref,
                  latitude: point.latitude,
                  longitude: point.longitude,
                ),
                icon: const Icon(Icons.directions_walk_rounded),
                label: const Text('ここまでの経路を見る'),
              ),
              const SizedBox(height: 12),
              const V2OsmMachineSourceLabel(),
            ],
          );
        },
      ),
    );
  }
}

class _OsmFact extends StatelessWidget {
  const _OsmFact(this.icon, this.label);
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(label)),
      ],
    ),
  );
}
