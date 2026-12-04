import 'dart:math' as math;

import '../models.dart';

/// 副露类型，与服务端约定一致。
class MeldType {
  static const int pung = 0; // 碰
  static const int anKong = 1; // 暗杠
  static const int mingKong = 2; // 直杠
  static const int jiaKong = 3; // 补杠
  static const int chow = 4; // 吃（本作广东麻将不开吃，保留类型）
}

class Meld {
  final int type;
  final List<Tile> tiles;

  const Meld(this.type, this.tiles);

  bool get isKong =>
      type == MeldType.anKong ||
      type == MeldType.mingKong ||
      type == MeldType.jiaKong;

  Map<String, dynamic> toJson() => {
        'type': type,
        'tiles': tiles.map((t) => t.toJson()).toList(),
      };

  factory Meld.fromJson(Map j) => Meld(
        Tile.asInt(j['type']),
        ((j['tiles'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Tile.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

/// 规则标识。
class MahjongRule {
  static const String tuidaohu = 'tuidaohu';
  static const String sichuan = 'sichuan';
  static const String guiyang = 'guiyang';
  static const String guangdong = 'guangdong';

  static bool hasHonors(String r) =>
      r == tuidaohu || r == guangdong;

  static bool allowsChow(String r) => false; // 四种玩法均不开吃

  static bool mustDingque(String r) => r == sichuan;

  static bool doesExchange(String r) => r == sichuan;

  static bool isBloodBattle(String r) => r == sichuan;

  static bool hasChicken(String r) => r == guiyang;

  /// 推倒胡只允许自摸/抢杠，不允许点炮。
  static bool allowsRon(String r) => r != tuidaohu;

  /// 起胡番数门槛（贵阳/广东为大牌型玩法）。
  static int minFan(String r) {
    if (r == guiyang) return 3;
    if (r == guangdong) return 3;
    return 0;
  }

  static int sealedCount(String r) => r == tuidaohu ? 6 : 0;

  static String displayName(String r) {
    switch (r) {
      case MahjongRule.sichuan:
        return '川麻换三张';
      case MahjongRule.guiyang:
        return '贵阳捉鸡';
      case MahjongRule.guangdong:
        return '广东大和';
      default:
        return '推倒胡';
    }
  }

  static String shortName(String r) {
    switch (r) {
      case MahjongRule.sichuan:
        return '川麻';
      case MahjongRule.guiyang:
        return '捉鸡';
      case MahjongRule.guangdong:
        return '广东';
      default:
        return '推倒胡';
    }
  }
}

List<Tile> _buildDeck({required bool honors}) {
  final d = <Tile>[];
  for (var s = 0; s <= 2; s++) {
    for (var n = 1; n <= 9; n++) {
      for (var i = 0; i < 4; i++) {
        d.add(Tile(suit: s, num: n));
      }
    }
  }
  if (honors) {
    for (var n = 1; n <= 4; n++) {
      for (var i = 0; i < 4; i++) {
        d.add(Tile(suit: 3, num: n));
      }
    }
    for (var n = 1; n <= 3; n++) {
      for (var i = 0; i < 4; i++) {
        d.add(Tile(suit: 4, num: n));
      }
    }
  }
  return d;
}

/// 136 张：万筒条 + 风 + 箭。
List<Tile> fullDeck() => _buildDeck(honors: true);

/// 108 张：仅万筒条（川麻 / 贵阳捉鸡）。
List<Tile> suitOnlyDeck() => _buildDeck(honors: false);

List<Tile> deckForRule(String rule) =>
    MahjongRule.hasHonors(rule) ? fullDeck() : suitOnlyDeck();

void shuffleTiles(List<Tile> tiles, [math.Random? rng]) {
  final r = rng ?? math.Random();
  tiles.shuffle(r);
}

void sortHand(List<Tile> hand) {
  hand.sort((a, b) => a.id.compareTo(b.id));
}

int countId(List<Tile> hand, int id) {
  var n = 0;
  for (final t in hand) {
    if (t.id == id) n++;
  }
  return n;
}

bool canPung(List<Tile> hand, Tile t) => countId(hand, t.id) >= 2;

bool canMingKong(List<Tile> hand, Tile t) => countId(hand, t.id) >= 3;

/// 移除 n 张同 id 牌；成功返回新列表，失败返回 null。
List<Tile>? removeN(List<Tile> hand, Tile t, int n) {
  final out = <Tile>[];
  var left = n;
  for (final h in hand) {
    if (left > 0 && h.id == t.id) {
      left--;
      continue;
    }
    out.add(h);
  }
  return left == 0 ? out : null;
}

List<Tile>? removeOne(List<Tile> hand, Tile t) => removeN(hand, t, 1);

Map<int, int> countTiles(List<Tile> hand) {
  final m = <int, int>{};
  for (final t in hand) {
    m[t.id] = (m[t.id] ?? 0) + 1;
  }
  return m;
}

List<int> sortedIds(Map<int, int> m) {
  final ids = m.entries.where((e) => e.value > 0).map((e) => e.key).toList();
  ids.sort();
  return ids;
}

/// 可暗杠的代表牌（每个 id 一张）。
List<Tile> canAnKong(List<Tile> hand) {
  final cnt = <int, int>{};
  final rep = <int, Tile>{};
  for (final t in hand) {
    cnt[t.id] = (cnt[t.id] ?? 0) + 1;
    rep[t.id] = t;
  }
  final out = <Tile>[];
  cnt.forEach((id, n) {
    if (n >= 4) out.add(rep[id]!);
  });
  return out;
}

int findPungMeldIndex(List<Meld> melds, Tile t) {
  for (var i = 0; i < melds.length; i++) {
    final m = melds[i];
    if (m.type == MeldType.pung && m.tiles.isNotEmpty && m.tiles[0].id == t.id) {
      return i;
    }
  }
  return -1;
}

List<Tile> canJiaKong(List<Tile> hand, List<Meld> melds) {
  final out = <Tile>[];
  final seen = <int>{};
  for (final t in hand) {
    if (seen.contains(t.id)) continue;
    if (findPungMeldIndex(melds, t) >= 0) {
      out.add(t);
      seen.add(t.id);
    }
  }
  return out;
}

/// 34 索引：0-8 万，9-17 筒，18-26 条，27-30 风，31-33 箭。
int to34(Tile t) {
  switch (t.suit) {
    case 0:
      return t.num - 1;
    case 1:
      return 9 + t.num - 1;
    case 2:
      return 18 + t.num - 1;
    case 3:
      return 27 + t.num - 1;
    default:
      return 31 + t.num - 1;
  }
}

Tile from34(int i) {
  if (i < 9) return Tile(suit: 0, num: i + 1);
  if (i < 18) return Tile(suit: 1, num: i - 9 + 1);
  if (i < 27) return Tile(suit: 2, num: i - 18 + 1);
  if (i < 31) return Tile(suit: 3, num: i - 27 + 1);
  return Tile(suit: 4, num: i - 31 + 1);
}

bool isHonor(int idx34) => idx34 >= 27;
bool isTerminalOrHonor(Tile t) =>
    t.suit >= 3 || t.num == 1 || t.num == 9;
