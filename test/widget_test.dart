import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mahjong_client/main.dart';

void main() {

  const sizes = <Size>[
    Size(320, 568),
    Size(360, 640),
    Size(390, 844),
    Size(768, 1024),
    Size(844, 390),
  ];

  for (final s in sizes) {
    testWidgets('连接页 ${s.width.toInt()}x${s.height.toInt()} 无溢出',
        (tester) async {
      tester.view.physicalSize = s;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final errors = <FlutterErrorDetails>[];
      final old = FlutterError.onError;
      FlutterError.onError = errors.add;

      await tester.pumpWidget(const MahjongApp());
      await tester.pump(const Duration(milliseconds: 100));

      FlutterError.onError = old;
      expect(errors, isEmpty);
      expect(find.text('连接服务器'), findsOneWidget);
    });
  }
}
