import '../models.dart';
import 'tiles.dart';

/// 胡牌结果：番数与番型名称。
class FanScore {
  final int fan;
  final List<String> names;
  const FanScore(this.fan, this.names);
}

class WinContext {
  final bool selfDraw;
  final bool gangFlower; // 杠上开花
  final bool robKong; // 抢杠胡
  final bool lastTile; // 海底捞月
  final int? que; // 川麻定缺
  const WinContext({
    this.selfDraw = false,
    this.gangFlower = false,
    this.robKong = false,
    this.lastTile = false,
    this.que,
  });
}

// ---------------------------------------------------------------------------
// 基础牌型
// ---------------------------------------------------------------------------

/// 4 面子 + 1 将（标准型，风箭不可成顺）。
bool canWinStandard(List<Tile> hand) {
  if (hand.length % 3 != 2) return false;
  final c = List<int>.filled(34, 0);
  for (final t in hand) {
    c[to34(t)]++;
  }
  final ids = <int>[];
  for (var i = 0; i < 34; i++) {
    if (c[i] > 0) ids.add(i);
  }
  for (final id in ids) {
    if (c[id] >= 2) {
      c[id] -= 2;
      final ok = _formMelds(c);
      c[id] += 2;
      if (ok) return true;
    }
  }
  return false;
}

bool _formMelds(List<int> c) {
  var i = 0;
  while (i < 34 && c[i] == 0) {
    i++;
  }
  if (i == 34) return true;
  if (c[i] >= 3) {
    c[i] -= 3;
    final ok = _formMelds(c);
    c[i] += 3;
    if (ok) return true;
  }
  if (i < 27) {
    final num = i % 9;
    if (num <= 6 && c[i + 1] > 0 && c[i + 2] > 0) {
      c[i]--;
      c[i + 1]--;
      c[i + 2]--;
      final ok = _formMelds(c);
      c[i]++;
      c[i + 1]++;
      c[i + 2]++;
      if (ok) return true;
    }
  }
  return false;
}

bool canSevenPairs(List<Tile> hand) {
  if (hand.length != 14) return false;
  final c = countTiles(hand);
  var pairs = 0;
  for (final n in c.values) {
    if (n % 2 != 0) return false;
    pairs += n ~/ 2;
  }
  return pairs == 7;
}

/// 豪华七对：七对且含至少一个四张。
bool canLuxurySevenPairs(List<Tile> hand) {
  if (!canSevenPairs(hand)) return false;
  return countTiles(hand).values.any((n) => n >= 4);
}

/// 国士无双：每种幺九 + 全部字牌，其一成对。
bool canThirteenOrphans(List<Tile> hand) {
  if (hand.length != 14) return false;
  final c = countTiles(hand);
  if (c.values.any((n) => n > 2)) return false;
  final required = <int>[
    Tile(suit: 0, num: 1).id,
    Tile(suit: 0, num: 9).id,
    Tile(suit: 1, num: 1).id,
    Tile(suit: 1, num: 9).id,
    Tile(suit: 2, num: 1).id,
    Tile(suit: 2, num: 9).id,
    for (var n = 1; n <= 4; n++) Tile(suit: 3, num: n).id,
    for (var n = 1; n <= 3; n++) Tile(suit: 4, num: n).id,
  ];
  var hasPair = false;
  for (final id in required) {
    final n = c[id] ?? 0;
    if (n == 0) return false;
    if (n == 2) {
      if (hasPair) return false;
      hasPair = true;
    }
  }
  return hasPair && c.length == required.length;
}

/// 推倒胡旧版「十三不靠」。
bool canThirteenBukao(List<Tile> hand) {
  if (hand.length != 14) return false;
  final c = countTiles(hand);
  if (c.values.any((n) => n > 1)) return false;

  var honorN = 0;
  for (final id in c.keys) {
    final suit = id ~/ 10;
    if (suit == 3 || suit == 4) honorN++;
  }
  if (honorN > 5) return false;

  final suitNums = <int, List<int>>{};
  for (final id in c.keys) {
    final suit = id ~/ 10;
    if (suit > 2) continue;
    (suitNums[suit] ??= []).add(id % 10);
  }
  if ((suitNums[0]?.isEmpty ?? true) ||
      (suitNums[1]?.isEmpty ?? true) ||
      (suitNums[2]?.isEmpty ?? true)) {
    return false;
  }
  int group(List<int> nums) {
    if (nums.length != 3) return 0;
    nums.sort();
    final a = nums[0], b = nums[1], d = nums[2];
    if (a == 1 && b == 4 && d == 7) return 1;
    if (a == 2 && b == 5 && d == 8) return 2;
    if (a == 3 && b == 6 && d == 9) return 3;
    return 0;
  }

  final used = <int>{};
  for (final s in [0, 1, 2]) {
    final g = group(List<int>.from(suitNums[s]!));
    if (g == 0 || used.contains(g)) return false;
    used.add(g);
  }
  return used.length == 3 && honorN == 5;
}

/// 全刻子型（对对胡）：每个面子都是刻/杠，将为一对。
bool canAllPungs(List<Tile> hand, List<Meld> melds) {
  for (final m in melds) {
    if (m.type == MeldType.chow) return false;
  }
  if (hand.length % 3 != 2) return false;
  final c = List<int>.filled(34, 0);
  for (final t in hand) {
    c[to34(t)]++;
  }
  for (var i = 0; i < 34; i++) {
    if (c[i] >= 2) {
      c[i] -= 2;
      var ok = true;
      for (var j = 0; j < 34; j++) {
        if (c[j] % 3 != 0) {
          ok = false;
          break;
        }
      }
      c[i] += 2;
      if (ok) return true;
    }
  }
  return false;
}

bool isQingYiSe(List<Tile> hand, List<Meld> melds) {
  int? suit;
  bool check(Tile t) {
    if (t.suit > 2) return false;
    if (suit == null) {
      suit = t.suit;
      return true;
    }
    return t.suit == suit;
  }

  for (final t in hand) {
    if (!check(t)) return false;
  }
  for (final m in melds) {
    for (final t in m.tiles) {
      if (!check(t)) return false;
    }
  }
  return suit != null;
}

bool isHonorOnly(List<Tile> hand, List<Meld> melds) {
  for (final t in hand) {
    if (t.suit < 3) return false;
  }
  for (final m in melds) {
    for (final t in m.tiles) {
      if (t.suit < 3) return false;
    }
  }
  return true;
}

/// 混一色：仅一门数牌 + 字牌，且含字牌。
bool isHunYiSe(List<Tile> hand, List<Meld> melds) {
  if (isQingYiSe(hand, melds) || isHonorOnly(hand, melds)) return false;
  final suits = <int>{};
  var hasHonor = false;
  void visit(Tile t) {
    if (t.suit >= 3) {
      hasHonor = true;
    } else {
      suits.add(t.suit);
    }
  }

  for (final t in hand) {
    visit(t);
  }
  for (final m in melds) {
    for (final t in m.tiles) {
      visit(t);
    }
  }
  return hasHonor && suits.length == 1;
}

int _countPungLike(List<Tile> hand, List<Meld> melds, bool Function(Tile) match) {
  final ids = <int>{};
  for (final t in hand) {
    if (match(t) && countId(hand, t.id) >= 3) ids.add(t.id);
  }
  for (final m in melds) {
    if (m.tiles.isEmpty) continue;
    final t = m.tiles[0];
    if (match(t) && m.type != MeldType.chow) ids.add(t.id);
  }
  return ids.length;
}

int countDragonPungs(List<Tile> hand, List<Meld> melds) =>
    _countPungLike(hand, melds, (t) => t.suit == 4);

int countWindPungs(List<Tile> hand, List<Meld> melds) =>
    _countPungLike(hand, melds, (t) => t.suit == 3);

bool hasPairOf(List<Tile> hand, List<Meld> melds, bool Function(Tile) match) {
  final c = countTiles(hand);
  for (final e in c.entries) {
    final t = from34(_idTo34(e.key));
    if (match(t) && e.value == 2) return true;
  }
  return false;
}

int _idTo34(int id) => to34(Tile(suit: id ~/ 10, num: id % 10));

// ---------------------------------------------------------------------------
// 川麻
// ---------------------------------------------------------------------------

bool queCleared(List<Tile> hand, List<Meld> melds, int que) {
  if (que < 0 || que > 2) return false;
  for (final t in hand) {
    if (t.suit == que) return false;
  }
  for (final m in melds) {
    for (final t in m.tiles) {
      if (t.suit == que) return false;
    }
  }
  return true;
}

bool sichuanCanWin(List<Tile> hand, List<Meld> melds, int que) {
  // 川麻支持标准型与七对（含龙七对），且必须先清定缺。
  if (!canWinStandard(hand) && !canSevenPairs(hand)) return false;
  return queCleared(hand, melds, que);
}

FanScore sichuanFanScore(List<Tile> hand, List<Meld> melds, WinContext ctx) {
  var fan = 1;
  final names = <String>[];
  final seven = canSevenPairs(hand);
  if (seven) {
    if (canLuxurySevenPairs(hand)) {
      fan += 12;
      names.add('龙七对');
    } else {
      fan += 6;
      names.add('七对');
    }
  }
  if (isQingYiSe(hand, melds)) {
    fan += 6;
    names.add('清一色');
  }
  if (!seven && canAllPungs(hand, melds)) {
    fan += 5;
    names.add('对对胡');
  }
  if (ctx.selfDraw) {
    fan += 1;
    names.add('自摸');
  }
  if (ctx.gangFlower) {
    fan += 2;
    names.add('杠上花');
  }
  if (ctx.robKong) {
    fan += 2;
    names.add('抢杠胡');
  }
  if (ctx.lastTile) {
    fan += 2;
    names.add('海底捞月');
  }
  return FanScore(fan, names);
}

int sichuanPay(int fan) {
  var n = fan;
  if (n < 0) n = 0;
  if (n > 12) n = 12;
  return n;
}

// ---------------------------------------------------------------------------
// 推倒胡
// ---------------------------------------------------------------------------

bool tuidaohuCanWin(List<Tile> hand) {
  if (hand.length % 3 != 2) return false;
  if (canWinStandard(hand)) return true;
  if (canSevenPairs(hand)) return true;
  if (canThirteenBukao(hand)) return true;
  return false;
}

/// 推倒胡牌型倍数：七对 / 十三不靠 各 ×2，清一色 ×6，可叠乘。
///
/// 本作不做买马，所以胡牌收入只由牌型倍数（与杠费）决定。
int tuidaohuPatternMultiplier(List<Tile> hand, List<Meld> melds) {
  var mul = 1;
  if (melds.isEmpty) {
    if (canSevenPairs(hand)) {
      mul *= 2;
    } else if (canThirteenBukao(hand)) {
      mul *= 2;
    }
  }
  if (isQingYiSe(hand, melds)) mul *= 6;
  return mul;
}

// ---------------------------------------------------------------------------
// 贵阳捉鸡（起胡 3 番）
// ---------------------------------------------------------------------------

bool guiyangCanWinShape(List<Tile> hand) {
  if (canWinStandard(hand)) return true;
  if (canSevenPairs(hand)) return true;
  return false;
}

FanScore guiyangFanScore(
  List<Tile> hand,
  List<Meld> melds,
  WinContext ctx,
) {
  var fan = 1;
  final names = <String>['平胡'];
  if (canSevenPairs(hand)) {
    fan += 2; // 七对 3
    names
      ..remove('平胡')
      ..add(canLuxurySevenPairs(hand) ? '龙七对' : '七对');
    if (canLuxurySevenPairs(hand)) fan += 3; // 龙七对 6
  }
  if (isQingYiSe(hand, melds)) {
    fan += 3;
    names.add('清一色');
  }
  if (canAllPungs(hand, melds)) {
    fan += 2;
    names.add('对对胡');
  }
  if (melds.isEmpty && !canSevenPairs(hand)) {
    fan += 1;
    names.add('门清');
  }
  if (ctx.selfDraw) {
    fan += 1;
    names.add('自摸');
  }
  if (ctx.gangFlower) {
    fan += 1;
    names.add('杠上花');
  }
  if (ctx.robKong) {
    fan += 1;
    names.add('抢杠胡');
  }
  if (ctx.lastTile) {
    fan += 1;
    names.add('海底捞月');
  }
  return FanScore(fan, names);
}

// ---------------------------------------------------------------------------
// 广东大和（136 张，不可吃，起胡 3 番，仅大牌型）
// ---------------------------------------------------------------------------

bool guangdongCanWinShape(List<Tile> hand) {
  if (canThirteenOrphans(hand)) return true;
  if (canWinStandard(hand)) return true;
  if (canSevenPairs(hand)) return true;
  return false;
}

FanScore guangdongFanScore(
  List<Tile> hand,
  List<Meld> melds,
  WinContext ctx,
) {
  var fan = 0;
  final names = <String>[];

  if (canThirteenOrphans(hand)) {
    fan += 13;
    names.add('十三么');
  } else if (canSevenPairs(hand)) {
    if (canLuxurySevenPairs(hand)) {
      fan += 6;
      names.add('豪华七对');
    } else {
      fan += 4;
      names.add('七对');
    }
  } else {
    if (canAllPungs(hand, melds)) {
      fan += 3;
      names.add('碰碰胡');
    }
    if (isQingYiSe(hand, melds)) {
      fan += 6;
      names.add('清一色');
    } else if (isHunYiSe(hand, melds)) {
      fan += 3;
      names.add('混一色');
    } else if (isHonorOnly(hand, melds)) {
      fan += 10;
      names.add('字一色');
    }
    final dragons = countDragonPungs(hand, melds);
    if (dragons >= 3) {
      fan += 8;
      names.add('大三元');
    } else if (dragons == 2 &&
        hasPairOf(hand, melds, (t) => t.suit == 4)) {
      fan += 5;
      names.add('小三元');
    }
    final winds = countWindPungs(hand, melds);
    if (winds >= 4) {
      fan += 13;
      names.add('大四喜');
    } else if (winds == 3 &&
        hasPairOf(hand, melds, (t) => t.suit == 3)) {
      fan += 6;
      names.add('小四喜');
    }
  }

  if (ctx.selfDraw) {
    fan += 1;
    names.add('自摸');
  }
  if (ctx.gangFlower) {
    fan += 1;
    names.add('杠上花');
  }
  if (ctx.robKong) {
    fan += 1;
    names.add('抢杠胡');
  }
  if (ctx.lastTile) {
    fan += 1;
    names.add('海底捞月');
  }
  return FanScore(fan, names);
}

// ---------------------------------------------------------------------------
// 统一入口
// ---------------------------------------------------------------------------

/// 返回 null 表示不能胡（含未达起胡番数）。
FanScore? evaluateWin(
  String rule,
  List<Tile> hand,
  List<Meld> melds,
  WinContext ctx,
) {
  switch (rule) {
    case MahjongRule.sichuan:
      if (ctx.que == null) return null;
      if (!sichuanCanWin(hand, melds, ctx.que!)) return null;
      return sichuanFanScore(hand, melds, ctx);
    case MahjongRule.guiyang:
      if (!guiyangCanWinShape(hand)) return null;
      final s = guiyangFanScore(hand, melds, ctx);
      if (s.fan < MahjongRule.minFan(rule)) return null;
      return s;
    case MahjongRule.guangdong:
      if (!guangdongCanWinShape(hand)) return null;
      final s = guangdongFanScore(hand, melds, ctx);
      if (s.fan < MahjongRule.minFan(rule)) return null;
      return s;
    default: // tuidaohu
      if (!tuidaohuCanWin(hand)) return null;
      return const FanScore(1, ['胡']);
  }
}

/// 川麻换三张方向：1 下家、2 对家、3 上家。
int exchangeDir(int diceSum) {
  switch (diceSum % 3) {
    case 1:
      return 1;
    case 2:
      return 3;
    default:
      return 2;
  }
}
