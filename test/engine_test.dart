import 'package:flutter_test/flutter_test.dart';
import 'package:mahjong_client/engine/bot.dart';
import 'package:mahjong_client/engine/local_server.dart';
import 'package:mahjong_client/engine/shanten.dart';
import 'package:mahjong_client/engine/tiles.dart';
import 'package:mahjong_client/engine/win.dart';
import 'package:mahjong_client/models.dart';

Tile t(int suit, int num) => Tile(suit: suit, num: num);

void main() {
  group('基础牌型', () {
    test('标准胡牌 4面子+将', () {
      final hand = [
        t(0, 1), t(0, 1), t(0, 1),
        t(0, 2), t(0, 3), t(0, 4),
        t(0, 5), t(0, 6), t(0, 7),
        t(0, 9), t(0, 9), t(0, 9),
        t(1, 5), t(1, 5),
      ];
      expect(canWinStandard(hand), isTrue);
    });

    test('未成型的牌不能胡', () {
      final hand = [
        t(0, 1), t(0, 2), t(0, 4),
        t(0, 5), t(0, 6), t(0, 8),
        t(0, 9), t(1, 1), t(1, 3),
        t(1, 5), t(1, 7), t(1, 9),
        t(2, 2), t(2, 4),
      ];
      expect(canWinStandard(hand), isFalse);
    });

    test('七对', () {
      final hand = [
        t(0, 1), t(0, 1), t(0, 2), t(0, 2), t(0, 3), t(0, 3),
        t(1, 4), t(1, 4), t(1, 5), t(1, 5), t(2, 6), t(2, 6),
        t(2, 7), t(2, 7),
      ];
      expect(canSevenPairs(hand), isTrue);
      expect(canLuxurySevenPairs(hand), isFalse);
    });

    test('国士无双', () {
      final hand = [
        t(0, 1), t(0, 9), t(1, 1), t(1, 9), t(2, 1), t(2, 9),
        t(3, 1), t(3, 2), t(3, 3), t(3, 4),
        t(4, 1), t(4, 2), t(4, 3),
        t(0, 1),
      ];
      expect(canThirteenOrphans(hand), isTrue);
    });
  });

  group('向听数', () {
    test('和牌为 -1', () {
      final hand = [
        t(0, 1), t(0, 1), t(0, 1),
        t(0, 2), t(0, 3), t(0, 4),
        t(0, 5), t(0, 6), t(0, 7),
        t(0, 9), t(0, 9), t(0, 9),
        t(1, 5), t(1, 5),
      ];
      expect(Shanten.standard(hand), -1);
    });

    test('听牌为 0', () {
      final hand = [
        t(0, 1), t(0, 1), t(0, 1),
        t(0, 2), t(0, 3), t(0, 4),
        t(0, 5), t(0, 6), t(0, 7),
        t(0, 9), t(0, 9),
        t(1, 5), t(1, 5),
      ];
      expect(Shanten.standard(hand), 0);
    });

    test('七对向听', () {
      final hand = [
        t(0, 1), t(0, 1), t(0, 2), t(0, 2), t(0, 3), t(0, 3),
        t(1, 4), t(1, 4), t(1, 5), t(1, 5), t(2, 6), t(2, 6),
        t(2, 7),
      ];
      expect(Shanten.sevenPairs(hand), 0);
    });

    test('七对向听：龙七对（四张）本已胡为 -1', () {
      // 1 个四张 + 5 对 = 14 张，实为胡牌；旧公式把四张只算 1 对会错判为 1。
      final hand = [
        t(0, 1), t(0, 1), t(0, 1), t(0, 1), // 四张万1（可拆 2 对）
        t(0, 2), t(0, 2),
        t(1, 3), t(1, 3),
        t(1, 4), t(1, 4),
        t(2, 5), t(2, 5),
        t(2, 6), t(2, 6),
      ];
      expect(Shanten.sevenPairs(hand), -1);
    });

    test('七对向听：龙七对听牌为 0', () {
      // 1 个四张 + 4 对 + 1 单张 = 13 张，摸单张成对即胡 => 听牌。
      final hand = [
        t(0, 1), t(0, 1), t(0, 1), t(0, 1),
        t(0, 2), t(0, 2),
        t(1, 3), t(1, 3),
        t(1, 4), t(1, 4),
        t(2, 5), t(2, 5),
        t(2, 6),
      ];
      expect(Shanten.sevenPairs(hand), 0);
    });

    test('七对向听：双龙七对（两个四张）本已胡为 -1', () {
      final hand = [
        t(0, 1), t(0, 1), t(0, 1), t(0, 1), // 四张万1
        t(1, 2), t(1, 2), t(1, 2), t(1, 2), // 四张筒2
        t(0, 3), t(0, 3),
        t(1, 4), t(1, 4),
        t(2, 5), t(2, 5),
      ];
      expect(Shanten.sevenPairs(hand), -1);
    });
  });

  group('广东大和', () {
    test('清一色可胡且番数≥3', () {
      final hand = [
        t(0, 1), t(0, 1), t(0, 1),
        t(0, 2), t(0, 3), t(0, 4),
        t(0, 5), t(0, 6), t(0, 7),
        t(0, 8), t(0, 8), t(0, 8),
        t(0, 9), t(0, 9),
      ];
      final s = evaluateWin(
        MahjongRule.guangdong,
        hand,
        const [],
        const WinContext(),
      );
      expect(s, isNotNull);
      expect(s!.fan, greaterThanOrEqualTo(3));
    });

    test('小胡型不达起胡番数', () {
      final hand = [
        t(0, 1), t(0, 2), t(0, 3),
        t(1, 4), t(1, 5), t(1, 6),
        t(2, 7), t(2, 8), t(2, 9),
        t(3, 1), t(3, 1), t(3, 1),
        t(1, 9), t(1, 9),
      ];
      final s = evaluateWin(
        MahjongRule.guangdong,
        hand,
        const [],
        const WinContext(),
      );
      expect(s, isNull);
    });
  });

  group('贵阳捉鸡', () {
    test('平胡不足 3 番不能胡', () {
      final hand = [
        t(0, 1), t(0, 2), t(0, 3),
        t(0, 4), t(0, 5), t(0, 6),
        t(1, 1), t(1, 2), t(1, 3),
        t(1, 7), t(1, 7), t(1, 7),
        t(2, 9), t(2, 9),
      ];
      expect(
        evaluateWin(MahjongRule.guiyang, hand, const [], const WinContext()),
        isNull,
      );
    });

    test('七对达到起胡番数', () {
      final hand = [
        t(0, 1), t(0, 1), t(0, 2), t(0, 2), t(0, 3), t(0, 3),
        t(1, 4), t(1, 4), t(1, 5), t(1, 5), t(2, 6), t(2, 6),
        t(2, 7), t(2, 7),
      ];
      final s = evaluateWin(
        MahjongRule.guiyang,
        hand,
        const [],
        const WinContext(),
      );
      expect(s, isNotNull);
      expect(s!.fan, greaterThanOrEqualTo(3));
    });
  });

  group('川麻', () {
    test('定缺已清可胡，含定缺花色不可胡', () {
      final hand = [
        t(0, 1), t(0, 1), t(0, 1),
        t(0, 2), t(0, 3), t(0, 4),
        t(1, 2), t(1, 3), t(1, 4),
        t(1, 6), t(1, 7), t(1, 8),
        t(1, 5), t(1, 5),
      ];
      expect(sichuanCanWin(hand, const [], 2), isTrue); // 缺条，手中无条
      expect(sichuanCanWin(hand, const [], 0), isFalse); // 缺万，手中有万
    });
  });

  group('工具', () {
    test('换三张方向', () {
      expect(exchangeDir(3), isNotNull);
      for (var dice = 2; dice <= 12; dice++) {
        expect([1, 2, 3].contains(exchangeDir(dice)), isTrue);
      }
    });

    test('剩余牌计数', () {
      final rem = remainingTiles([t(0, 1)], honors: true);
      expect(rem[t(0, 1).id], 3);
      expect(rem.length, 34);
    });

    test('机器人难度枚举', () {
      expect(BotLevel.name(BotLevel.hard), '困难');
    });

    test('本地服务器可构造', () {
      final s = LocalServer(rule: MahjongRule.tuidaohu, emit: (_, _) {});
      expect(s.wallAvail(), 0);
      s.dispose();
    });
  });
}
