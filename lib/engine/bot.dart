import 'dart:math' as math;

import '../models.dart';
import 'shanten.dart';
import 'tiles.dart';

/// 机器人难度。
class BotLevel {
  static const int easy = 0;
  static const int normal = 1;
  static const int hard = 2;
  static String name(int l) {
    switch (l) {
      case easy:
        return '简单';
      case normal:
        return '普通';
      default:
        return '困难';
    }
  }
}

class MahjongBot {
  final int level;
  final math.Random rng;

  MahjongBot({this.level = BotLevel.hard, math.Random? random})
      : rng = random ?? math.Random();

  /// 选择弃牌。
  Tile chooseDiscard(
    String rule, {
    required List<Tile> hand,
    required List<Meld> melds,
    required Map<int, int> remaining,
    int excludeSuit = -1,
  }) {
    if (hand.isEmpty) {
      return Tile(suit: 0, num: 1);
    }
    final hasQue = excludeSuit >= 0 && hand.any((t) => t.suit == excludeSuit);
    if (level == BotLevel.easy && !hasQue) {
      return hand[rng.nextInt(hand.length)];
    }

    final allowSeven = melds.isEmpty;
    final evals = evaluateDiscards(
      rule,
      hand: hand,
      melds: melds,
      remaining: remaining,
      excludeSuit: excludeSuit,
      allowSevenPairs: allowSeven,
    );
    if (evals.isEmpty) return hand.first;

    if (level == BotLevel.normal) {
      // 普通：只看向听，随机打破平局
      evals.sort((a, b) => a.shanten.compareTo(b.shanten));
      final bestSh = evals.first.shanten;
      final pool = evals.where((e) => e.shanten == bestSh).toList();
      return pool[rng.nextInt(pool.length)].tile;
    }

    evals.sort((a, b) {
      if (a.shanten != b.shanten) return a.shanten.compareTo(b.shanten);
      if (a.ukeire != b.ukeire) return b.ukeire.compareTo(a.ukeire);
      return _safety(a.tile).compareTo(_safety(b.tile));
    });
    final bestSh = evals.first.shanten;
    final bestUke = evals
        .where((e) => e.shanten == bestSh)
        .map((e) => e.ukeire)
        .fold<int>(0, math.max);
    final pool = evals
        .where((e) => e.shanten == bestSh && e.ukeire == bestUke)
        .toList();
    return pool[rng.nextInt(pool.length)].tile;
  }

  /// 越大的越优先打出（孤张/幺九/风箭更安全）。
  int _safety(Tile t) {
    if (t.suit >= 3) return 2;
    if (t.num == 1 || t.num == 9) return 1;
    return 0;
  }

  /// 川麻换三张：返回 3 张同花色牌。
  List<Tile> chooseExchange(List<Tile> hand) {
    // 按花色分组
    final bySuit = <int, List<Tile>>{};
    for (final t in hand) {
      if (t.suit > 2) continue;
      (bySuit[t.suit] ??= []).add(t);
    }
    if (bySuit.isEmpty) return hand.take(3).toList();

    // 计算每门“价值”：对子/刻子/搭子越多越不舍得换
    int suitValue(List<Tile> tiles) {
      final c = countTiles(tiles);
      var v = 0;
      c.forEach((id, n) {
        if (n >= 3) {
          v += 6;
        } else if (n == 2) {
          v += 3;
        }
      });
      final ids = c.keys.map((e) => e).toList()..sort();
      for (final id in ids) {
        if (id ~/ 10 > 2) continue;
        if (id % 10 <= 7 && c.containsKey(id + 1) && c.containsKey(id + 2)) {
          v += 5;
        } else if (id % 10 <= 8 && c.containsKey(id + 1)) {
          v += 2;
        } else if (id % 10 <= 7 && c.containsKey(id + 2)) {
          v += 1;
        }
      }
      return v + tiles.length;
    }

    // 选择价值最低且可提供 3 张的花色
    int? pick;
    var pickVal = 1 << 30;
    bySuit.forEach((suit, tiles) {
      if (tiles.length < 3) return;
      final v = suitValue(tiles);
      if (v < pickVal || (v == pickVal && (pick == null || suit < pick!))) {
        pickVal = v;
        pick = suit;
      }
    });
    // 没有同花色 3 张时，取牌数最少的花色
    pick ??= bySuit.keys
        .reduce((a, b) => bySuit[a]!.length <= bySuit[b]!.length ? a : b);

    final pool = bySuit[pick]!;
    // 选择最没用的 3 张（先孤张，后边张）
    final sorted = List<Tile>.from(pool);
    final c = countTiles(sorted);
    sorted.sort((a, b) {
      int score(Tile t) {
        final n = c[t.id] ?? 1;
        var s = n * 10;
        if (t.num == 1 || t.num == 9) s += 1;
        if (n == 1) {
          final hasPrev = c.containsKey(t.id - 1);
          final hasNext = c.containsKey(t.id + 1);
          if (!hasPrev && !hasNext) s -= 5;
        }
        return s;
      }

      return score(a).compareTo(score(b));
    });
    return sorted.take(3).toList();
  }

  /// 川麻定缺：返回花色 0/1/2。
  int chooseDingque(List<Tile> hand) {
    final counts = [0, 0, 0];
    for (final t in hand) {
      if (t.suit <= 2) counts[t.suit]++;
    }
    var best = 0;
    for (var i = 1; i < 3; i++) {
      if (counts[i] < counts[best]) best = i;
    }
    return best;
  }

  bool shouldPung(
    String rule, {
    required List<Tile> hand,
    required List<Meld> melds,
    required Tile tile,
  }) {
    if (countId(hand, tile.id) < 2) return false;
    // 已在打七对则不碰
    if (melds.isEmpty) {
      final sp = Shanten.sevenPairs(hand);
      final st = Shanten.standard(hand, melds: melds.length);
      if (sp <= st) return false;
    }
    final before = Shanten.forRule(rule, hand, melds: melds.length);
    final rest = removeN(hand, tile, 2)!;
    final after = Shanten.forRule(
      rule,
      rest,
      melds: melds.length + 1,
      allowSevenPairs: false,
    );
    if (level == BotLevel.easy) return rng.nextBool();
    if (level == BotLevel.normal) return after <= before;
    return after < before || (after == before && after <= 2);
  }

  bool shouldAnKong(
    String rule, {
    required List<Tile> hand,
    required List<Meld> melds,
    required Tile tile,
  }) {
    if (countId(hand, tile.id) < 4) return false;
    if (melds.isEmpty) {
      final sp = Shanten.sevenPairs(hand);
      final st = Shanten.standard(hand, melds: 0);
      if (sp < st) return false; // 冲七对不杠
    }
    if (level == BotLevel.easy) return rng.nextBool();
    return true;
  }

  bool shouldJiaKong(
    String rule, {
    required List<Tile> hand,
    required List<Meld> melds,
    required Tile tile,
  }) {
    if (countId(hand, tile.id) < 1) return false;
    if (findPungMeldIndex(melds, tile) < 0) return false;
    if (level == BotLevel.easy) return rng.nextBool();
    return true;
  }
}
