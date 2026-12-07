import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:vending_app/features/product_master/domain/entities/product_genre.dart';

part 'beverage_art_data.dart';

/// A generic illustration for a product's master genre. Unknown IDs use the
/// neutral bottle. Supply a label only if this picture provides unique content.
class BeverageArt extends StatelessWidget {
  const BeverageArt({
    super.key,
    this.genreId,
    this.size = 44,
    this.showBackground = true,
    this.semanticLabel,
  }) : assert(size > 0 && size < double.infinity);

  final String? genreId;
  final double size;
  final bool showBackground;
  final String? semanticLabel;

  static Color backgroundFor(String? genreId) =>
      _background(ProductGenre.tryFromId(genreId ?? ''));

  @override
  Widget build(BuildContext context) {
    final art = SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _BeveragePainter(
          ProductGenre.tryFromId(genreId ?? ''),
          showBackground,
        ),
      ),
    );
    final label = semanticLabel;
    return label == null || label.isEmpty
        ? ExcludeSemantics(child: art)
        : Semantics(image: true, label: label, child: art);
  }
}

class _BeveragePainter extends CustomPainter {
  const _BeveragePainter(this.genre, this.showBackground);

  final ProductGenre? genre;
  final bool showBackground;

  // The keys are the finite product master and one shared fallback. Lists reuse
  // recorded vector commands at every pixel density without files or decoding.
  static final _pictures = <ProductGenre?, ui.Picture>{};

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 64;
    canvas.save();
    canvas.translate(
      (size.width - 64 * scale) / 2,
      (size.height - 64 * scale) / 2,
    );
    canvas.scale(scale);
    if (showBackground) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 0, 64, 64),
          const Radius.circular(14),
        ),
        Paint()..color = _background(genre),
      );
    }
    final art = _pictures.putIfAbsent(genre, () {
      final recorder = ui.PictureRecorder();
      _drawBeverage(Canvas(recorder), genre);
      return recorder.endRecording();
    });
    canvas.drawPicture(art);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BeveragePainter oldDelegate) =>
      oldDelegate.genre != genre ||
      oldDelegate.showBackground != showBackground;
}
