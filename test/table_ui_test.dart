import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mahjong_client/engine/tiles.dart';
import 'package:mahjong_client/game_client.dart';
import 'package:mahjong_client/models.dart';
import 'package:mahjong_client/widgets/table_3d.dart';

Tile t(int s, int n) => Tile(suit: s, num: n);

GameClient buildClient() {
  final c = GameClient();
  c.connected = true;
  c.offline = true;
  c.rule = MahjongRule.sichuan;
  c.inGame = true;
  c.mySeat = 0;
  c.playerNames = ['我', '下家', '对家', '上家'];
  c.hand = [
    t(0, 1), t(0, 2), t(0, 3), t(1, 4), t(1, 5),
    t(1, 6), t(2, 7), t(2, 8), t(2, 9), t(0, 5),
    t(0, 5), t(1, 9), t(1, 9), t(2, 2),
  ];
  c.current = 0;
  c.phase = 'discard';
  c.wall = 42;
  c.dealer = 0;
  c.myQue = 1;
  c.allQue = [1, 0, 2, -1];
  c.seatHandCounts = [13, 13, 13, 13];
  // 每家 18 张弃牌，验证「全部弃牌常驻」不会溢出。
  List<Tile> many(int base) => List.generate(
        18,
        (i) => t((base + i) % 3, (i % 9) + 1),
      );
  c.seatDiscards = [many(0), many(1), many(2), many(3)];
  c.revealedHands = [
    c.hand,
    [t(0, 1), t(0, 2), t(0, 3), t(1, 1), t(1, 2), t(1, 3), t(2, 1), t(2, 2), t(2, 3), t(3, 1), t(4, 1)],
    [t(0, 4), t(0, 5), t(0, 6), t(1, 4), t(1, 5), t(1, 6), t(2, 4), t(2, 5), t(2, 6), t(3, 2), t(4, 2)],
    [t(0, 7), t(0, 8), t(0, 9), t(1, 7), t(1, 8), t(1, 9), t(2, 7), t(2, 8), t(2, 9), t(3, 3), t(4, 3)],
  ];
  c.seatMelds = [
    [
      {'type': 0, 'tiles': [t(0, 4), t(0, 4), t(0, 4)]},
      {'type': 1, 'tiles': [t(2, 6), t(2, 6), t(2, 6), t(2, 6)]},
    ],
    [
      {'type': 2, 'tiles': [t(1, 8), t(1, 8), t(1, 8), t(1, 8)]},
    ],
    [
      {'type': 3, 'tiles': [t(0, 6), t(0, 6), t(0, 6), t(0, 6)]},
    ],
    const [],
  ];
  return c;
}

void main() {
  Future<void> render(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final c = buildClient();
    final errors = <FlutterErrorDetails>[];
    final oldOnError = FlutterError.onError;
    FlutterError.onError = errors.add;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Table3D(client: c, onHandTap: (_, _) {}),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    FlutterError.onError = oldOnError;
    for (final e in errors) {
      debugPrint('=== UI ERROR ===\n$e');
    }
    expect(errors, isEmpty);
    // 全场副露标签都应出现
    expect(find.text('碰'), findsWidgets);
    expect(find.text('暗杠'), findsWidgets);
    expect(find.text('明杠'), findsWidgets);
    expect(find.text('补杠'), findsWidgets);
    // 定缺标注
    expect(find.textContaining('缺筒'), findsWidgets);
  }

  const sizes = <Size>[
    Size(320, 568), // 小屏手机
    Size(360, 640), // 常见安卓
    Size(390, 844), // iPhone 竖屏
    Size(430, 932), // 大屏手机
    Size(768, 1024), // iPad 竖屏
    Size(1024, 768), // iPad 横屏
    Size(667, 375), // 手机横屏
    Size(844, 390), // 刘海屏横屏
  ];

  for (final s in sizes) {
    testWidgets('渲染 ${s.width.toInt()}x${s.height.toInt()} 无溢出',
        (tester) async {
      await render(tester, s);
    });
  }
}
