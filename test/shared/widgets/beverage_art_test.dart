import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/features/product_master/domain/entities/product_genre.dart';
import 'package:vending_app/shared/widgets/beverage_art.dart';

void main() {
  testWidgets('Master artwork stays distinct at 32 and 48 pixels', (
    tester,
  ) async {
    final key = GlobalKey();

    Future<List<int>> draw(String? id, int size) async {
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: key,
            child: BeverageArt(
              genreId: id,
              size: size.toDouble(),
              showBackground: false,
            ),
          ),
        ),
      );
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return (await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          expect(image.width, size);
          expect(image.height, size);
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          final pixels = bytes!.buffer.asUint8List();
          var visiblePixels = 0;
          for (var offset = 3; offset < pixels.length; offset += 4) {
            if (pixels[offset] > 200) visiblePixels++;
          }
          expect(visiblePixels, greaterThan(size * size ~/ 12), reason: id);
          return pixels;
        } finally {
          image.dispose();
        }
      }))!;
    }

    for (final size in [32, 48]) {
      final fallback = await draw(null, size);
      expect(await draw('', size), orderedEquals(fallback));
      expect(await draw('future_genre', size), orderedEquals(fallback));
      final rendered = <List<int>>[fallback];
      for (final genre in ProductGenre.values) {
        final pixels = await draw(genre.id, size);
        for (final prior in rendered) {
          expect(pixels, isNot(orderedEquals(prior)), reason: genre.id);
        }
        rendered.add(pixels);
      }
    }
  });

  testWidgets('Only explicitly labelled illustrations speak', (tester) async {
    await tester.pumpWidget(const BeverageArt(genreId: 'tea'));
    expect(find.byType(ExcludeSemantics), findsOneWidget);
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: BeverageArt(genreId: 'tea', semanticLabel: 'お茶'),
      ),
    );
    expect(find.bySemanticsLabel('お茶'), findsOneWidget);
  });
}
