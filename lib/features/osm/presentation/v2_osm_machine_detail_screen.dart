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
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                point.brand ?? '飲料自販機',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (point.operator != null) Text('運営者　${point.operator}'),
              const SizedBox(height: 16),
              Card(
                child: const ListTile(
                  leading: Icon(Icons.location_on_outlined),
                  title: Text('商品は未確認'),
                  subtitle: Text('設置場所が登録されています。販売商品・在庫は現地でご確認ください。'),
                ),
              ),
              const SizedBox(height: 12),
              if (point.manufacturer case final manufacturer?)
                ListTile(
                  leading: const Icon(Icons.precision_manufacturing_outlined),
                  title: Text('筐体メーカー　$manufacturer'),
                ),
              if (point.indoor case final indoor?)
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(indoor ? '屋内' : '屋外'),
                ),
              if (point.electronicMoney case final supported?)
                ListTile(
                  leading: const Icon(Icons.payment),
                  title: Text(supported ? '電子マネー対応の記録あり' : '電子マネー非対応の記録あり'),
                ),
              if (point.surveyDate case final date?)
                ListTile(
                  leading: const Icon(Icons.event_outlined),
                  title: Text('OSMの現地確認日　$date'),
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
