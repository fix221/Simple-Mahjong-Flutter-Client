import 'dart:math' as math;

import '../models.dart';
import 'tiles.dart';

/// 向听数工具：标准型 DFS + 七对 / 十三么。
class Shanten {
  Shanten._();

  static const int _inf = 99;

  static List<int> counts34(List<Tile> tiles, {int excludeSuit = -1}) {
    final c = List<int>.filled(34, 0);
    for (final t in tiles) {
      if (t.suit == excludeSuit) continue;
      c[to34(t)]++;
    }
    return c;
  }

  /// 标准型向听数（含副露，返回 -1 表示和牌）。
  static int standard(List<Tile> tiles, {int melds = 0, int excludeSuit = -1}) {
    final c = counts34(tiles, excludeSuit: excludeSuit);
    return _dfs(c, melds, 0, 0);
  }

  static int _dfs(
    List<int> c,
    int sets,
    int partials,
    int pairs,
  ) {
    var i = 0;
    while (i < 34 && c[i] == 0) {
      i++;
    }
    if (i == 34) return _score(sets, partials, pairs);

    var best = _inf;

    // 刻子
    if (c[i] >= 3 && sets < 4) {
      c[i] -= 3;
      best = math.min(best, _dfs(c, sets + 1, partials, pairs));
      c[i] += 3;
    }
    // 顺子
    if (i < 27 && i % 9 <= 6 && sets < 4 && c[i + 1] > 0 && c[i + 2] > 0) {
      c[i]--;
      c[i + 1]--;
      c[i + 2]--;
      best = math.min(best, _dfs(c, sets + 1, partials, pairs));
      c[i]++;
      c[i + 1]++;
      c[i + 2]++;
    }
    // 对子
    if (c[i] >= 2 && pairs < 4) {
      c[i] -= 2;
      best = math.min(best, _dfs(c, sets, partials, pairs + 1));
      c[i] += 2;
    }
    // 搭子（相邻 / 隔张）
    if (sets + partials < 4) {
      if (i < 27 && i % 9 <= 7 && c[i + 1] > 0) {
        c[i]--;
        c[i + 1]--;
        best = math.min(best, _dfs(c, sets, partials + 1, pairs));
        c[i]++;
        c[i + 1]++;
      }
      if (i < 27 && i % 9 <= 6 && c[i + 2] > 0) {
        c[i]--;
        c[i + 2]--;
        best = math.min(best, _dfs(c, sets, partials + 1, pairs));
        c[i]++;
        c[i + 2]++;
      }
    }
    // 舍弃孤张（仍保留计数，最终公式按剩余牌估算）
    c[i]--;
    best = math.min(best, _dfs(c, sets, partials, pairs));
    c[i]++;

    return best;
  }

  static int _score(int sets, int partials, int pairs) {
    final head = pairs > 0 ? 1 : 0;
    final taatsu = partials + (pairs - head);
    final usable = math.min(taatsu, math.max(0, 4 - sets));
    return 8 - 2 * sets - usable - head;
  }

  /// 七对向听数。
  /// 四张(暗杠/龙七对)既能拆 2 对，也占用 2 个“对槽”，因此有效牌种 = 牌种数 + 四张数。
  /// 公式与 canSevenPairs 的 n ~/ 2 口径一致，否则龙七对牌型会被误判为远离听牌
  /// （旧公式：1 个四张+5 对本已胡却返回 1）。
  static int sevenPairs(List<Tile> tiles) {
    final c = counts34(tiles);
    var pairs = 0; // 可拆对数，四张算 2 对
    var kinds = 0;
    var quads = 0; // 四张牌种数
    for (final n in c) {
      if (n > 0) kinds++;
      if (n >= 2) pairs += n ~/ 2;
      if (n >= 4) quads++;
    }
    final effKinds = kinds + quads;
    return 6 - pairs + (effKinds < 7 ? 7 - effKinds : 0);
  }

  /// 国士无双向听数。
  static int thirteenOrphans(List<Tile> tiles) {
    final c = counts34(tiles);
    const required = <int>[
      1, 9, 11, 19, 21, 29,
      31, 32, 33, 34,
      41, 42, 43,
    ];
    var kinds = 0;
    var hasPair = false;
    for (final id in required) {
      final n = c[to34(Tile(suit: id ~/ 10, num: id % 10))];
      if (n > 0) kinds++;
      if (n >= 2) hasPair = true;
    }
    var sh = 13 - kinds;
    if (hasPair && sh > 0) sh -= 1;
    return sh;
  }

  static int forRule(
    String rule,
    List<Tile> tiles, {
    int melds = 0,
    int excludeSuit = -1,
    bool allowSevenPairs = true,
  }) {
    var sh = standard(tiles, melds: melds, excludeSuit: excludeSuit);
    if (allowSevenPairs && melds == 0) {
      sh = math.min(sh, sevenPairs(tiles));
    }
    if (rule == MahjongRule.guangdong && melds == 0) {
      sh = math.min(sh, thirteenOrphans(tiles));
    }
    return sh;
  }
}

/// 剩余牌计数：牌库每种 4 张，减去可见牌。
Map<int, int> remainingTiles(List<Tile> visible, {required bool honors}) {
  final rem = <int, int>{};
  for (final t in (honors ? fullDeck() : suitOnlyDeck())) {
    rem[t.id] = (rem[t.id] ?? 0) + 1;
  }
  for (final t in visible) {
    final n = rem[t.id];
    if (n != null && n > 0) rem[t.id] = n - 1;
  }
  return rem;
}

class DiscardEval {
  final Tile tile;
  final int shanten;
  final int ukeire;
  const DiscardEval(this.tile, this.shanten, this.ukeire);
}

/// 评估每张可打出的牌（川麻 excludeSuit 时只评估定缺牌）。
List<DiscardEval> evaluateDiscards(
  String rule, {
  required List<Tile> hand,
  required List<Meld> melds,
  required Map<int, int> remaining,
  int excludeSuit = -1,
  bool allowSevenPairs = true,
}) {
  final hasQue = excludeSuit >= 0 && hand.any((t) => t.suit == excludeSuit);
  final results = <DiscardEval>[];
  final seen = <int>{};
  for (final d in hand) {
    if (hasQue && d.suit != excludeSuit) continue;
    if (seen.contains(d.id)) continue;
    seen.add(d.id);
    final rest = removeOne(hand, d);
    if (rest == null) continue;
    final sh = Shanten.forRule(
      rule,
      rest,
      melds: melds.length,
      excludeSuit: excludeSuit,
      allowSevenPairs: allowSevenPairs,
    );
    var uke = 0;
    for (var i = 0; i < 34; i++) {
      final t = from34(i);
      if (excludeSuit >= 0 && t.suit == excludeSuit) continue;
      final avail = remaining[t.id] ?? 0;
      if (avail <= 0) continue;
      final next = [...rest, t];
      final sh2 = Shanten.forRule(
        rule,
        next,
        melds: melds.length,
        excludeSuit: excludeSuit,
        allowSevenPairs: allowSevenPairs,
      );
      if (sh2 < sh) uke += avail;
    }
    results.add(DiscardEval(d, sh, uke));
  }
  return results;
}
