import 'dart:convert';

class Tile {
  final int suit; // 0万 1筒 2条 3风 4箭
  final int num;

  const Tile({required this.suit, required this.num});

  factory Tile.fromJson(Map<String, dynamic> j) {
    return Tile(
      suit: asInt(j['suit']),
      num: asInt(j['num']),
    );
  }

  Map<String, dynamic> toJson() => {'suit': suit, 'num': num};

  int get id => suit * 10 + num;

  String get label {
    if (suit == 3) {
      const names = ['东', '南', '西', '北'];
      return names[(num - 1).clamp(0, 3)];
    }
    if (suit == 4) {
      const names = ['中', '发', '白'];
      return names[(num - 1).clamp(0, 2)];
    }
    const suits = ['万', '筒', '条'];
    return '$num${suits[suit.clamp(0, 2)]}';
  }

  /// Mahjong Unicode (U+1F000 block). Example: 🀀 East, 🀇 1-wan, 🀫 back.
  ///
  /// Mapping:
  ///   feng 1-4  -> 1F000..1F003  东南西北
  ///   jian 1-3  -> 1F004..1F006  中发白
  ///   wan  1-9  -> 1F007..1F00F
  ///   tiao 1-9  -> 1F010..1F018
  ///   tong 1-9  -> 1F019..1F021
  String get unicode {
    int code;
    switch (suit) {
      case 3: // feng
        code = 0x1F000 + (num - 1).clamp(0, 3);
        break;
      case 4: // jian
        code = 0x1F004 + (num - 1).clamp(0, 2);
        break;
      case 0: // wan / characters
        code = 0x1F007 + (num - 1).clamp(0, 8);
        break;
      case 2: // tiao / bamboos
        code = 0x1F010 + (num - 1).clamp(0, 8);
        break;
      case 1: // tong / circles
        code = 0x1F019 + (num - 1).clamp(0, 8);
        break;
      default:
        code = 0x1F02B;
    }
    return String.fromCharCode(code);
  }

  /// Tile back 🀫
  static const String unicodeBack = '\u{1F02B}';

  static int asInt(dynamic v) {
    if (v is int) return v;
    if (v is double) return v.round();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }

  @override
  bool operator ==(Object other) =>
      other is Tile && other.suit == suit && other.num == num;

  @override
  int get hashCode => id;
}

class RoomInfo {
  final String id;
  final String rule;
  final int count;
  final bool inGame;

  RoomInfo({
    required this.id,
    required this.rule,
    required this.count,
    required this.inGame,
  });

  factory RoomInfo.fromJson(Map<String, dynamic> j) => RoomInfo(
        id: '${j['id'] ?? ''}',
        rule: '${j['rule'] ?? ''}',
        count: Tile.asInt(j['count']),
        inGame: j['in_game'] == true,
      );
}

class RoomPlayer {
  final String id;
  final String name;
  final bool online;
  final int gold;
  final bool isBot;
  final int botLevel;

  const RoomPlayer({
    required this.id,
    required this.name,
    required this.online,
    required this.gold,
    required this.isBot,
    required this.botLevel,
  });

  factory RoomPlayer.fromJson(Map<String, dynamic> j) => RoomPlayer(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        online: j['online'] != false,
        gold: Tile.asInt(j['gold']),
        isBot: j['is_bot'] == true,
        botLevel: Tile.asInt(j['bot_level']),
      );

  String get levelName {
    switch (botLevel) {
      case 0:
        return '简单';
      case 1:
        return '普通';
      default:
        return '困难';
    }
  }
}

class RoomState {
  final String id;
  final String rule;
  final String owner;
  final bool inGame;
  final List<RoomPlayer> players;

  RoomState({
    required this.id,
    required this.rule,
    required this.owner,
    required this.inGame,
    required this.players,
  });

  factory RoomState.fromJson(Map<String, dynamic> j) {
    final raw = j['players'];
    final players = <RoomPlayer>[];
    if (raw is List) {
      for (final p in raw) {
        if (p is Map) {
          players.add(RoomPlayer.fromJson(Map<String, dynamic>.from(p)));
        }
      }
    }
    return RoomState(
      id: '${j['id'] ?? ''}',
      rule: '${j['rule'] ?? ''}',
      owner: '${j['owner'] ?? ''}',
      inGame: j['in_game'] == true,
      players: players,
    );
  }
}

/// 结算面板中每一家的成绩明细。
///
/// 服务端 / 本地引擎的 `game_over.result` 是弱类型 `List<Map>`，
/// 在这里解析一次成强类型，UI 就不必从拼接好的文本里反推数字。
class SettleRow {
  final String name;
  final int seat;
  final bool won;
  /// 杠分（正值=收杠费，负值=付杠费）。
  final int kongDelta;
  /// 胡牌分（不含杠费）。
  final int winDelta;
  /// 本局合计变化。
  final int delta;
  /// 结算后金币。
  final int gold;

  const SettleRow({
    required this.name,
    required this.seat,
    required this.won,
    required this.kongDelta,
    required this.winDelta,
    required this.delta,
    required this.gold,
  });

  factory SettleRow.fromJson(Map<String, dynamic> j) => SettleRow(
        name: '${j['name'] ?? ''}',
        seat: Tile.asInt(j['seat']),
        won: j['won'] == true,
        kongDelta: Tile.asInt(j['kong_delta']),
        winDelta: Tile.asInt(j['win_delta']),
        delta: Tile.asInt(j['delta']),
        gold: Tile.asInt(j['gold']),
      );

  bool get isGain => delta > 0;
  bool get isLoss => delta < 0;
}

/// 通用服务端消息
class ServerMsg {
  final String type;
  final dynamic data;

  ServerMsg({required this.type, required this.data});

  factory ServerMsg.fromRaw(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return ServerMsg(type: '${map['type'] ?? ''}', data: map['data']);
  }
}

