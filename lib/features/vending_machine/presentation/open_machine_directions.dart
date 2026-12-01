import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/providers/external_map_service_provider.dart';

Future<void> openMachineDirections(
  BuildContext context,
  WidgetRef ref, {
  required double latitude,
  required double longitude,
}) async {
  var useAppleMaps = false;
  if (ref.read(appleMapsAvailableProvider)) {
    final choice = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('徒歩経路を開くアプリ'),
            ),
            ListTile(
              key: const Key('chooseAppleMaps'),
              leading: const Icon(Icons.map_outlined),
              title: const Text('Appleマップ'),
              onTap: () => Navigator.pop(sheetContext, true),
            ),
            ListTile(
              key: const Key('chooseGoogleMaps'),
              leading: const Icon(Icons.map_outlined),
              title: const Text('Google Maps'),
              onTap: () => Navigator.pop(sheetContext, false),
            ),
            TextButton(
              onPressed: () => Navigator.pop(sheetContext),
              child: const Text('キャンセル'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    useAppleMaps = choice;
  }
  final opened = await ref
      .read(
        useAppleMaps
            ? appleExternalMapServiceProvider
            : externalMapServiceProvider,
      )
      .openWalkingDirections(latitude: latitude, longitude: longitude);

  if (!context.mounted || opened) {
    return;
  }

  ScaffoldMessenger.of(
    context,
  ).showSnackBar(const SnackBar(content: Text('地図アプリを開けませんでした')));
}
