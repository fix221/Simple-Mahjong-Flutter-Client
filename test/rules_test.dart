import 'package:flutter_test/flutter_test.dart';
import 'package:mahjong_client/engine/tiles.dart';
import 'package:mahjong_client/engine/win.dart';
import 'package:mahjong_client/models.dart';

Tile t(int s, int n) => Tile(suit: s, num: n);

List<Tile> many(List<(int, int)> items) =>
    [for (final (s, n) in items) t(s, n)];

void main() {
  group('川麻规则', () {
    test('七对可以胡且番数正确', () {
      final hand = many([
        (0, 1), (0, 1), (0, 2), (0, 2), (0, 3), (0, 3), (0, 4),
        (0, 4), (0, 5), (0, 5), (0, 6), (0, 6), (0, 7), (0, 7),
      ]);
      expect(sichuanCanWin(hand, const [], 2), isTrue);
      final s = evaluateWin(
        MahjongRule.sichuan,
        hand,
        const [],
        const WinContext(que: 2),
      );
      expect(s, isNotNull);
      expect(s!.fan, greaterThanOrEqualTo(7));
    });

    test('清一色番数', () {
      final hand = many([
        (0, 1), (0, 1), (0, 1), (0, 2), (0, 3), (0, 4),
        (0, 5), (0, 6), (0, 7), (0, 8), (0, 8), (0, 8), (0, 9), (0, 9),
      ]);
      final s = evaluateWin(
        MahjongRule.sichuan,
        hand,
        const [],
        const WinContext(que: 2),
      );
      expect(s, isNotNull);
      expect(s!.fan, greaterThanOrEqualTo(7));
    });

    test('自摸加番', () {
      final hand = many([
        (0, 1), (0, 1), (0, 1), (0, 2), (0, 3), (0, 4),
        (1, 5), (1, 6), (1, 7), (1, 8), (1, 8), (1, 8), (1, 9), (1, 9),
      ]);
      final base = evaluateWin(
          MahjongRule.sichuan, hand, const [], const WinContext(que: 2));
      final self = evaluateWin(
          MahjongRule.sichuan,
          hand,
          const [],
          const WinContext(que: 2, selfDraw: true));
      expect(base, isNotNull);
      expect(self, isNotNull);
      expect(self!.fan, base!.fan + 1);
    });
  });

  group('广东大和', () {
    test('大三元', () {
      final hand = many([
        (4, 1), (4, 1), (4, 1),
        (4, 2), (4, 2), (4, 2),
        (4, 3), (4, 3), (4, 3),
        (0, 1), (0, 1), (0, 1),
        (0, 9), (0, 9),
      ]);
      final s = evaluateWin(
          MahjongRule.guangdong, hand, const [], const WinContext());
      expect(s, isNotNull);
      expect(s!.names.contains('大三元'), isTrue);
    });

    test('小三元', () {
      final hand = many([
        (4, 1), (4, 1), (4, 1),
        (4, 2), (4, 2), (4, 2),
        (4, 3), (4, 3),
        (0, 1), (0, 2), (0, 3),
        (1, 5), (1, 6), (1, 7),
      ]);
      final s = evaluateWin(
          MahjongRule.guangdong, hand, const [], const WinContext());
      expect(s, isNotNull);
      expect(s!.names.contains('小三元'), isTrue);
    });

    test('混一色', () {
      final hand = many([
        (0, 1), (0, 1), (0, 1),
        (0, 2), (0, 3), (0, 4),
        (0, 5), (0, 6), (0, 7),
        (3, 1), (3, 1), (3, 1),
        (4, 3), (4, 3),
      ]);
      final s = evaluateWin(
          MahjongRule.guangdong, hand, const [], const WinContext());
      expect(s, isNotNull);
      expect(s!.names.contains('混一色'), isTrue);
    });

    test('碰碰胡', () {
      final hand = many([
        (0, 1), (0, 1), (0, 1),
        (1, 2), (1, 2), (1, 2),
        (2, 3), (2, 3), (2, 3),
        (0, 4), (0, 4), (0, 4),
        (1, 9), (1, 9),
      ]);
      final s = evaluateWin(
          MahjongRule.guangdong, hand, const [], const WinContext());
      expect(s, isNotNull);
      expect(s!.names.contains('碰碰胡'), isTrue);
    });
  });

  group('贵阳捉鸡', () {
    test('对对胡达到起胡番数', () {
      final hand = many([
        (0, 1), (0, 1), (0, 1),
        (1, 2), (1, 2), (1, 2),
        (2, 3), (2, 3), (2, 3),
        (0, 4), (0, 4), (0, 4),
        (1, 5), (1, 5),
      ]);
      final s = evaluateWin(
          MahjongRule.guiyang, hand, const [], const WinContext());
      expect(s, isNotNull);
      expect(s!.fan, greaterThanOrEqualTo(3));
    });
  });

  group('推倒胡', () {
    test('七对可胡', () {
      final hand = many([
        (0, 1), (0, 1), (0, 2), (0, 2), (0, 3), (0, 3), (0, 4),
        (0, 4), (1, 5), (1, 5), (2, 6), (2, 6), (3, 1), (3, 1),
      ]);
      expect(tuidaohuCanWin(hand), isTrue);
    });

    test('对对胡/全刻子判定', () {
      final pungs = many([
        (0, 1), (0, 1), (0, 1),
        (1, 2), (1, 2), (1, 2),
        (2, 3), (2, 3), (2, 3),
        (0, 4), (0, 4), (0, 4),
        (1, 5), (1, 5),
      ]);
      expect(canAllPungs(pungs, const []), isTrue);
      final seq = many([
        (0, 1), (0, 2), (0, 3),
        (1, 2), (1, 3), (1, 4),
        (2, 3), (2, 4), (2, 5),
        (0, 4), (0, 4), (0, 4),
        (1, 5), (1, 5),
      ]);
      expect(canAllPungs(seq, const []), isFalse);
    });
  });
}
