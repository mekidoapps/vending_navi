import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Local glyphs keep the six existing pin meanings distinguishable without hue.
enum VendingMapPinArt {
  confirmedProducts,
  inferredProducts,
  locationOnly,
  selected,
  osm,
  aggregate;

  String get asset => 'assets/map_pins/$name.png';
  static final _icons = {
    for (final kind in values)
      kind: AssetMapBitmap(kind.asset, width: 34, height: 42),
  };
  BitmapDescriptor get descriptor => _icons[this]!;
}
