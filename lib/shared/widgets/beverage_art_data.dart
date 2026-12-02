// Generated from site/art/*.svg by tools/compile_beverage_art.py.
// Run dart format on the result. Edit the SVG originals to change the illustration.
part of 'beverage_art.dart';

Color _background(ProductGenre? genre) => switch (genre) {
  ProductGenre.tea => Color(0xFFFBF0DF),
  ProductGenre.greenTea => Color(0xFFE9F2E4),
  ProductGenre.coffee => Color(0xFFF4E8D9),
  ProductGenre.water => Color(0xFFE5F2F7),
  ProductGenre.carbonated => Color(0xFFE4F4EB),
  ProductGenre.juice => Color(0xFFFBEBDD),
  ProductGenre.sportsDrink => Color(0xFFE8EFFB),
  ProductGenre.energyDrink => Color(0xFFF1EAF7),
  ProductGenre.other => Color(0xFFEFEBF6),
  null => Color(0xFFEBEFF0),
};

void _drawBeverage(Canvas canvas, ProductGenre? genre) {
  final paint = Paint()
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  void mark(Path path, Color? fill, [Color? stroke, double width = 1]) {
    if (fill != null) {
      paint
        ..style = PaintingStyle.fill
        ..color = fill;
      canvas.drawPath(path, paint);
    }
    if (stroke != null) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = stroke;
      canvas.drawPath(path, paint);
    }
  }

  switch (genre) {
    case ProductGenre.tea:
      mark(
        Path()..addOval(const Rect.fromLTWH(19, 52.1, 28, 4.8)),
        const Color(0x2175472C),
      );
      canvas.save();
      canvas.translate(32, 32);
      canvas.rotate(-0.1396263402);
      canvas.translate(-32, -32);
      mark(
        Path()
          ..moveTo(26, 14)
          ..lineTo(38, 14)
          ..lineTo(38, 18)
          ..quadraticBezierTo(38, 20, 40, 22)
          ..lineTo(43, 26)
          ..quadraticBezierTo(44, 28, 44, 32)
          ..lineTo(44, 49)
          ..quadraticBezierTo(44, 53, 40, 54)
          ..lineTo(24, 54)
          ..quadraticBezierTo(20, 53, 20, 49)
          ..lineTo(20, 32)
          ..quadraticBezierTo(20, 28, 22, 25)
          ..lineTo(25, 21)
          ..quadraticBezierTo(26, 19, 26, 17)
          ..close(),
        const Color(0xFFD5964D),
        const Color(0xFF75472C),
        1.6,
      );
      mark(
        Path()
          ..moveTo(38, 21)
          ..quadraticBezierTo(43, 26, 43, 31)
          ..lineTo(43, 49)
          ..quadraticBezierTo(43, 53, 39, 53)
          ..lineTo(35, 53)
          ..quadraticBezierTo(39, 48, 39, 45)
          ..lineTo(39, 30)
          ..quadraticBezierTo(39, 25, 37, 23)
          ..close(),
        const Color(0xFFB47A39),
      );
      mark(
        Path()
          ..moveTo(24, 32)
          ..lineTo(24, 27)
          ..lineTo(28, 22),
        null,
        const Color(0xFFF6DDA4),
        2.3,
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(24, 10, 16, 6),
            const Radius.circular(1.6),
          ),
        ),
        const Color(0xFFE2C692),
        const Color(0xFF75472C),
        1.6,
      );
      mark(
        Path()
          ..moveTo(27, 11.5)
          ..lineTo(27, 14.5)
          ..moveTo(29.7, 11.5)
          ..lineTo(29.7, 14.5),
        null,
        const Color(0xFF75472C),
        0.8,
      );
      mark(
        Path()
          ..moveTo(25, 39)
          ..quadraticBezierTo(27, 31, 37, 31)
          ..quadraticBezierTo(38, 39, 28, 42)
          ..quadraticBezierTo(25, 41, 25, 39)
          ..close(),
        const Color(0xFFFFF2C8),
        const Color(0xFF75472C),
        1.5,
      );
      mark(
        Path()
          ..moveTo(26, 43)
          ..quadraticBezierTo(30, 37, 35, 34),
        null,
        const Color(0xFF75472C),
        1.3,
      );
      mark(
        Path()
          ..moveTo(24, 49)
          ..quadraticBezierTo(31, 51, 39, 49),
        null,
        const Color(0xFF75472C),
        1.2,
      );
      canvas.restore();
      return;
    case ProductGenre.greenTea:
      mark(
        Path()..addOval(const Rect.fromLTWH(19, 52.1, 28, 4.8)),
        const Color(0x21365F46),
      );
      canvas.save();
      canvas.translate(32, 32);
      canvas.rotate(0.1221730476);
      canvas.translate(-32, -32);
      mark(
        Path()
          ..moveTo(26, 17)
          ..lineTo(37, 17)
          ..lineTo(38, 21)
          ..lineTo(43, 24)
          ..quadraticBezierTo(46, 25, 46, 29)
          ..lineTo(45, 49)
          ..quadraticBezierTo(45, 53, 41, 53)
          ..lineTo(23, 53)
          ..quadraticBezierTo(19, 53, 19, 49)
          ..lineTo(18, 29)
          ..quadraticBezierTo(18, 26, 21, 24)
          ..lineTo(25, 21)
          ..close(),
        const Color(0xFF91AF70),
        const Color(0xFF365F46),
        1.6,
      );
      mark(
        Path()
          ..moveTo(38, 23)
          ..lineTo(43, 26)
          ..quadraticBezierTo(45, 27, 45, 30)
          ..lineTo(44, 49)
          ..quadraticBezierTo(44, 52, 41, 52)
          ..lineTo(38, 52)
          ..lineTo(39, 31)
          ..close(),
        const Color(0xFF6E925F),
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(24, 11, 15, 7),
            const Radius.circular(1.6),
          ),
        ),
        const Color(0xFFD7DEAD),
        const Color(0xFF365F46),
        1.6,
      );
      mark(
        Path()
          ..moveTo(27, 12.5)
          ..lineTo(27, 16.5)
          ..moveTo(29.7, 12.5)
          ..lineTo(29.7, 16.5),
        null,
        const Color(0xFF365F46),
        0.8,
      );
      mark(
        Path()
          ..moveTo(22, 31)
          ..lineTo(22, 28)
          ..lineTo(27, 24),
        null,
        const Color(0xFFE1EBBA),
        2.2,
      );
      mark(
        Path()
          ..moveTo(32, 40)
          ..quadraticBezierTo(24, 40, 23.7, 32)
          ..quadraticBezierTo(30.5, 31.8, 32, 40)
          ..close(),
        const Color(0xFFDFEAB9),
        const Color(0xFF365F46),
        1.35,
      );
      mark(
        Path()
          ..moveTo(31.5, 40)
          ..quadraticBezierTo(31, 31, 40, 29.3)
          ..quadraticBezierTo(41, 36, 31.5, 40)
          ..close(),
        const Color(0xFFF1F2C5),
        const Color(0xFF365F46),
        1.35,
      );
      mark(
        Path()
          ..moveTo(30.7, 44)
          ..quadraticBezierTo(31, 38, 36.6, 32.8),
        null,
        const Color(0xFF365F46),
        1.6,
      );
      mark(
        Path()
          ..moveTo(24, 48)
          ..lineTo(39, 48),
        null,
        const Color(0xFF365F46),
        1.2,
      );
      canvas.restore();
      return;
    case ProductGenre.coffee:
      mark(
        Path()..addOval(const Rect.fromLTWH(19, 52.1, 28, 4.8)),
        const Color(0x21593D33),
      );
      canvas.save();
      canvas.translate(32, 32);
      canvas.rotate(-0.1396263402);
      canvas.translate(-32, -32);
      mark(
        Path()
          ..moveTo(19, 18)
          ..lineTo(45, 18)
          ..lineTo(47, 21)
          ..lineTo(47, 48)
          ..quadraticBezierTo(47, 52, 43, 52)
          ..lineTo(21, 52)
          ..quadraticBezierTo(17, 52, 17, 48)
          ..lineTo(17, 21)
          ..close(),
        const Color(0xFF92634B),
        const Color(0xFF593D33),
        1.6,
      );
      mark(
        Path()
          ..moveTo(41.5, 19)
          ..lineTo(46.1, 21.3)
          ..lineTo(46.1, 47.8)
          ..quadraticBezierTo(46, 51, 42.6, 51)
          ..lineTo(40.6, 51)
          ..quadraticBezierTo(43.5, 47, 42.6, 27)
          ..close(),
        const Color(0xFF744C3B),
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(16.6, 16.6, 30.8, 3.6),
            const Radius.circular(1.6),
          ),
        ),
        const Color(0xFFD8C5AA),
        const Color(0xFF593D33),
        1.3,
      );
      mark(
        Path()
          ..moveTo(18.5, 50)
          ..quadraticBezierTo(32, 52, 45.3, 50),
        null,
        const Color(0xFFD8C5AA),
        1.4,
      );
      mark(
        Path()
          ..moveTo(20.4, 24)
          ..lineTo(20.4, 31),
        null,
        const Color(0xFFD8C5AA),
        1.8,
      );
      mark(
        Path()
          ..moveTo(27, 33)
          ..quadraticBezierTo(30, 27, 36, 28)
          ..quadraticBezierTo(41, 29, 39, 35)
          ..quadraticBezierTo(37, 42, 30, 43)
          ..quadraticBezierTo(24, 44, 24, 39)
          ..quadraticBezierTo(24, 36, 27, 33)
          ..close(),
        const Color(0xFFF4D7A7),
        const Color(0xFF694B37),
        1.4,
      );
      mark(
        Path()
          ..moveTo(36, 29.5)
          ..quadraticBezierTo(31, 32, 32, 35.5)
          ..quadraticBezierTo(32.8, 39, 28, 41.2),
        null,
        const Color(0xFF8A6345),
        1.75,
      );
      canvas.restore();
      return;
    case ProductGenre.water:
      mark(
        Path()..addOval(const Rect.fromLTWH(19, 52.1, 28, 4.8)),
        const Color(0x21426D84),
      );
      canvas.save();
      canvas.translate(32, 32);
      canvas.rotate(0.1047197551);
      canvas.translate(-32, -32);
      mark(
        Path()
          ..moveTo(27, 15)
          ..lineTo(36, 15)
          ..lineTo(36, 19)
          ..quadraticBezierTo(36, 20, 39, 22)
          ..quadraticBezierTo(44, 25, 44, 30)
          ..lineTo(44, 32)
          ..quadraticBezierTo(41, 35, 43.5, 37)
          ..lineTo(43.5, 48)
          ..quadraticBezierTo(43.5, 53, 39, 54)
          ..lineTo(25, 54)
          ..quadraticBezierTo(20, 53, 20, 49)
          ..lineTo(20, 38)
          ..quadraticBezierTo(23, 35, 20, 32)
          ..lineTo(20, 30)
          ..quadraticBezierTo(20, 26, 25, 22)
          ..quadraticBezierTo(27, 21, 27, 19)
          ..close(),
        const Color(0xFFB8DDE8),
        const Color(0xFF426D84),
        1.6,
      );
      mark(
        Path()
          ..moveTo(37, 23)
          ..quadraticBezierTo(43, 26, 43, 30)
          ..lineTo(43, 32)
          ..quadraticBezierTo(40, 35, 42.5, 37)
          ..lineTo(42.5, 48)
          ..quadraticBezierTo(42.5, 52.5, 39, 53)
          ..lineTo(36, 53)
          ..quadraticBezierTo(39, 49, 38.5, 45)
          ..lineTo(38.5, 30)
          ..close(),
        const Color(0xFF85B8C9),
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(25, 10, 13, 6),
            const Radius.circular(1.6),
          ),
        ),
        const Color(0xFF739FB4),
        const Color(0xFF426D84),
        1.6,
      );
      mark(
        Path()
          ..moveTo(28, 11.5)
          ..lineTo(28, 14.5)
          ..moveTo(30.7, 11.5)
          ..lineTo(30.7, 14.5),
        null,
        const Color(0xFF426D84),
        0.8,
      );
      mark(
        Path()
          ..moveTo(23, 30)
          ..quadraticBezierTo(23, 27, 27.4, 24),
        null,
        const Color(0xFFF7FCFC),
        2.6,
      );
      mark(
        Path()
          ..moveTo(32, 27)
          ..quadraticBezierTo(30.2, 30.2, 27.8, 33.6)
          ..quadraticBezierTo(24, 39.5, 28.3, 42)
          ..quadraticBezierTo(32.6, 44.5, 35.6, 41.2)
          ..quadraticBezierTo(38.5, 38.4, 35.7, 33.8)
          ..close(),
        const Color(0xFFE1F4F8),
        const Color(0xFF426D84),
        1.6,
      );
      mark(
        Path()
          ..moveTo(28.7, 38.3)
          ..quadraticBezierTo(28.8, 40, 30.3, 40.3),
        null,
        const Color(0xFF8AB9C8),
        1.4,
      );
      mark(
        Path()
          ..moveTo(23, 46)
          ..quadraticBezierTo(32, 47.5, 40, 46)
          ..moveTo(23.8, 50)
          ..quadraticBezierTo(31, 51.5, 39.5, 50),
        null,
        const Color(0xFF426D84),
        1.2,
      );
      canvas.restore();
      return;
    case ProductGenre.carbonated:
      mark(
        Path()..addOval(const Rect.fromLTWH(19, 52.1, 28, 4.8)),
        const Color(0x2134695F),
      );
      canvas.save();
      canvas.translate(32, 32);
      canvas.rotate(-0.1047197551);
      canvas.translate(-32, -32);
      mark(
        Path()
          ..moveTo(22, 14)
          ..lineTo(42, 14)
          ..lineTo(44, 17)
          ..lineTo(44, 49)
          ..quadraticBezierTo(44, 53, 40, 53)
          ..lineTo(24, 53)
          ..quadraticBezierTo(20, 53, 20, 49)
          ..lineTo(20, 17)
          ..close(),
        const Color(0xFF79BAA6),
        const Color(0xFF34695F),
        1.6,
      );
      mark(
        Path()
          ..moveTo(38.5, 15)
          ..lineTo(43.1, 17.3)
          ..lineTo(43.1, 48.8)
          ..quadraticBezierTo(43, 52, 39.6, 52)
          ..lineTo(37.6, 52)
          ..quadraticBezierTo(40.5, 48, 39.6, 23)
          ..close(),
        const Color(0xFF54A48F),
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(19.6, 12.6, 24.8, 3.6),
            const Radius.circular(1.6),
          ),
        ),
        const Color(0xFFDEECE0),
        const Color(0xFF34695F),
        1.3,
      );
      mark(
        Path()
          ..moveTo(21.5, 51)
          ..quadraticBezierTo(32, 53, 42.3, 51),
        null,
        const Color(0xFFDEECE0),
        1.4,
      );
      mark(
        Path()
          ..moveTo(23.4, 20)
          ..lineTo(23.4, 27),
        null,
        const Color(0xFFDEECE0),
        1.8,
      );
      mark(
        Path()..addOval(const Rect.fromLTWH(25.3, 31.3, 9.4, 9.4)),
        const Color(0xFFE8F7DF),
        const Color(0xFF34695F),
        1.6,
      );
      mark(
        Path()..addOval(const Rect.fromLTWH(33.3, 25.3, 5.4, 5.4)),
        const Color(0xFFD9F3D6),
        const Color(0xFF34695F),
        1.35,
      );
      mark(
        Path()..addOval(const Rect.fromLTWH(33.4, 40.9, 4.2, 4.2)),
        const Color(0xFFE6F9DD),
        const Color(0xFF34695F),
        1.15,
      );
      canvas.restore();
      return;
    case ProductGenre.juice:
      mark(
        Path()..addOval(const Rect.fromLTWH(19, 52.1, 28, 4.8)),
        const Color(0x21915238),
      );
      canvas.save();
      canvas.translate(32, 32);
      canvas.rotate(0.1221730476);
      canvas.translate(-32, -32);
      mark(
        Path()
          ..moveTo(20, 21)
          ..lineTo(24, 13)
          ..lineTo(40, 13)
          ..lineTo(45, 22)
          ..lineTo(45, 49)
          ..quadraticBezierTo(45, 51, 42, 52)
          ..lineTo(24, 54)
          ..quadraticBezierTo(22, 54, 22, 52)
          ..close(),
        const Color(0xFFEFA66C),
        const Color(0xFF915238),
        1.6,
      );
      mark(
        Path()
          ..moveTo(37, 23)
          ..lineTo(44.2, 21.5)
          ..lineTo(44.2, 49)
          ..quadraticBezierTo(44.2, 50.5, 42, 51)
          ..lineTo(37, 51.6)
          ..close(),
        const Color(0xFFD78B59),
      );
      mark(
        Path()
          ..moveTo(20, 21)
          ..lineTo(25, 14)
          ..lineTo(38, 14)
          ..lineTo(36.5, 22.2)
          ..close(),
        const Color(0xFFF8D4A2),
        const Color(0xFF915238),
        1.25,
      );
      mark(
        Path()
          ..moveTo(37, 22)
          ..lineTo(40, 14.5)
          ..lineTo(44.8, 21)
          ..close(),
        const Color(0xFFF3BA82),
        const Color(0xFF915238),
        1.25,
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(23.5, 10.8, 17, 4.2),
            const Radius.circular(0.9),
          ),
        ),
        const Color(0xFFF6C38A),
        const Color(0xFF915238),
        1.5,
      );
      mark(
        Path()
          ..moveTo(24.6, 33.3)
          ..lineTo(37, 32)
          ..quadraticBezierTo(38, 40, 31.8, 42)
          ..quadraticBezierTo(25.6, 43, 24.6, 33.3)
          ..close(),
        const Color(0xFFFBE5B6),
        const Color(0xFF915238),
        1.5,
      );
      mark(
        Path()
          ..moveTo(30.7, 34.7)
          ..lineTo(28.7, 38.3)
          ..moveTo(32.2, 34.8)
          ..lineTo(34.3, 37.6),
        null,
        const Color(0xFFBF7951),
        1.5,
      );
      canvas.restore();
      return;
    case ProductGenre.sportsDrink:
      mark(
        Path()..addOval(const Rect.fromLTWH(19, 52.1, 28, 4.8)),
        const Color(0x213C5E8A),
      );
      canvas.save();
      canvas.translate(32, 32);
      canvas.rotate(-0.1221730476);
      canvas.translate(-32, -32);
      mark(
        Path()
          ..moveTo(26.5, 17)
          ..lineTo(37.5, 17)
          ..lineTo(37.5, 20)
          ..lineTo(42, 24)
          ..quadraticBezierTo(45, 26, 44.8, 29)
          ..lineTo(43.5, 33)
          ..quadraticBezierTo(40.8, 38, 41.9, 41)
          ..lineTo(44.4, 47)
          ..quadraticBezierTo(45.8, 52, 41, 53.5)
          ..lineTo(23.4, 53.5)
          ..quadraticBezierTo(19, 53, 19.3, 49)
          ..lineTo(21.3, 41)
          ..quadraticBezierTo(22, 38, 20.5, 34)
          ..lineTo(19, 30)
          ..quadraticBezierTo(18, 26, 21.5, 23.8)
          ..lineTo(26.5, 20)
          ..close(),
        const Color(0xFF88ACDC),
        const Color(0xFF3C5E8A),
        1.6,
      );
      mark(
        Path()
          ..moveTo(40, 23.5)
          ..quadraticBezierTo(45.2, 25.7, 43.6, 30.5)
          ..lineTo(41, 36)
          ..quadraticBezierTo(39.6, 40, 42, 45.5)
          ..lineTo(43.5, 49)
          ..quadraticBezierTo(44.3, 52, 40.8, 52.5)
          ..lineTo(37, 52.5)
          ..quadraticBezierTo(40, 49, 38, 43)
          ..quadraticBezierTo(35.8, 38.2, 38.4, 32)
          ..close(),
        const Color(0xFF658FC5),
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(28, 8, 7.5, 5),
            const Radius.circular(1.1),
          ),
        ),
        const Color(0xFF476E9F),
        const Color(0xFF3C5E8A),
        1.3,
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(24, 12, 16, 6),
            const Radius.circular(1.6),
          ),
        ),
        const Color(0xFFDAE9F8),
        const Color(0xFF3C5E8A),
        1.6,
      );
      mark(
        Path()
          ..moveTo(27, 13.5)
          ..lineTo(27, 16.5)
          ..moveTo(29.7, 13.5)
          ..lineTo(29.7, 16.5),
        null,
        const Color(0xFF3C5E8A),
        0.8,
      );
      mark(
        Path()
          ..moveTo(23, 29)
          ..quadraticBezierTo(22.8, 26, 27.4, 23.5),
        null,
        const Color(0xFFE5F2FF),
        2.1,
      );
      mark(
        Path()
          ..moveTo(23.4, 35)
          ..lineTo(31, 31.4)
          ..lineTo(30.1, 35)
          ..lineTo(41.2, 30.5)
          ..lineTo(39.6, 35.8)
          ..lineTo(31.5, 40)
          ..lineTo(32.2, 36.7)
          ..lineTo(23.4, 41.2)
          ..close(),
        const Color(0xFFF4F8FA),
        const Color(0xFF3C5E8A),
        1.25,
      );
      mark(
        Path()
          ..moveTo(24.6, 48.8)
          ..quadraticBezierTo(32, 50.6, 39.3, 48.8),
        null,
        const Color(0xFF3C5E8A),
        1.25,
      );
      canvas.restore();
      return;
    case ProductGenre.energyDrink:
      mark(
        Path()..addOval(const Rect.fromLTWH(19, 52.1, 28, 4.8)),
        const Color(0x214A405E),
      );
      canvas.save();
      canvas.translate(32, 32);
      canvas.rotate(0.0872664626);
      canvas.translate(-32, -32);
      mark(
        Path()
          ..moveTo(24.2, 11.8)
          ..lineTo(39.8, 11.8)
          ..lineTo(41.8, 14.8)
          ..lineTo(41.8, 49.8)
          ..quadraticBezierTo(41.8, 53.8, 37.8, 53.8)
          ..lineTo(26.2, 53.8)
          ..quadraticBezierTo(22.2, 53.8, 22.2, 49.8)
          ..lineTo(22.2, 14.8)
          ..close(),
        const Color(0xFF7A6A90),
        const Color(0xFF4A405E),
        1.6,
      );
      mark(
        Path()
          ..moveTo(36.3, 12.8)
          ..lineTo(40.9, 15.1)
          ..lineTo(40.9, 49.6)
          ..quadraticBezierTo(40.8, 52.8, 37.4, 52.8)
          ..lineTo(35.4, 52.8)
          ..quadraticBezierTo(38.3, 48.8, 37.4, 20.8)
          ..close(),
        const Color(0xFF665676),
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(21.8, 10.4, 20.4, 3.6),
            const Radius.circular(1.6),
          ),
        ),
        const Color(0xFFDDD2DF),
        const Color(0xFF4A405E),
        1.3,
      );
      mark(
        Path()
          ..moveTo(23.7, 51.8)
          ..quadraticBezierTo(32, 53.8, 40.1, 51.8),
        null,
        const Color(0xFFDDD2DF),
        1.4,
      );
      mark(
        Path()
          ..moveTo(25.6, 17.8)
          ..lineTo(25.6, 24.8),
        null,
        const Color(0xFFDDD2DF),
        1.8,
      );
      mark(
        Path()
          ..moveTo(34.4, 22.8)
          ..lineTo(25.8, 35)
          ..lineTo(31.5, 35)
          ..lineTo(29.6, 43.2)
          ..lineTo(38.9, 29.6)
          ..lineTo(33.5, 29.6)
          ..close(),
        const Color(0xFFF8C37F),
        const Color(0xFF4A405E),
        1.25,
      );
      canvas.restore();
      return;
    case ProductGenre.other:
      mark(
        Path()..addOval(const Rect.fromLTWH(19, 52.1, 28, 4.8)),
        const Color(0x21665578),
      );
      canvas.save();
      canvas.translate(32, 32);
      canvas.rotate(-0.1047197551);
      canvas.translate(-32, -32);
      mark(
        Path()
          ..moveTo(25, 16)
          ..lineTo(39, 16)
          ..lineTo(39, 19.6)
          ..lineTo(43.5, 24.5)
          ..quadraticBezierTo(45.3, 27, 45.3, 31)
          ..lineTo(45.3, 48)
          ..quadraticBezierTo(45.3, 53, 41, 53)
          ..lineTo(23.5, 53)
          ..quadraticBezierTo(18.7, 53, 18.7, 48)
          ..lineTo(18.7, 31)
          ..quadraticBezierTo(18.7, 27.2, 21.3, 24.5)
          ..lineTo(25, 19.6)
          ..close(),
        const Color(0xFFB1A1C4),
        const Color(0xFF665578),
        1.6,
      );
      mark(
        Path()
          ..moveTo(39, 21)
          ..lineTo(43.2, 26)
          ..quadraticBezierTo(44.6, 28, 44.5, 32)
          ..lineTo(44.5, 48)
          ..quadraticBezierTo(44.5, 52, 41, 52)
          ..lineTo(37.5, 52)
          ..lineTo(38.8, 47)
          ..close(),
        const Color(0xFF9586AD),
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(23, 11, 18, 6),
            const Radius.circular(1.6),
          ),
        ),
        const Color(0xFFDFD4E4),
        const Color(0xFF665578),
        1.6,
      );
      mark(
        Path()
          ..moveTo(26, 12.5)
          ..lineTo(26, 15.5)
          ..moveTo(28.7, 12.5)
          ..lineTo(28.7, 15.5),
        null,
        const Color(0xFF665578),
        0.8,
      );
      mark(
        Path()
          ..moveTo(23.1, 30)
          ..quadraticBezierTo(23.1, 27, 26.4, 24),
        null,
        const Color(0xFFEFE5F3),
        2.1,
      );
      mark(
        Path()
          ..moveTo(31.2, 28.8)
          ..quadraticBezierTo(32.3, 34.2, 37.4, 35.9)
          ..quadraticBezierTo(32.8, 36.9, 30.6, 42.6)
          ..quadraticBezierTo(30.1, 37.6, 24.9, 35.4)
          ..quadraticBezierTo(29.4, 34.3, 31.2, 28.8)
          ..close(),
        const Color(0xFFEAE0EF),
        const Color(0xFF665578),
        1.4,
      );
      mark(
        Path()..addOval(const Rect.fromLTWH(36.5, 28.4, 3.2, 3.2)),
        const Color(0xFFEEE4EE),
      );
      mark(
        Path()
          ..moveTo(24, 48)
          ..quadraticBezierTo(31.8, 49.3, 40.1, 48),
        null,
        const Color(0xFF665578),
        1.25,
      );
      canvas.restore();
      return;
    case null:
      mark(
        Path()..addOval(const Rect.fromLTWH(19, 52.1, 28, 4.8)),
        const Color(0x2164757A),
      );
      canvas.save();
      canvas.translate(32, 32);
      canvas.rotate(0);
      canvas.translate(-32, -32);
      mark(
        Path()
          ..moveTo(26.5, 17)
          ..lineTo(37.5, 17)
          ..lineTo(37.5, 21)
          ..quadraticBezierTo(37.5, 22, 40.5, 25)
          ..quadraticBezierTo(44, 28.3, 44, 32)
          ..lineTo(44, 48.8)
          ..quadraticBezierTo(44, 53, 39.5, 53)
          ..lineTo(24.5, 53)
          ..quadraticBezierTo(20, 53, 20, 48.8)
          ..lineTo(20, 32)
          ..quadraticBezierTo(20, 28.6, 23.5, 25)
          ..quadraticBezierTo(26.5, 22, 26.5, 21)
          ..close(),
        const Color(0xFFB4C2C5),
        const Color(0xFF64757A),
        1.6,
      );
      mark(
        Path()
          ..moveTo(38.5, 25)
          ..quadraticBezierTo(43.3, 28.7, 43.2, 32)
          ..lineTo(43.2, 49)
          ..quadraticBezierTo(43, 52, 40, 52)
          ..lineTo(37.2, 52)
          ..quadraticBezierTo(39, 49.2, 38.6, 46)
          ..lineTo(38.6, 32)
          ..close(),
        const Color(0xFF9BAEAF),
      );
      mark(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(24.5, 12, 15, 6),
            const Radius.circular(1.6),
          ),
        ),
        const Color(0xFFDDE5E5),
        const Color(0xFF64757A),
        1.6,
      );
      mark(
        Path()
          ..moveTo(27.5, 13.5)
          ..lineTo(27.5, 16.5)
          ..moveTo(30.2, 13.5)
          ..lineTo(30.2, 16.5),
        null,
        const Color(0xFF64757A),
        0.8,
      );
      mark(
        Path()
          ..moveTo(23.5, 32)
          ..quadraticBezierTo(23.5, 29.2, 26.8, 26.8),
        null,
        const Color(0xFFF0F4F3),
        2,
      );
      mark(
        Path()..addOval(const Rect.fromLTWH(25.45, 35.95, 2.7, 2.7)),
        const Color(0xFF64757A),
      );
      mark(
        Path()..addOval(const Rect.fromLTWH(30.65, 35.95, 2.7, 2.7)),
        const Color(0xFF64757A),
      );
      mark(
        Path()..addOval(const Rect.fromLTWH(35.85, 35.95, 2.7, 2.7)),
        const Color(0xFF64757A),
      );
      canvas.restore();
      return;
  }
}
