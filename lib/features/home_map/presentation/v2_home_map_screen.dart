import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/v2_color_tokens.dart';
import '../../../app/theme/v2_radius.dart';
import '../../../app/theme/v2_shadows.dart';
import '../../../app/theme/v2_spacing.dart';
import '../../../app/theme/v2_theme.dart';
import '../../../core/ui/badges/v2_status_badge.dart';
import '../../../core/ui/buttons/v2_map_action_button.dart';
import '../../../app/router/app_route.dart';
import '../../auth/application/auth_required_action_runner.dart';
import '../../auth/application/providers/auth_action_gate_provider.dart';
import '../../auth/presentation/v2_login_required_sheet.dart';
import '../../content_blocking/application/blocked_content_state.dart';
import '../../favorite_products/application/favorite_products_controller.dart';
import '../../favorite_products/application/favorite_products_state.dart';
import '../../location/application/current_location_controller.dart';
import '../../product_master/domain/entities/product.dart';
import '../../product_master/domain/entities/product_genre.dart';
import '../../product_search/application/genre_machine_search_controller.dart';
import '../../product_search/application/genre_machine_search_state.dart';
import '../../product_search/application/genre_search_map_filter.dart';
import '../../product_search/application/genre_search_selection_controller.dart';
import '../../product_search/application/product_machine_search_controller.dart';
import '../../product_search/application/product_machine_search_state.dart';
import '../../product_search/application/product_search_map_filter.dart';
import '../../product_search/application/product_search_controller.dart';
import '../../product_search/application/product_search_selection_controller.dart';
import '../../product_search/presentation/v2_product_search_panel.dart';
import '../../product_search/presentation/v2_selected_genre_label.dart';
import '../../product_search/presentation/v2_selected_product_label.dart';
import '../../location/application/current_location_state.dart';
import '../../location/domain/entities/current_location.dart';
import '../../osm/presentation/osm_license_links.dart';
import '../../osm/application/osm_map_controller.dart';
import '../../osm/data/osm_map_repository.dart';
import '../../vending_machine/application/providers/vending_machine_detail_providers.dart';
import '../../vending_machine/domain/entities/vending_machine.dart';
import '../../vending_machine/domain/value_objects/vending_machine_id.dart';
import '../application/vending_machine_map_controller.dart';
import '../application/vending_machine_map_state.dart';
import '../domain/value_objects/map_viewport_bounds.dart';
import 'genre_search_marker_kind_resolver.dart';
import 'product_search_marker_kind_resolver.dart';
import 'vending_machine_map_block_filter.dart';
import 'vending_machine_marker_kind.dart';
import 'vending_map_pin_art.dart';
import 'v2_map_header.dart';

typedef V2HomeMapBuilder = Widget Function(BuildContext context);
typedef V2AuthenticationRequester = Future<bool> Function();

class V2HomeMapScreen extends ConsumerStatefulWidget {
  const V2HomeMapScreen({
    super.key,
    this.mapBuilder,
    this.autoLocate = true,
    this.onSearchPressed,
    this.onRegisterPressed,
    this.authenticationRequester,
    this.onProfilePressed,
    this.onMachineDetailPressed,
    this.enableUserFeatures = false,
  });

  /// Test/preview seam. Production leaves this null and renders GoogleMap.
  final V2HomeMapBuilder? mapBuilder;

  final bool autoLocate;
  final VoidCallback? onSearchPressed;
  final VoidCallback? onRegisterPressed;

  /// Test/preview seam. Production uses the v2 login-required sheet
  /// followed by the named email/Google auth route.
  final V2AuthenticationRequester? authenticationRequester;

  final VoidCallback? onProfilePressed;
  final ValueChanged<VendingMachine>? onMachineDetailPressed;
  final bool enableUserFeatures;

  @override
  ConsumerState<V2HomeMapScreen> createState() => _V2HomeMapScreenState();
}

class _V2HomeMapScreenState extends ConsumerState<V2HomeMapScreen> {
  static const ClusterManagerId _osmClusterId = ClusterManagerId('osm-points');
  static const CameraPosition _fallbackCamera = CameraPosition(
    target: LatLng(36.2048, 138.2529),
    zoom: 5.2,
  );

  static const double _currentLocationZoom = 16;

  GoogleMapController? _mapController;
  Timer? _cameraIdleTimer;
  int _mapEpoch = 0;
  bool _cameraMoving = false;
  bool _isProductSearchPanelOpen = false;

  @override
  void initState() {
    super.initState();

    if (widget.autoLocate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        ref.read(currentLocationControllerProvider.notifier).locate();
      });
    }
  }

  @override
  void dispose() {
    _cameraIdleTimer?.cancel();
    _mapController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locationState = ref.watch(currentLocationControllerProvider);
    final machineState = ref.watch(vendingMachineMapControllerProvider);
    final osmState = ref.watch(osmMapControllerProvider);
    final selectedProduct = ref.watch(productSearchSelectionControllerProvider);
    final selectedGenre = ref.watch(genreSearchSelectionControllerProvider);
    final productMachineSearchState = ref.watch(
      productMachineSearchControllerProvider,
    );
    final genreMachineSearchState = ref.watch(
      genreMachineSearchControllerProvider,
    );
    final favoriteProductsState = ref.watch(favoriteProductsControllerProvider);
    final blockedContent = ref.watch(blockedContentProvider);

    final visibleMachines = VendingMachineMapBlockFilter.visibleMachines(
      machines: machineState.machines,
      selectedProduct: selectedProduct,
      selectedGenre: selectedGenre,
      productSearchState: productMachineSearchState,
      genreSearchState: genreMachineSearchState,
      blockedMachineIds: blockedContent.machineIds,
      blockedProductIds: blockedContent.productIds,
    );

    final visibleSelectedMachine = machineState.selectedMachine;
    final selectedMachineForBubble =
        visibleSelectedMachine != null &&
            visibleMachines.any(
              (machine) => machine.id == visibleSelectedMachine.id,
            )
        ? visibleSelectedMachine
        : null;

    ref.listen<CurrentLocationState>(currentLocationControllerProvider, (
      previous,
      next,
    ) {
      final location = next.location;
      if (location == null || location == previous?.location) {
        return;
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _moveCamera(location);
        }
      });
    });

    return Theme(
      data: V2Theme.light(),
      child: Builder(
        builder: (context) {
          return Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                _buildMap(
                  context,
                  locationState,
                  machineState,
                  osmState,
                  selectedProduct,
                  selectedGenre,
                  productMachineSearchState,
                  genreMachineSearchState,
                  blockedContent,
                ),
                const V2MapHeader(
                  title: Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [_AppLabel(), _PinLegendButton()],
                  ),
                  attribution: _OsmAttributionOverlay(),
                ),
                if (osmState.result.dense &&
                    selectedProduct == null &&
                    selectedGenre == null)
                  const _OsmDenseAreaNotice(),

                if (selectedProduct != null)
                  _ProductSearchResultStatusOverlay(
                    product: selectedProduct,
                    machineState: machineState,
                    state: productMachineSearchState,
                    visibleResultCount: visibleMachines.length,
                    onRetry: _retryProductSearchFlow,
                  )
                else if (selectedGenre != null)
                  _GenreSearchResultStatusOverlay(
                    genre: selectedGenre,
                    machineState: machineState,
                    state: genreMachineSearchState,
                    visibleResultCount: visibleMachines.length,
                    onRetry: _retryGenreSearchFlow,
                  )
                else
                  _MapDataStatusOverlay(
                    state: machineState,
                    osm: osmState,
                    onRetry: _retryMachines,
                    onRetryOsm: () => _refreshOsm(),
                  ),
                _SelectedMachineBubble(
                  machine: selectedMachineForBubble,
                  onDetailPressed: _openMachineDetail,
                ),
                _LocationStatusOverlay(
                  state: locationState,
                  onRetry: _retryLocation,
                  onOpenSettings: _openRelevantSettings,
                  searchLabel: switch ((
                    _isProductSearchPanelOpen,
                    selectedProduct,
                    selectedGenre,
                  )) {
                    (false, final Product product, _) => V2SelectedProductLabel(
                      product: product,
                      onClear: _clearSelectedProduct,
                    ),
                    (false, _, final ProductGenre genre) =>
                      V2SelectedGenreLabel(
                        genre: genre,
                        onClear: _clearSelectedGenre,
                      ),
                    _ => null,
                  },
                ),
                _ProductSearchPanelOverlay(
                  isOpen: _isProductSearchPanelOpen,
                  onClose: _closeProductSearchPanel,
                  onProductSelected: _selectProduct,
                  onGenreSelected: _selectGenre,
                  favoriteProductsState: favoriteProductsState,
                  enableUserFeatures: widget.enableUserFeatures,
                  onLoginRequested: _openProfileForFrequentProducts,
                ),
                _CurrentLocationButton(onPressed: _recenter),
                _HomeActionCluster(
                  onSearchPressed: _handleSearchPressed,
                  onRegisterPressed: _handleRegisterPressed,
                  onProfilePressed: widget.onProfilePressed ?? _noop,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _handleRegisterPressed() async {
    final action = widget.onRegisterPressed ?? _noop;

    final result = await ref
        .read(authRequiredActionRunnerProvider)
        .run(
          requestAuthentication:
              widget.authenticationRequester ??
              _requestRegistrationAuthentication,
          action: () async {
            action();
          },
        );

    if (!mounted) {
      return;
    }

    if (result == AuthRequiredActionResult.authenticationNotEstablished) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ログイン状態を確認できませんでした。もう一度お試しください。')),
      );
    }
  }

  Future<bool> _requestRegistrationAuthentication() async {
    final shouldOpenAuth = await V2LoginRequiredSheet.show(
      context,
      actionLabel: '自販機の登録',
    );

    if (!mounted || !shouldOpenAuth) {
      return false;
    }

    final authenticated = await context.pushNamed<bool>(
      AppRoute.v2EmailAuth.name,
    );

    return authenticated == true;
  }

  Widget _buildMap(
    BuildContext context,
    CurrentLocationState locationState,
    VendingMachineMapState machineState,
    OsmMapState osmState,
    Product? selectedProduct,
    ProductGenre? selectedGenre,
    ProductMachineSearchState productMachineSearchState,
    GenreMachineSearchState genreMachineSearchState,
    BlockedContentState blockedContent,
  ) {
    final overrideBuilder = widget.mapBuilder;
    if (overrideBuilder != null) {
      return overrideBuilder(context);
    }

    return GoogleMap(
      key: const Key('v2HomeGoogleMap'),
      initialCameraPosition: _fallbackCamera,
      myLocationEnabled: locationState.hasLocation,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      compassEnabled: true,
      rotateGesturesEnabled: true,
      tiltGesturesEnabled: true,
      markers: _buildMarkers(
        machineState,
        osmState,
        selectedProduct,
        selectedGenre,
        productMachineSearchState,
        genreMachineSearchState,
        blockedContent,
      ),
      clusterManagers: <ClusterManager>{
        const ClusterManager(clusterManagerId: _osmClusterId),
      },
      onMapCreated: (controller) {
        _mapController = controller;

        final location = locationState.location;
        if (location != null) {
          _moveCamera(location);
        }
      },
      onCameraMoveStarted: () {
        _mapEpoch++;
        _cameraMoving = true;
        _cameraIdleTimer?.cancel();
        ref.read(osmMapControllerProvider.notifier).invalidate();
      },
      onCameraIdle: () {
        _cameraMoving = false;
        _cameraIdleTimer?.cancel();
        _cameraIdleTimer = Timer(
          OsmMapBudget.cameraDebounce,
          _loadVisibleMachines,
        );
      },
      onTap: (_) {
        ref.read(vendingMachineMapControllerProvider.notifier).clearSelection();
      },
    );
  }

  Set<Marker> _buildMarkers(
    VendingMachineMapState state,
    OsmMapState osmState,
    Product? selectedProduct,
    ProductGenre? selectedGenre,
    ProductMachineSearchState productMachineSearchState,
    GenreMachineSearchState genreMachineSearchState,
    BlockedContentState blockedContent,
  ) {
    final filteredMachines = VendingMachineMapBlockFilter.visibleMachines(
      machines: state.machines,
      selectedProduct: selectedProduct,
      selectedGenre: selectedGenre,
      productSearchState: productMachineSearchState,
      genreSearchState: genreMachineSearchState,
      blockedMachineIds: blockedContent.machineIds,
      blockedProductIds: blockedContent.productIds,
    );

    final nativeMarkers = filteredMachines.take(OsmMapBudget.totalMarkers).map((
      machine,
    ) {
      final kind = _markerKindForSearch(
        machine: machine,
        selectedMachineId: state.selectedMachineId,
        selectedProduct: selectedProduct,
        selectedGenre: selectedGenre,
        productSearchState: productMachineSearchState,
        genreSearchState: genreMachineSearchState,
        blockedProductIds: blockedContent.productIds,
      );

      return Marker(
        markerId: MarkerId(machine.id.value),
        position: LatLng(machine.location.latitude, machine.location.longitude),
        icon: _markerArt(kind).descriptor,
        zIndexInt: kind == VendingMachineMarkerKind.selected ? 1000 : 0,
        onTap: () => _selectMachine(machine),
      );
    }).toSet();
    if (selectedProduct != null || selectedGenre != null) return nativeMarkers;
    final remaining = OsmMapBudget.totalMarkers - nativeMarkers.length;
    final osmMarkers = <Marker>{};
    for (final point in osmState.result.points.take(remaining)) {
      osmMarkers.add(
        Marker(
          markerId: MarkerId('osm-${point.sourceId}'),
          position: LatLng(point.latitude, point.longitude),
          icon: VendingMapPinArt.osm.descriptor,
          clusterManagerId: _osmClusterId,
          infoWindow: InfoWindow(
            title: point.brand ?? point.operator ?? 'OSM自販機',
          ),
          onTap: () => context.pushNamed(
            AppRoute.v2OsmMachineDetail.name,
            pathParameters: <String, String>{'sourceId': point.sourceId},
          ),
        ),
      );
    }
    for (final cell in osmState.result.cells.take(
      remaining - osmMarkers.length,
    )) {
      osmMarkers.add(
        Marker(
          markerId: MarkerId('osm-cell-${cell.cellId}'),
          position: LatLng(cell.latitude, cell.longitude),
          icon: VendingMapPinArt.aggregate.descriptor,
          infoWindow: InfoWindow(
            title: 'OSM自販機 約${cell.count}件',
            snippet: '拡大して表示',
          ),
          onTap: () async {
            final controller = _mapController;
            if (controller == null) return;
            final zoom = await controller.getZoomLevel();
            await controller.animateCamera(
              CameraUpdate.newLatLngZoom(
                LatLng(cell.latitude, cell.longitude),
                zoom + 2,
              ),
            );
          },
        ),
      );
    }
    return nativeMarkers..addAll(osmMarkers);
  }

  static VendingMachineMarkerKind _markerKindForSearch({
    required VendingMachine machine,
    required VendingMachineId? selectedMachineId,
    required Product? selectedProduct,
    required ProductGenre? selectedGenre,
    required ProductMachineSearchState productSearchState,
    required GenreMachineSearchState genreSearchState,
    Set<String> blockedProductIds = const <String>{},
  }) {
    if (selectedProduct != null) {
      return ProductSearchMarkerKindResolver.resolve(
        machine: machine,
        selectedMachineId: selectedMachineId,
        selectedProduct: selectedProduct,
        searchState: productSearchState,
      );
    }

    if (selectedGenre != null) {
      return GenreSearchMarkerKindResolver.resolve(
        machine: machine,
        selectedMachineId: selectedMachineId,
        selectedGenre: selectedGenre,
        searchState: genreSearchState,
        blockedProductIds: blockedProductIds,
      );
    }

    return VendingMachineMarkerKindResolver.resolve(
      machine: machine,
      selectedMachineId: selectedMachineId,
    );
  }

  static VendingMapPinArt _markerArt(VendingMachineMarkerKind kind) {
    return switch (kind) {
      VendingMachineMarkerKind.selected => VendingMapPinArt.selected,
      VendingMachineMarkerKind.confirmedProducts =>
        VendingMapPinArt.confirmedProducts,
      VendingMachineMarkerKind.inferredProducts =>
        VendingMapPinArt.inferredProducts,
      VendingMachineMarkerKind.locationOnly => VendingMapPinArt.locationOnly,
    };
  }

  Future<void> _loadVisibleMachines({
    bool forceProductSearch = false,
    bool forceGenreSearch = false,
  }) async {
    final controller = _mapController;
    final epoch = _mapEpoch;

    MapViewportBounds? bounds;
    if (controller != null) {
      bounds = await _visibleBounds(controller);
      if (!mounted || epoch != _mapEpoch) {
        return;
      }

      await ref
          .read(vendingMachineMapControllerProvider.notifier)
          .loadViewport(bounds);
    } else {
      bounds = ref.read(vendingMachineMapControllerProvider).lastViewport;
    }

    if (!mounted || bounds == null || epoch != _mapEpoch) {
      return;
    }

    final product = ref.read(productSearchSelectionControllerProvider);
    final genre = ref.read(genreSearchSelectionControllerProvider);

    if (product != null || genre != null) {
      ref.read(osmMapControllerProvider.notifier).suspend();
    } else {
      unawaited(_refreshOsm(bounds));
    }

    if (product != null) {
      ref.read(genreMachineSearchControllerProvider.notifier).clear();

      await ref
          .read(productMachineSearchControllerProvider.notifier)
          .search(
            productId: product.id,
            viewport: bounds,
            force: forceProductSearch,
          );

      if (mounted && epoch == _mapEpoch) {
        _clearMachineSelectionIfProductFilteredOut(product);
      }
      return;
    }

    if (genre != null) {
      ref.read(productMachineSearchControllerProvider.notifier).clear();

      await ref
          .read(genreMachineSearchControllerProvider.notifier)
          .search(genre: genre, viewport: bounds, force: forceGenreSearch);

      if (mounted && epoch == _mapEpoch) {
        _clearMachineSelectionIfGenreFilteredOut(genre);
      }
      return;
    }

    ref.read(productMachineSearchControllerProvider.notifier).clear();
    ref.read(genreMachineSearchControllerProvider.notifier).clear();
  }

  Future<MapViewportBounds> _visibleBounds(
    GoogleMapController controller,
  ) async {
    final region = await controller.getVisibleRegion();
    return MapViewportBounds(
      south: region.southwest.latitude,
      west: region.southwest.longitude,
      north: region.northeast.latitude,
      east: region.northeast.longitude,
    );
  }

  Future<void> _refreshOsm([MapViewportBounds? knownBounds]) async {
    final controller = _mapController;
    if (controller == null || _cameraMoving) return;
    // A pending idle refresh will use the new selection and camera position.
    if (knownBounds == null && (_cameraIdleTimer?.isActive ?? false)) return;
    final epoch = _mapEpoch;
    final bounds = knownBounds ?? await _visibleBounds(controller);
    if (!mounted || epoch != _mapEpoch) return;
    final zoom = await controller.getZoomLevel();
    if (!mounted ||
        epoch != _mapEpoch ||
        ref.read(productSearchSelectionControllerProvider) != null ||
        ref.read(genreSearchSelectionControllerProvider) != null) {
      return;
    }
    await ref.read(osmMapControllerProvider.notifier).load(bounds, zoom);
  }

  Future<void> _selectMachine(VendingMachine machine) async {
    ref
        .read(vendingMachineMapControllerProvider.notifier)
        .selectMachine(machine.id);

    final controller = _mapController;
    if (controller == null) {
      return;
    }

    await controller.animateCamera(
      CameraUpdate.newLatLng(
        LatLng(machine.location.latitude, machine.location.longitude),
      ),
    );
  }

  Future<void> _moveCamera(CurrentLocation location) async {
    final controller = _mapController;
    if (controller == null) {
      return;
    }

    await controller.animateCamera(
      CameraUpdate.newLatLngZoom(
        LatLng(location.latitude, location.longitude),
        _currentLocationZoom,
      ),
    );
  }

  void _openMachineDetail(VendingMachine machine) {
    final override = widget.onMachineDetailPressed;
    if (override != null) {
      override(machine);
      return;
    }

    context.pushNamed(
      AppRoute.v2MachineDetail.name,
      pathParameters: <String, String>{'machineId': machine.id.value},
    );
  }

  void _handleSearchPressed() {
    if (widget.enableUserFeatures) {
      ref.read(favoriteProductsControllerProvider.notifier).refresh();
    }
    _toggleProductSearchPanel();
  }

  void _openProfileForFrequentProducts() {
    _closeProductSearchPanel();
    (widget.onProfilePressed ?? _noop)();
  }

  void _toggleProductSearchPanel() {
    setState(() {
      _isProductSearchPanelOpen = !_isProductSearchPanelOpen;
    });
    widget.onSearchPressed?.call();
  }

  void _closeProductSearchPanel() {
    if (!_isProductSearchPanelOpen) {
      return;
    }

    ref.read(productSearchControllerProvider.notifier).clear();
    setState(() {
      _isProductSearchPanelOpen = false;
    });
  }

  void _selectProduct(Product product) {
    final epoch = ++_mapEpoch;
    ref.read(genreSearchSelectionControllerProvider.notifier).clear();
    ref.read(genreMachineSearchControllerProvider.notifier).clear();
    ref.read(productSearchSelectionControllerProvider.notifier).select(product);
    ref.read(productSearchControllerProvider.notifier).clear();
    ref.read(vendingMachineMapControllerProvider.notifier).clearSelection();

    setState(() {
      _isProductSearchPanelOpen = false;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || epoch != _mapEpoch) {
        return;
      }
      _loadVisibleMachines(forceProductSearch: true);
    });
  }

  void _selectGenre(ProductGenre genre) {
    final epoch = ++_mapEpoch;
    ref.read(productSearchSelectionControllerProvider.notifier).clear();
    ref.read(productMachineSearchControllerProvider.notifier).clear();
    ref.read(genreSearchSelectionControllerProvider.notifier).select(genre);
    ref.read(productSearchControllerProvider.notifier).clear();
    ref.read(vendingMachineMapControllerProvider.notifier).clearSelection();

    setState(() {
      _isProductSearchPanelOpen = false;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || epoch != _mapEpoch) {
        return;
      }
      _loadVisibleMachines(forceGenreSearch: true);
    });
  }

  void _clearSelectedProduct() {
    _mapEpoch++;
    ref.read(productSearchSelectionControllerProvider.notifier).clear();
    ref.read(productMachineSearchControllerProvider.notifier).clear();
    unawaited(_refreshOsm());
  }

  void _clearSelectedGenre() {
    _mapEpoch++;
    ref.read(genreSearchSelectionControllerProvider.notifier).clear();
    ref.read(genreMachineSearchControllerProvider.notifier).clear();
    unawaited(_refreshOsm());
  }

  void _clearMachineSelectionIfProductFilteredOut(Product product) {
    final mapState = ref.read(vendingMachineMapControllerProvider);
    final selectedId = mapState.selectedMachineId;
    if (selectedId == null) {
      return;
    }

    final searchState = ref.read(productMachineSearchControllerProvider);
    final visibleMachines = ProductSearchMapFilter.visibleMachines(
      machines: mapState.machines,
      selectedProduct: product,
      searchState: searchState,
    );

    if (ProductSearchMapFilter.containsMachine(
      machineId: selectedId,
      visibleMachines: visibleMachines,
    )) {
      return;
    }

    ref.read(vendingMachineMapControllerProvider.notifier).clearSelection();
  }

  void _clearMachineSelectionIfGenreFilteredOut(ProductGenre genre) {
    final mapState = ref.read(vendingMachineMapControllerProvider);
    final selectedId = mapState.selectedMachineId;
    if (selectedId == null) {
      return;
    }

    final searchState = ref.read(genreMachineSearchControllerProvider);
    final visibleMachines = GenreSearchMapFilter.visibleMachines(
      machines: mapState.machines,
      selectedGenre: genre,
      searchState: searchState,
    );

    if (GenreSearchMapFilter.containsMachine(
      machineId: selectedId,
      visibleMachines: visibleMachines,
    )) {
      return;
    }

    ref.read(vendingMachineMapControllerProvider.notifier).clearSelection();
  }

  Future<void> _retryLocation() {
    return ref.read(currentLocationControllerProvider.notifier).retry();
  }

  Future<void> _retryMachines() {
    return ref.read(vendingMachineMapControllerProvider.notifier).retry();
  }

  Future<void> _retryProductSearchFlow() async {
    await ref.read(vendingMachineMapControllerProvider.notifier).retry();

    if (!mounted) {
      return;
    }

    final product = ref.read(productSearchSelectionControllerProvider);
    final viewport = ref.read(vendingMachineMapControllerProvider).lastViewport;

    if (product == null || viewport == null) {
      return;
    }

    await ref
        .read(productMachineSearchControllerProvider.notifier)
        .search(productId: product.id, viewport: viewport, force: true);

    if (mounted) {
      _clearMachineSelectionIfProductFilteredOut(product);
    }
  }

  Future<void> _retryGenreSearchFlow() async {
    await ref.read(vendingMachineMapControllerProvider.notifier).retry();

    if (!mounted) {
      return;
    }

    final genre = ref.read(genreSearchSelectionControllerProvider);
    final viewport = ref.read(vendingMachineMapControllerProvider).lastViewport;

    if (genre == null || viewport == null) {
      return;
    }

    await ref
        .read(genreMachineSearchControllerProvider.notifier)
        .search(genre: genre, viewport: viewport, force: true);

    if (mounted) {
      _clearMachineSelectionIfGenreFilteredOut(genre);
    }
  }

  Future<void> _recenter() {
    return ref.read(currentLocationControllerProvider.notifier).locate();
  }

  Future<void> _openRelevantSettings() async {
    final controller = ref.read(currentLocationControllerProvider.notifier);
    final opened = await controller.openRelevantSettings();

    if (!mounted || !opened) {
      return;
    }

    await controller.locate(requestPermissionIfNeeded: false);
  }

  static void _noop() {}
}

class _AppLabel extends StatelessWidget {
  const _AppLabel();

  @override
  Widget build(BuildContext context) {
    final colors = V2ColorTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: V2Radius.control,
        border: Border.all(color: colors.border),
        boxShadow: V2Shadows.mapFloating,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 7, 12, 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primaryStrong,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Padding(
                padding: EdgeInsets.all(5),
                child: Icon(
                  Icons.local_drink_rounded,
                  size: 17,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 7),
            Text(
              '自販機ナビ',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PinLegendButton extends StatelessWidget {
  const _PinLegendButton();

  @override
  Widget build(BuildContext context) {
    final colors = V2ColorTokens.of(context);
    return Tooltip(
      message: 'ピンの見方',
      child: Material(
        color: colors.surfaceElevated,
        borderRadius: V2Radius.control,
        child: InkWell(
          borderRadius: V2Radius.control,
          onTap: () => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('ピンの見方'),
              scrollable: true,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '投稿された自販機',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  const _LegendRow(
                    VendingMapPinArt.confirmedProducts,
                    '青',
                    '商品確認済み',
                  ),
                  const _LegendRow(
                    VendingMapPinArt.inferredProducts,
                    '橙',
                    '取り扱いを推定',
                  ),
                  const _LegendRow(
                    VendingMapPinArt.locationOnly,
                    '水色',
                    '商品情報なし',
                  ),
                  const _LegendRow(VendingMapPinArt.selected, '紫', '選択中'),
                  const Divider(height: 24),
                  Text(
                    'OpenStreetMap',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  const _LegendRow(VendingMapPinArt.osm, '緑', '飲料自販機の設置場所'),
                  const _LegendRow(
                    VendingMapPinArt.aggregate,
                    '黄',
                    'エリア内の台数（タップで拡大）',
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '商品・ジャンルで探すときは、OSMの設置場所は表示されません。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('閉じる'),
                ),
              ],
            ),
          ),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              border: Border.all(color: colors.border),
              borderRadius: V2Radius.control,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: 19,
                  color: colors.primaryStrong,
                ),
                const SizedBox(width: 4),
                Text('凡例', style: Theme.of(context).textTheme.labelLarge),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow(this.art, this.colorName, this.meaning);
  final VendingMapPinArt art;
  final String colorName, meaning;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Image.asset(
          art.asset,
          width: 18,
          height: 22,
          excludeFromSemantics: true,
        ),
        const SizedBox(width: 4),
        SizedBox(
          width: 30,
          child: Text(colorName, style: Theme.of(context).textTheme.bodySmall),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(meaning, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
}

class _OsmAttributionOverlay extends StatelessWidget {
  const _OsmAttributionOverlay();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.96),
      borderRadius: V2Radius.control,
      child: InkWell(
        key: const Key('osmMapAttributionLink'),
        borderRadius: V2Radius.control,
        onTap: () => openOsmLicenseLink(context, osmCopyrightUrl),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Text(
            '自販機位置データの一部 © OpenStreetMap contributors',
            style: TextStyle(fontSize: 11, height: 1.25),
          ),
        ),
      ),
    );
  }
}

class _OsmDenseAreaNotice extends StatelessWidget {
  const _OsmDenseAreaNotice();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 112, left: 16, right: 16),
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: V2Radius.control,
            child: const Padding(
              padding: EdgeInsets.all(8),
              child: Text('このエリアには自販機が多くあります。拡大すると詳しく表示します'),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductSearchPanelOverlay extends StatelessWidget {
  const _ProductSearchPanelOverlay({
    required this.isOpen,
    required this.onClose,
    required this.onProductSelected,
    required this.onGenreSelected,
    required this.favoriteProductsState,
    required this.enableUserFeatures,
    required this.onLoginRequested,
  });

  final bool isOpen;
  final VoidCallback onClose;
  final ValueChanged<Product> onProductSelected;
  final ValueChanged<ProductGenre> onGenreSelected;
  final FavoriteProductsState favoriteProductsState;
  final bool enableUserFeatures;
  final VoidCallback onLoginRequested;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, viewport) {
        // Reserve space for the map controls only while the available height
        // can fit the full panel above them, including when the keyboard opens.
        final aboveActions =
            viewport.maxWidth < 500 && viewport.maxHeight >= 720;
        return SafeArea(
          minimum: EdgeInsets.only(
            left: V2Spacing.sm,
            right: aboveActions ? V2Spacing.sm : 104,
            bottom: aboveActions ? 284 : V2Spacing.md,
          ),
          child: Align(
            alignment: Alignment.bottomRight,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final panelWidth = constraints.maxWidth
                    .clamp(196.0, 360.0)
                    .toDouble();
                final desiredPanelHeight =
                    (constraints.maxHeight * (aboveActions ? .82 : .70))
                        .clamp(320.0, 460.0)
                        .toDouble();
                final panelHeight = desiredPanelHeight
                    .clamp(0.0, constraints.maxHeight)
                    .toDouble();

                return AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  reverseDuration: const Duration(milliseconds: 140),
                  transitionBuilder: (child, animation) {
                    final offset =
                        Tween<Offset>(
                          begin: const Offset(0.12, 0),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutCubic,
                          ),
                        );

                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(position: offset, child: child),
                    );
                  },
                  child: isOpen
                      ? SizedBox(
                          key: const ValueKey<String>('productSearchOpen'),
                          width: panelWidth,
                          height: panelHeight,
                          child: V2ProductSearchPanel(
                            onProductSelected: onProductSelected,
                            onGenreSelected: onGenreSelected,
                            onClose: onClose,
                            frequentProducts: enableUserFeatures
                                ? favoriteProductsState.products
                                : const <Product>[],
                            frequentProductsLoading:
                                enableUserFeatures &&
                                favoriteProductsState.isLoading,
                            frequentProductsAuthenticated:
                                !enableUserFeatures ||
                                favoriteProductsState.isAuthenticated,
                            onFrequentProductsLoginRequested: enableUserFeatures
                                ? onLoginRequested
                                : null,
                          ),
                        )
                      : const SizedBox(
                          key: ValueKey<String>('productSearchClosed'),
                        ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _CurrentLocationButton extends StatelessWidget {
  const _CurrentLocationButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.all(V2Spacing.sm),
          child: V2MapActionButton(
            key: const Key('currentLocationMapAction'),
            icon: Icons.my_location_rounded,
            semanticLabel: '現在地へ戻る',
            size: 48,
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}

class _HomeActionCluster extends StatelessWidget {
  const _HomeActionCluster({
    required this.onSearchPressed,
    required this.onRegisterPressed,
    required this.onProfilePressed,
  });

  final VoidCallback onSearchPressed;
  final VoidCallback onRegisterPressed;
  final VoidCallback onProfilePressed;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      minimum: const EdgeInsets.only(right: V2Spacing.md, bottom: V2Spacing.md),
      child: Align(
        alignment: Alignment.bottomRight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _LabeledMapAction(
              actionKey: const Key('profileMapAction'),
              label: 'マイ',
              icon: Icons.person_rounded,
              onPressed: onProfilePressed,
            ),
            const SizedBox(height: V2Spacing.sm),
            _LabeledMapAction(
              actionKey: const Key('registerMapAction'),
              label: '登録',
              icon: Icons.add_rounded,
              onPressed: onRegisterPressed,
            ),
            const SizedBox(height: V2Spacing.sm),
            _LabeledMapAction(
              actionKey: const Key('searchMapAction'),
              label: '探す',
              icon: Icons.search_rounded,
              size: 64,
              isPrimary: true,
              onPressed: onSearchPressed,
            ),
          ],
        ),
      ),
    );
  }
}

class _LabeledMapAction extends StatelessWidget {
  const _LabeledMapAction({
    required this.actionKey,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.size = 50,
    this.isPrimary = false,
  });

  final Key actionKey;
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final double size;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final colors = V2ColorTokens.of(context);

    return Semantics(
      button: true,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Material(
          color: isPrimary ? colors.primaryStrong : colors.surfaceElevated,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(isPrimary ? 20 : 16),
            side: BorderSide(
              color: isPrimary ? colors.primaryStrong : colors.border,
            ),
          ),
          elevation: 3,
          shadowColor: const Color(0x55263b47),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: actionKey,
            onTap: onPressed,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: isPrimary ? 66 : 58,
                minHeight: isPrimary ? size : 52,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: isPrimary ? 23 : 20,
                      color: isPrimary ? Colors.white : colors.primaryStrong,
                    ),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: isPrimary ? Colors.white : colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectedMachineSearchMatch extends ConsumerWidget {
  const _SelectedMachineSearchMatch({required this.machine});

  final VendingMachine machine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedProduct = ref.watch(productSearchSelectionControllerProvider);
    final selectedGenre = ref.watch(genreSearchSelectionControllerProvider);

    if (selectedProduct == null && selectedGenre == null) {
      return const SizedBox.shrink();
    }

    final colors = V2ColorTokens.of(context);
    final productState = ref.watch(productMachineSearchControllerProvider);
    final genreState = ref.watch(genreMachineSearchControllerProvider);

    final evidence = selectedProduct != null
        ? ProductSearchMapFilter.evidenceForMachine(
            machine: machine,
            selectedProduct: selectedProduct,
            searchState: productState,
          )
        : GenreSearchMapFilter.evidenceForMachine(
            machine: machine,
            searchState: genreState,
          );

    final label = selectedProduct?.name ?? '${selectedGenre!.label}の商品';

    return DecoratedBox(
      key: const Key('selectedMachineSearchMatch'),
      decoration: BoxDecoration(
        color: colors.surfaceTint,
        borderRadius: V2Radius.control,
        border: Border.all(color: colors.primary.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: V2Spacing.sm,
          vertical: V2Spacing.xs,
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.search_rounded, size: 18, color: colors.primaryStrong),
            const SizedBox(width: V2Spacing.xs),
            Expanded(
              child: Text(
                label,
                key: const Key('selectedMachineSearchMatchLabel'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: V2Spacing.xs),
            if (evidence?.isConfirmed ?? false)
              const V2StatusBadge(type: V2StatusBadgeType.confirmed)
            else if (evidence?.isInferred ?? false)
              const V2StatusBadge(type: V2StatusBadgeType.inferred),
          ],
        ),
      ),
    );
  }
}

class _SelectedMachineBubble extends ConsumerWidget {
  const _SelectedMachineBubble({
    required this.machine,
    required this.onDetailPressed,
  });

  final VendingMachine? machine;
  final ValueChanged<VendingMachine> onDetailPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = machine;
    if (selected == null) {
      return const SizedBox.shrink();
    }

    final colors = V2ColorTokens.of(context);
    final manufacturerName = ref.watch(
      manufacturerDisplayNameProvider(selected.manufacturerId),
    );

    return SafeArea(
      minimum: const EdgeInsets.only(
        left: V2Spacing.md,
        right: 104,
        bottom: V2Spacing.md,
      ),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 390),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceElevated.withValues(alpha: 0.98),
              borderRadius: V2Radius.card,
              border: Border.all(color: colors.border),
              boxShadow: V2Shadows.mapFloating,
            ),
            child: Padding(
              padding: const EdgeInsets.all(V2Spacing.md),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 3, right: 6),
                        child: Icon(
                          Icons.location_on_rounded,
                          size: 22,
                          color: colors.primaryStrong,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              selected.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: colors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            const SizedBox(height: V2Spacing.xxs),
                            manufacturerName.when(
                              data: (name) => Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: colors.textSecondary),
                              ),
                              loading: () => Text(
                                'メーカー確認中',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: colors.textSecondary),
                              ),
                              error: (_, _) => Text(
                                selected.manufacturerId?.value ?? 'メーカー不明',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: colors.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: V2Spacing.sm),
                      IconButton(
                        tooltip: '選択を解除',
                        onPressed: () {
                          ref
                              .read(
                                vendingMachineMapControllerProvider.notifier,
                              )
                              .clearSelection();
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: V2Spacing.xs),
                  _SelectedMachineSearchMatch(machine: selected),
                  const SizedBox(height: V2Spacing.xs),
                  Wrap(
                    spacing: V2Spacing.xs,
                    runSpacing: V2Spacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      if (selected.confirmedProducts.isNotEmpty)
                        const V2StatusBadge(type: V2StatusBadgeType.confirmed)
                      else if (selected.inferredProducts.isNotEmpty)
                        const V2StatusBadge(type: V2StatusBadgeType.inferred)
                      else
                        Text(
                          '商品情報なし',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.textSecondary),
                        ),
                      if (selected.activeProducts.isNotEmpty)
                        Text(
                          '商品 ${selected.activeProducts.length}件',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.textSecondary),
                        ),
                    ],
                  ),
                  if (selected.placeDescription?.trim().isNotEmpty ==
                      true) ...<Widget>[
                    const SizedBox(height: V2Spacing.xs),
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.place_outlined,
                          size: 17,
                          color: colors.textSecondary,
                        ),
                        const SizedBox(width: V2Spacing.xxs),
                        Expanded(
                          child: Text(
                            selected.placeDescription!.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: V2Spacing.sm),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('selectedMachineDetailButton'),
                      onPressed: () => onDetailPressed(selected),
                      icon: const Icon(Icons.arrow_forward_rounded),
                      label: const Text('詳細を見る'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GenreSearchResultStatusOverlay extends StatelessWidget {
  const _GenreSearchResultStatusOverlay({
    required this.genre,
    required this.machineState,
    required this.state,
    required this.visibleResultCount,
    required this.onRetry,
  });

  final ProductGenre genre;
  final VendingMachineMapState machineState;
  final GenreMachineSearchState state;
  final int visibleResultCount;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (machineState.failure != null) {
      return _MapDataCard(
        key: const Key('genreSearchMachineLoadError'),
        icon: Icons.cloud_off_rounded,
        message: '自販機情報を読み込めませんでした',
        actionLabel: '再試行',
        onAction: onRetry,
      );
    }

    if (machineState.isLoading ||
        state.isLoading ||
        state.genre != genre ||
        !state.hasSearched) {
      return _MapDataCard(
        key: const Key('genreMachineSearchLoading'),
        icon: Icons.category_outlined,
        message: '「${genre.label}」のある自販機を探しています',
        showProgress: true,
      );
    }

    if (state.failure != null) {
      return _MapDataCard(
        key: const Key('genreMachineSearchError'),
        icon: Icons.cloud_off_rounded,
        message: 'ジャンル検索結果を読み込めませんでした',
        actionLabel: '再試行',
        onAction: onRetry,
      );
    }

    if (visibleResultCount == 0) {
      return _MapDataCard(
        key: const Key('genreMachineSearchEmpty'),
        icon: Icons.search_off_rounded,
        message: 'この範囲では「${genre.label}」が見つかりませんでした',
      );
    }

    return const SizedBox.shrink();
  }
}

class _ProductSearchResultStatusOverlay extends StatelessWidget {
  const _ProductSearchResultStatusOverlay({
    required this.product,
    required this.machineState,
    required this.state,
    required this.visibleResultCount,
    required this.onRetry,
  });

  final Product product;
  final VendingMachineMapState machineState;
  final ProductMachineSearchState state;
  final int visibleResultCount;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (machineState.failure != null) {
      return _MapDataCard(
        key: const Key('productSearchMachineLoadError'),
        icon: Icons.cloud_off_rounded,
        message: '自販機情報を読み込めませんでした',
        actionLabel: '再試行',
        onAction: onRetry,
      );
    }

    if (machineState.isLoading ||
        state.isLoading ||
        state.productId != product.id ||
        !state.hasSearched) {
      return _MapDataCard(
        key: const Key('productMachineSearchLoading'),
        icon: Icons.search_rounded,
        message: '「${product.name}」のある自販機を探しています',
        showProgress: true,
      );
    }

    if (state.failure != null) {
      return _MapDataCard(
        key: const Key('productMachineSearchError'),
        icon: Icons.cloud_off_rounded,
        message: '商品検索結果を読み込めませんでした',
        actionLabel: '再試行',
        onAction: onRetry,
      );
    }

    if (visibleResultCount == 0) {
      return _MapDataCard(
        key: const Key('productMachineSearchEmpty'),
        icon: Icons.search_off_rounded,
        message: 'この範囲では「${product.name}」が見つかりませんでした',
      );
    }

    return const SizedBox.shrink();
  }
}

class _MapDataStatusOverlay extends StatelessWidget {
  const _MapDataStatusOverlay({
    required this.state,
    required this.osm,
    required this.onRetry,
    required this.onRetryOsm,
  });

  final VendingMachineMapState state;
  final OsmMapState osm;
  final VoidCallback onRetry;
  final VoidCallback onRetryOsm;

  @override
  Widget build(BuildContext context) {
    if (state.isLoading && state.machines.isEmpty) {
      return const _MapDataCard(
        key: Key('mapMachineLoading'),
        icon: Icons.location_searching_rounded,
        message: 'この範囲の自販機を読み込んでいます',
        showProgress: true,
      );
    }

    if (state.failure != null) {
      return _MapDataCard(
        key: const Key('mapMachineError'),
        icon: Icons.cloud_off_rounded,
        message: '自販機情報を読み込めませんでした',
        actionLabel: '再試行',
        onAction: onRetry,
      );
    }

    if (osm.error) {
      return _MapDataCard(
        key: const Key('mapOsmError'),
        icon: Icons.cloud_off_rounded,
        message: 'OpenStreetMapの設置情報を読み込めませんでした',
        actionLabel: '再試行',
        onAction: onRetryOsm,
      );
    }

    if (state.isEmpty &&
        !osm.loading &&
        osm.result.points.isEmpty &&
        osm.result.cells.isEmpty &&
        !osm.result.dense) {
      return const _MapDataCard(
        key: Key('mapMachineEmpty'),
        icon: Icons.location_off_outlined,
        message: 'この範囲に利用者が登録した自販機はありません。地図を動かしてお試しください。',
      );
    }

    return const SizedBox.shrink();
  }
}

class _MapDataCard extends StatelessWidget {
  const _MapDataCard({
    super.key,
    required this.icon,
    required this.message,
    this.showProgress = false,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final bool showProgress;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = V2ColorTokens.of(context);

    return SafeArea(
      minimum: const EdgeInsets.only(
        left: V2Spacing.md,
        right: 104,
        bottom: V2Spacing.md,
      ),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceElevated.withValues(alpha: 0.97),
            borderRadius: V2Radius.control,
            border: Border.all(color: colors.border),
            boxShadow: V2Shadows.mapFloating,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: V2Spacing.sm,
              vertical: V2Spacing.xs,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (showProgress)
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  )
                else
                  Icon(icon, size: 19, color: colors.textSecondary),
                const SizedBox(width: V2Spacing.xs),
                Flexible(
                  child: Text(
                    message,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                if (actionLabel != null && onAction != null) ...<Widget>[
                  const SizedBox(width: V2Spacing.xs),
                  TextButton(onPressed: onAction, child: Text(actionLabel!)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LocationStatusOverlay extends StatelessWidget {
  const _LocationStatusOverlay({
    required this.state,
    required this.onRetry,
    required this.onOpenSettings,
    required this.searchLabel,
  });

  final CurrentLocationState state;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;
  final Widget? searchLabel;

  @override
  Widget build(BuildContext context) {
    final content = _contentFor(state);
    if (content == null && searchLabel == null) return const SizedBox.shrink();

    return SafeArea(
      minimum: const EdgeInsets.only(top: 112),
      child: Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          hitTestBehavior: HitTestBehavior.deferToChild,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (searchLabel != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(
                      left: V2Spacing.sm,
                      right: 76,
                    ),
                    child: searchLabel,
                  ),
                ),
              if (searchLabel != null && content != null)
                const SizedBox(height: V2Spacing.xs),
              if (content != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: V2Spacing.md),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: _LocationStatusCard(
                      content: content,
                      onRetry: onRetry,
                      onOpenSettings: onOpenSettings,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static _LocationStatusContent? _contentFor(CurrentLocationState state) {
    return switch (state.phase) {
      CurrentLocationPhase.idle => null,
      CurrentLocationPhase.ready => null,
      CurrentLocationPhase.loading => const _LocationStatusContent(
        icon: Icons.my_location_rounded,
        title: '現在地を確認しています',
        message: '地図はそのまま操作できます。',
        action: _LocationStatusAction.none,
        isLoading: true,
      ),
      CurrentLocationPhase.serviceDisabled => const _LocationStatusContent(
        icon: Icons.location_disabled_rounded,
        title: '位置情報がオフです',
        message: '現在地から探すには、端末の位置情報をオンにしてください。',
        action: _LocationStatusAction.settings,
      ),
      CurrentLocationPhase.permissionDenied => const _LocationStatusContent(
        icon: Icons.location_off_rounded,
        title: '現在地の利用が許可されていません',
        message: '許可しなくても地図は利用できます。現在地を使う場合は、もう一度確認してください。',
        action: _LocationStatusAction.retry,
      ),
      CurrentLocationPhase.permissionDeniedForever =>
        const _LocationStatusContent(
          icon: Icons.location_off_rounded,
          title: '位置情報の許可が必要です',
          message: '端末のアプリ設定から位置情報を許可すると、現在地から探せます。',
          action: _LocationStatusAction.settings,
        ),
      CurrentLocationPhase.permissionUnableToDetermine =>
        const _LocationStatusContent(
          icon: Icons.location_searching_rounded,
          title: '位置情報の権限を確認できませんでした',
          message: '地図は利用できます。必要に応じて、もう一度お試しください。',
          action: _LocationStatusAction.retry,
        ),
      CurrentLocationPhase.failed => _LocationStatusContent(
        icon: Icons.location_searching_rounded,
        title: state.failure?.userTitle ?? '現在地を取得できませんでした',
        message: state.failure?.userMessage ?? '少し時間をおいて、もう一度お試しください。',
        action: _LocationStatusAction.retry,
      ),
    };
  }
}

enum _LocationStatusAction { none, retry, settings }

class _LocationStatusContent {
  const _LocationStatusContent({
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
    this.isLoading = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final _LocationStatusAction action;
  final bool isLoading;
}

class _LocationStatusCard extends StatelessWidget {
  const _LocationStatusCard({
    required this.content,
    required this.onRetry,
    required this.onOpenSettings,
  });

  final _LocationStatusContent content;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final colors = V2ColorTokens.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceElevated.withValues(alpha: 0.97),
        borderRadius: V2Radius.card,
        border: Border.all(color: colors.border),
        boxShadow: V2Shadows.mapFloating,
      ),
      child: Padding(
        padding: const EdgeInsets.all(V2Spacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (content.isLoading)
              const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              )
            else
              Icon(content.icon, size: 22, color: colors.primaryStrong),
            const SizedBox(width: V2Spacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    content.title,
                    style: Theme.of(
                      context,
                    ).textTheme.titleMedium?.copyWith(fontSize: 14),
                  ),
                  const SizedBox(height: V2Spacing.xxs),
                  Text(
                    content.message,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (content.action != _LocationStatusAction.none) ...<Widget>[
              const SizedBox(width: V2Spacing.xs),
              TextButton(
                onPressed: content.action == _LocationStatusAction.settings
                    ? onOpenSettings
                    : onRetry,
                child: Text(
                  content.action == _LocationStatusAction.settings
                      ? '設定を開く'
                      : '再試行',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
