import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:vending_app/core/result/app_result.dart';
import 'package:vending_app/features/auth/application/providers/auth_providers.dart';
import 'package:vending_app/features/auth/domain/entities/auth_session.dart';
import 'package:vending_app/features/home_map/presentation/v2_home_map_screen.dart';
import 'package:vending_app/features/location/application/providers/location_service_provider.dart';
import 'package:vending_app/features/location/domain/entities/app_location_permission.dart';
import 'package:vending_app/features/location/domain/entities/current_location.dart';
import 'package:vending_app/features/location/domain/services/location_service.dart';
import 'package:vending_app/features/osm/application/osm_map_controller.dart';
import 'package:vending_app/features/osm/data/osm_map_repository.dart';
import 'package:vending_app/features/product_master/data/fixtures/product_master_fixture.dart';
import 'package:vending_app/features/product_master/domain/entities/product_genre.dart';
import 'package:vending_app/features/product_search/application/genre_search_selection_controller.dart';
import 'package:vending_app/features/product_search/application/product_machine_search_controller.dart';
import 'package:vending_app/features/product_search/application/product_search_selection_controller.dart';
import 'package:vending_app/features/product_search/application/providers/machine_product_index_providers.dart';
import 'package:vending_app/features/product_search/domain/entities/machine_product_index_entry.dart';
import 'package:vending_app/features/product_search/domain/repositories/machine_product_index_repository.dart';
import 'package:vending_app/features/home_map/domain/value_objects/map_viewport_bounds.dart';
import 'package:vending_app/features/product_master/domain/value_objects/master_id.dart';

void main() {
  testWidgets(
    '商品・ジャンル解除でカメラを動かさずOSMピンを復帰する',
    (tester) async {
      final source = _SingleOsmPoint();
      final container = ProviderContainer(
        overrides: [
          authSessionChangesProvider.overrideWith(
            (_) => Stream.value(const GuestAuthSession()),
          ),
          locationServiceProvider.overrideWithValue(_FakeLocationService()),
          osmMapRepositoryProvider.overrideWithValue(OsmMapRepository(source)),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: V2HomeMapScreen(autoLocate: false)),
        ),
      );
      await tester.pumpAndSettle();
      // Supply a stationary controller through the real GoogleMap creation callback.
      tester.widget<GoogleMap>(find.byType(GoogleMap)).onMapCreated!(
        _StationaryMap(),
      );
      bool hasPoint() => tester
          .widget<GoogleMap>(find.byType(GoogleMap))
          .markers
          .any((m) => m.markerId.value == 'osm-test');
      final osm = container.read(osmMapControllerProvider.notifier);
      await osm.load(
        MapViewportBounds(
          south: 35.6630,
          west: 139.7153,
          north: 35.6634,
          east: 139.7159,
        ),
        16,
      );
      await tester.pump();
      expect(hasPoint(), isTrue);
      final originalReads = source.reads;
      for (final clear in ['clearSelectedProduct', 'clearSelectedGenre']) {
        if (clear == 'clearSelectedProduct') {
          container
              .read(productSearchSelectionControllerProvider.notifier)
              .select(ProductMasterFixture.products.first);
        } else {
          container
              .read(genreSearchSelectionControllerProvider.notifier)
              .select(ProductGenre.greenTea);
        }
        osm.suspend();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(hasPoint(), isFalse);
        await tester.tap(find.byKey(Key(clear)));
        await tester.pumpAndSettle();
        expect(hasPoint(), isTrue, reason: clear);
        expect(source.reads, originalReads, reason: '同じ範囲のOSMキャッシュを使用');
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets('商品検索0件時に範囲内0件案内を表示する', (WidgetTester tester) async {
    final boss = ProductMasterFixture.products.firstWhere(
      (product) => product.id.value == 'suntory_boss_black',
    );

    final container = ProviderContainer(
      overrides: [
        authSessionChangesProvider.overrideWith(
          (ref) => Stream<AuthSession>.value(const GuestAuthSession()),
        ),
        locationServiceProvider.overrideWithValue(_FakeLocationService()),
        machineProductIndexRepositoryProvider.overrideWithValue(
          _EmptyIndexRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);

    container
        .read(productSearchSelectionControllerProvider.notifier)
        .select(boss);

    await container
        .read(productMachineSearchControllerProvider.notifier)
        .search(
          productId: boss.id,
          viewport: MapViewportBounds(
            south: 35.6,
            west: 139.6,
            north: 35.8,
            east: 139.9,
          ),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: V2HomeMapScreen(
            autoLocate: false,
            mapBuilder: (_) =>
                const ColoredBox(key: Key('fakeMap'), color: Colors.white),
          ),
        ),
      ),
    );

    await tester.pump();

    expect(find.byKey(const Key('productMachineSearchEmpty')), findsOneWidget);
    expect(find.text('この範囲では「BOSS ブラック」が見つかりませんでした'), findsOneWidget);
  });
}

final class _EmptyIndexRepository implements MachineProductIndexRepository {
  @override
  Future<AppResult<List<MachineProductIndexEntry>>> findByProductInViewport({
    required ProductId productId,
    required MapViewportBounds viewport,
  }) async {
    return const AppResult<List<MachineProductIndexEntry>>.success(
      <MachineProductIndexEntry>[],
    );
  }
}

final class _FakeLocationService implements LocationService {
  @override
  Future<AppLocationPermission> checkPermission() async {
    return AppLocationPermission.whileInUse;
  }

  @override
  Future<AppResult<CurrentLocation>> getCurrentLocation() async {
    return AppResult<CurrentLocation>.success(
      CurrentLocation(
        latitude: 35.68,
        longitude: 139.76,
        accuracyMeters: 10,
        capturedAt: DateTime.utc(2026, 8, 7),
      ),
    );
  }

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;

  @override
  Future<AppLocationPermission> requestPermission() async {
    return AppLocationPermission.whileInUse;
  }
}

final class _SingleOsmPoint extends Fake implements OsmMapSource {
  int reads = 0;
  @override
  Future<List<OsmMapPoint>> fetchPoints({
    required String geohashPrefix,
    required int limit,
  }) async {
    reads++;
    return const [
      OsmMapPoint(sourceId: 'test', latitude: 35.6632, longitude: 139.7155),
    ];
  }
}

final class _StationaryMap extends Fake implements GoogleMapController {
  @override
  Future<LatLngBounds> getVisibleRegion() async => LatLngBounds(
    southwest: const LatLng(35.6630, 139.7153),
    northeast: const LatLng(35.6634, 139.7159),
  );
  @override
  Future<double> getZoomLevel() async => 16;
  @override
  void dispose() {}
}
