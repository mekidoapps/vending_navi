import 'package:flutter/material.dart';

abstract final class V2Shadows {
  static const List<BoxShadow> subtle = <BoxShadow>[
    BoxShadow(color: Color(0x0D0F3850), blurRadius: 5, offset: Offset(0, 2)),
  ];

  static const List<BoxShadow> mapFloating = <BoxShadow>[
    BoxShadow(color: Color(0x160F3850), blurRadius: 8, offset: Offset(0, 3)),
  ];
}
