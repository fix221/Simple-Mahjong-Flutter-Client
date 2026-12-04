import 'dart:async';
import 'dart:math' as math;

import '../models.dart';
import 'bot.dart';
import 'shanten.dart';
import 'tiles.dart';
import 'win.dart';

typedef EmitFn = void Function(String type, dynamic data);

class KongRecord {
  final int seat;
  final String kind; // an | ming | jia
  final int from;
  final int tileId;
  const KongRecord(this.seat, this.kind, this.from, this.tileId);
}

/// 离线单机牌局：在本地完整复刻服务端对局逻辑，并通过 [emit] 推送
/// 与服务端一致的消息给 GameClient，从而复用全部 UI。
class LocalServer {
  /// 单机各玩家起始金币。
  static const int startingGold = 10000;
  final String rule;
  final int botCount;
  final int humanSeat;
  final int difficulty;
  final int initialDealer;
  /// 玩家（本人）在牌桌上的显示名，默认「我」。
  final String humanName;
  final EmitFn emit;
  final math.Random rng;

  late final MahjongBot bot;
  final List<Timer> _timers = [];
  bool _disposed = false;

  int n = 4;
  final List<String> names = [];
  final List<int> golds = [];

  // 对局状态
  List<Tile> wall = [];
  List<List<Tile>> hands = [];
  List<List<Tile>> discards = [];
  List<List<Meld>> melds = [];
  int current = 0;
  String phase = ''; // exchange | dingque | discard | wait_action
  int lastFrom = -1;
  Tile? lastTile;
  List<bool> won = [];
  List<bool> passed = [];
  List<bool> needAct = [];
  List<List<Tile>> exchange = [];
  List<bool> exchanged = [];
  List<int> que = [];
  List<bool> queDone = [];
  bool pendingJiaKong = false;
  bool lastDrawWasKong = false;
  int dealer = 0;
  /// 牌尾封存、不参与摸牌的张数（推倒胡 6 张，其余玩法 0）。
  /// 本作不做买马，这 N 张只起「封牌」作用，不参与结算。
  int sealedN = 0;
  List<KongRecord> kongRecords = [];
  String lastKongKind = '';
  int lastKongFrom = -1;
  int winSeat = -1;
  bool isHuang = false;
  int baseScore = 1;
  String winKind = '';
  int winFrom = -1;
  int winFan = 1;
  List<String> winNames = [];
  Tile? chickenFlip;
  final List<int> sichuanDelta = [];

  LocalServer({
    required this.rule,
    required this.emit,
    this.botCount = 3,
    this.humanSeat = 0,
    this.difficulty = BotLevel.hard,
    this.initialDealer = 0,
    this.humanName = '我',
    math.Random? random,
  }) : rng = random ?? math.Random() {
    dealer = initialDealer;
    bot = MahjongBot(level: difficulty, random: rng);
  }

  bool get _honors => MahjongRule.hasHonors(rule);

  void dispose() {
    _disposed = true;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  void _schedule(Duration d, void Function() fn) {
    if (_disposed) return;
    late final Timer t;
    t = Timer(d, () {
      _timers.remove(t);
      if (_disposed) return;
      fn();
    });
    _timers.add(t);
  }

  void _emit(String type, [dynamic data]) {
    if (_disposed) return;
    emit(type, data);
  }

  // -------------------------------------------------------------------------
  // 启动
  // -------------------------------------------------------------------------

  void start() {
    n = (botCount + 1).clamp(2, 4);
    names.clear();
    golds.clear();
    names.add(humanName.trim().isEmpty ? '我' : humanName.trim());
    for (var i = 1; i < n; i++) {
      names.add('机器人$i');
    }
    for (var i = 0; i < n; i++) {
      golds.add(LocalServer.startingGold);
    }

    _emit('connected', {'id': 'OFFLINE', 'gold': golds[humanSeat]});
    _emit('profile', {
      'name': names[humanSeat],
      'gold': golds[humanSeat],
      'username': 'offline',
      'user_id': 0,
      'guest': true,
    });
    _emit('room_list', <dynamic>[]);
    _schedule(const Duration(milliseconds: 60), startGame);
  }

  void startGame() {
    if (_disposed) return;
    final deck = deckForRule(rule);
    shuffleTiles(deck, rng);

    hands = List.generate(n, (_) => <Tile>[]);
    discards = List.generate(n, (_) => <Tile>[]);
    melds = List.generate(n, (_) => <Meld>[]);
    won = List.filled(n, false);
    passed = List.filled(n, false);
    needAct = List.filled(n, false);
    exchange = List.generate(n, (_) => <Tile>[]);
    exchanged = List.filled(n, false);
    que = List.filled(n, -1);
    queDone = List.filled(n, false);
    kongRecords = [];
    sichuanDelta
      ..clear()
      ..addAll(List.filled(n, 0));
    lastFrom = -1;
    lastTile = null;
    lastKongKind = '';
    lastKongFrom = -1;
    lastDrawWasKong = false;
    winSeat = -1;
    isHuang = false;
    winKind = '';
    winFrom = -1;
    winFan = 1;
    winNames = [];
    chickenFlip = null;
    pendingJiaKong = false;
    baseScore = 1;

    for (var i = 0; i < n; i++) {
      hands[i] = deck.sublist(0, 13);
      deck.removeRange(0, 13);
      sortHand(hands[i]);
    }
    wall = deck;
    if (dealer < 0 || dealer >= n) dealer = 0;

    if (rule != MahjongRule.sichuan) {
      sealedN = MahjongRule.sealedCount(rule);
      if (wall.length < sealedN) sealedN = wall.length;
    } else {
      sealedN = 0;
    }

    if (rule == MahjongRule.sichuan) {
      phase = 'exchange';
      _emit('game_start', {
        'seat': humanSeat,
        'rule': rule,
        'hand': hands[humanSeat].map((t) => t.toJson()).toList(),
        'exchange': true,
        'players': names,
        // 川麻以前不下发 dealer，客户端一路按 0 处理，
        // 牌桌上的「庄」标签会标到错误的座位。
        'dealer': dealer,
      });
      _schedule(const Duration(milliseconds: 500), _botExchangeAll);
      return;
    }

    current = dealer;
    phase = 'discard';
    drawOne(dealer);
    _emit('game_start', {
      'seat': humanSeat,
      'rule': rule,
      'hand': hands[humanSeat].map((t) => t.toJson()).toList(),
      'exchange': false,
      'players': names,
      'dealer': dealer,
      'sealed': sealedN,
    });
    // 庄家开局先摸一张；这一张也要同步给客户端，
    // 否则牌桌上庄家的手牌数会比实际少 1 张。
    if (dealer != humanSeat) _emit('seat_draw', {'seat': dealer});
    _emit('turn', {'current': current, 'phase': phase, 'wall': wallAvail()});
    _beginTurn(dealer);
  }

  // -------------------------------------------------------------------------
  // 川麻 换三张 / 定缺
  // -------------------------------------------------------------------------

  void _botExchangeAll() {
    for (var i = 0; i < n; i++) {
      if (i == humanSeat || exchanged[i]) continue;
      final tiles = bot.chooseExchange(hands[i]);
      _doExchange(i, tiles);
    }
  }

  void _doExchange(int seat, List<Tile> tiles) {
    if (phase != 'exchange' || exchanged[seat] || tiles.length != 3) return;
    final suit = tiles[0].suit;
    for (final t in tiles) {
      if (t.suit != suit || t.suit > 2) return;
    }
    var hand = List<Tile>.from(hands[seat]);
    for (final t in tiles) {
      final next = removeOne(hand, t);
      if (next == null) return;
      hand = next;
    }
    hands[seat] = hand;
    exchange[seat] = tiles;
    exchanged[seat] = true;
    if (seat == humanSeat) _emit('exchange_ok', {'ok': true});

    for (var i = 0; i < n; i++) {
      if (!exchanged[i]) return;
    }
    _completeExchange();
  }

  void _completeExchange() {
    final dice = rng.nextInt(6) + rng.nextInt(6) + 2;
    final dir = exchangeDir(dice);
    final newHands = List.generate(n, (_) => <Tile>[]);
    final received = List.generate(n, (_) => <Tile>[]);
    for (var i = 0; i < n; i++) {
      final from = (i - dir + n * 3) % n;
      newHands[i] = [...hands[i], ...exchange[from]];
      sortHand(newHands[i]);
      received[i] = List<Tile>.from(exchange[from]);
    }
    hands = newHands;
    phase = 'dingque';
    _emit('exchange_done', {
      'hand': hands[humanSeat].map((t) => t.toJson()).toList(),
      'direction': dir,
      'dice': dice,
      'received': received[humanSeat].map((t) => t.toJson()).toList(),
      'need_dingque': true,
    });
    _schedule(const Duration(milliseconds: 600), _botDingqueAll);
  }

  void _botDingqueAll() {
    for (var i = 0; i < n; i++) {
      if (i == humanSeat || queDone[i]) continue;
      _doDingque(i, bot.chooseDingque(hands[i]));
    }
  }

  void _doDingque(int seat, int suit) {
    if (phase != 'dingque' || queDone[seat]) return;
    if (suit < 0 || suit > 2) return;
    que[seat] = suit;
    queDone[seat] = true;
    if (seat == humanSeat) _emit('dingque_ok', {'suit': suit});
    _emit('dingque_update', {'seat': seat, 'suit': suit});
    for (var i = 0; i < n; i++) {
      if (!queDone[i]) return;
    }
    phase = 'discard';
    current = dealer;
    drawOne(dealer);
    _emit('game_ready', {
      'hand': hands[humanSeat].map((t) => t.toJson()).toList(),
      'que': que[humanSeat],
      'all_que': que,
      'dealer': dealer,
      // 只有「自己是庄」时才真的摸了一张牌；否则手牌还是 13 张，
      // 旧实现把最后一张当摸牌发出去，会给玩家高亮一张无关的牌。
      if (dealer == humanSeat) 'draw': hands[humanSeat].last.toJson(),
    });
    if (dealer != humanSeat) _emit('seat_draw', {'seat': dealer});
    _emit('turn', {'current': current, 'phase': phase, 'wall': wallAvail()});
    _beginTurn(dealer);
  }

  // -------------------------------------------------------------------------
  // 出牌
  // -------------------------------------------------------------------------

  void doDiscard(int seat, Tile tile) {
    if (phase != 'discard' || seat != current) return;
    if (rule == MahjongRule.sichuan && que[seat] >= 0) {
      final hasQue = hands[seat].any((h) => h.suit == que[seat]);
      if (hasQue && tile.suit != que[seat]) return;
    }
    if (won[seat]) {
      if (hands[seat].isEmpty) return;
      final last = hands[seat].last;
      if (tile.id != last.id) return;
    }
    final hand = removeOne(hands[seat], tile);
    if (hand == null) {
      if (seat == humanSeat) _emit('error', {'msg': '手牌中没有这张牌'});
      return;
    }
    hands[seat] = hand;
    sortHand(hands[seat]);
    discards[seat].add(tile);
    lastFrom = seat;
    lastTile = tile;
    lastKongKind = '';
    lastKongFrom = -1;
    lastDrawWasKong = false;
    phase = 'wait_action';
    passed = List.filled(n, false);
    needAct = List.filled(n, false);
    _emit('discarded', {'seat': seat, 'tile': tile.toJson()});
    if (seat == humanSeat) {
      _emit('hand', {
        'hand': hands[seat].map((t) => t.toJson()).toList(),
        'melds': melds[seat].map((m) => m.toJson()).toList(),
      });
    }

    final cands = _collectCandidates(seat, tile);
    if (cands.isEmpty) {
      nextTurn(seat);
    } else {
      _beginWait(cands);
    }
  }

  /// 返回可操作座位（按 胡 > 碰/杠 优先级）。
  List<int> _collectCandidates(int from, Tile tile) {
    final winners = <int>[];
    for (var i = 0; i < n; i++) {
      if (i == from || won[i]) continue;
      final opt = _optionsFor(i, tile, from);
      if (opt['can_win'] == true) winners.add(i);
    }
    if (winners.isNotEmpty && rule != MahjongRule.tuidaohu) {
      if (rule == MahjongRule.sichuan) return winners;
      // 其余玩法取离出牌者最近的一家
      winners.sort((a, b) => _dist(from, a).compareTo(_dist(from, b)));
      return [winners.first];
    }
    final pung = <int>[];
    for (var i = 0; i < n; i++) {
      if (i == from || won[i]) continue;
      final opt = _optionsFor(i, tile, from);
      if (opt['can_pung'] == true || opt['can_kong'] == true) pung.add(i);
    }
    return pung;
  }

  int _dist(int from, int to) => (to - from + n) % n;

  Map<String, dynamic> _optionsFor(int seat, Tile tile, int from,
      {bool robKong = false}) {
    var canP = canPung(hands[seat], tile);
    var canK = canMingKong(hands[seat], tile);
    var canW = false;
    if (rule == MahjongRule.sichuan) {
      if (que[seat] >= 0) {
        final cand = [...hands[seat], tile];
        canW = evaluateWin(
              rule,
              cand,
              melds[seat],
              WinContext(robKong: robKong, que: que[seat]),
            ) !=
            null;
      }
      if (que[seat] >= 0 && tile.suit == que[seat]) {
        canP = false;
        canK = false;
      }
    } else if (rule != MahjongRule.tuidaohu) {
      final cand = [...hands[seat], tile];
      canW = evaluateWin(
            rule,
            cand,
            melds[seat],
            WinContext(robKong: robKong),
          ) !=
          null;
    } else if (robKong) {
      final cand = [...hands[seat], tile];
      canW =
          evaluateWin(rule, cand, melds[seat], const WinContext(robKong: true)) !=
              null;
    }
    return {
      'can_pung': canP,
      'can_kong': canK,
      'can_win': canW,
    };
  }

  void _beginWait(List<int> seats) {
    needAct = List.filled(n, false);
    passed = List.filled(n, false);
    for (final s in seats) {
      needAct[s] = true;
    }
    if (lastTile == null) return;
    for (final s in seats) {
      final opt = _optionsFor(s, lastTile!, lastFrom);
      if (s == humanSeat) {
        _emit('action_prompt', {
          'tile': lastTile!.toJson(),
          'from': lastFrom,
          'can_pung': opt['can_pung'],
          'can_kong': opt['can_kong'],
          'can_win': opt['can_win'],
          'self': false,
        });
      } else {
        _schedule(_botDelay(400, 300), () => _botWaitAction(s));
      }
    }
  }

  void _botWaitAction(int seat) {
    if (_disposed || phase != 'wait_action' || !needAct[seat] || passed[seat]) {
      return;
    }
    final tile = lastTile;
    if (tile == null) return;
    final opt = _optionsFor(seat, tile, lastFrom, robKong: pendingJiaKong);
    if (opt['can_win'] == true) {
      doAction(seat, 'win');
      return;
    }
    if (opt['can_kong'] == true &&
        bot.shouldAnKong(rule, hand: hands[seat], melds: melds[seat], tile: tile)) {
      doAction(seat, 'kong');
      return;
    }
    if (opt['can_pung'] == true &&
        bot.shouldPung(rule, hand: hands[seat], melds: melds[seat], tile: tile)) {
      doAction(seat, 'pung');
      return;
    }
    doAction(seat, 'pass');
  }

  void doAction(int seat, String action) {
    if (phase != 'wait_action' || seat < 0 || seat >= n) return;
    if (won[seat] || !needAct[seat]) return;
    final tile = lastTile;
    switch (action) {
      case 'pung':
        if (tile == null || !canPung(hands[seat], tile)) return;
        final hand = removeN(hands[seat], tile, 2);
        if (hand == null) return;
        hands[seat] = hand;
        melds[seat].add(Meld(MeldType.pung, [tile, tile, tile]));
        current = seat;
        phase = 'discard';
        if (discards[lastFrom].isNotEmpty) discards[lastFrom].removeLast();
        needAct = List.filled(n, false);
        passed = List.filled(n, false);
        _emit('pung', {
          'seat': seat,
          'tile': tile.toJson(),
          'from': lastFrom,
          'melds': melds[seat].map((m) => m.toJson()).toList(),
        });
        if (seat == humanSeat) {
          _emit('hand', {
            'hand': hands[seat].map((t) => t.toJson()).toList(),
            'melds': melds[seat].map((m) => m.toJson()).toList(),
          });
        }
        _emit('turn', {'current': current, 'phase': phase, 'wall': wallAvail()});
        _beginTurn(seat);
        break;
      case 'kong':
        if (tile == null || !canMingKong(hands[seat], tile)) return;
        if (rule == MahjongRule.sichuan &&
            que[seat] >= 0 &&
            tile.suit == que[seat]) {
          return;
        }
        final hand = removeN(hands[seat], tile, 3);
        if (hand == null) return;
        hands[seat] = hand;
        melds[seat].add(Meld(MeldType.mingKong, [tile, tile, tile, tile]));
        kongRecords.add(KongRecord(seat, 'ming', lastFrom, tile.id));
        lastKongKind = 'ming';
        lastKongFrom = lastFrom;
        if (discards[lastFrom].isNotEmpty) discards[lastFrom].removeLast();
        needAct = List.filled(n, false);
        passed = List.filled(n, false);
        _emit('kong', {
          'seat': seat,
          'tile': tile.toJson(),
          'from': lastFrom,
          'kind': 'ming',
          'melds': melds[seat].map((m) => m.toJson()).toList(),
        });
        if (seat == humanSeat) {
          _emit('hand', {
            'hand': hands[seat].map((t) => t.toJson()).toList(),
            'melds': melds[seat].map((m) => m.toJson()).toList(),
          });
        }
        afterKongDraw(seat);
        break;
      case 'win':
        _doRonWin(seat);
        break;
      case 'pass':
        passed[seat] = true;
        needAct[seat] = false;
        for (var i = 0; i < n; i++) {
          if (needAct[i] && !passed[i]) return;
        }
        if (pendingJiaKong) {
          pendingJiaKong = false;
          needAct = List.filled(n, false);
          passed = List.filled(n, false);
          afterKongDraw(lastFrom);
          return;
        }
        nextTurn(lastFrom);
        break;
    }
  }

  void _doRonWin(int seat) {
    final tile = lastTile;
    if (tile == null) return;
    final cand = [...hands[seat], tile];
    final ctx = WinContext(
      robKong: pendingJiaKong,
      que: rule == MahjongRule.sichuan ? que[seat] : null,
    );
    final score = evaluateWin(rule, cand, melds[seat], ctx);
    if (score == null) return;

    // 抢杠胡不做「一炮多响」：这张牌是补杠那家亮出来的，只判最近的一家。
    // 必须在下面把 pendingJiaKong 清掉之前先记下来，否则判断条件恒为真。
    final wasRobKong = pendingJiaKong;

    if (pendingJiaKong) {
      final fs = lastKongFrom;
      if (fs >= 0 && fs < n) {
        for (var mi = 0; mi < melds[fs].length; mi++) {
          final m = melds[fs][mi];
          if (m.type == MeldType.jiaKong &&
              m.tiles.isNotEmpty &&
              m.tiles[0].id == tile.id) {
            melds[fs][mi] = Meld(MeldType.pung, [tile, tile, tile]);
            break;
          }
        }
      }
      if (kongRecords.isNotEmpty) {
        final lastRec = kongRecords.last;
        if (lastRec.kind == 'jia' &&
            lastRec.seat == fs &&
            lastRec.tileId == tile.id) {
          kongRecords.removeLast();
        }
      }
      pendingJiaKong = false;
      winKind = 'rob_jia';
    } else {
      winKind = 'ron';
    }
    winFrom = lastFrom;
    hands[seat] = cand;
    won[seat] = true;
    winSeat = seat;
    winFan = score.fan;
    winNames = score.names;

    // 血战到底支持「一炮多响」：同一张点炮牌允许多家同时胡。
    // 旧实现无条件把 needAct/passed 全部清空，第一个表态的赢家就把其余人的
    // 胡牌机会吞掉了。这里先结算本家，若还有人能胡同一张牌就继续等他们表态。
    // 已经有家对这张牌表过态「过」的，不再回头问第二次。
    final others = <int>[];
    if (rule == MahjongRule.sichuan && !wasRobKong) {
      for (var i = 0; i < n; i++) {
        if (i == seat || won[i] || passed[i]) continue;
        final opt = _optionsFor(i, tile, lastFrom);
        if (opt['can_win'] == true) others.add(i);
      }
    }
    needAct = List.filled(n, false);
    passed = List.filled(n, false);
    _emit('won', {
      'seat': seat,
      'from': winFrom,
      'hand': hands[seat].map((t) => t.toJson()).toList(),
      'continue': rule == MahjongRule.sichuan,
      'won_seats': _wonSeatList(),
      'win_kind': winKind,
    });
    if (rule == MahjongRule.sichuan) {
      _settleSichuanWin(seat, winKind, winFrom);
      if (others.isEmpty) {
        _afterSichuanWin(seat);
      } else {
        _emit('tips', {'msg': '一炮多响：还有 ${others.length} 家可胡'});
        _beginWait(others);
      }
    } else {
      endGame();
    }
  }

  // -------------------------------------------------------------------------
  // 自摸
  // -------------------------------------------------------------------------

  void doSelfWin(int seat) {
    if (phase != 'discard' || seat != current || won[seat]) return;
    final ctx = WinContext(
      selfDraw: true,
      gangFlower: lastDrawWasKong,
      lastTile: wallAvail() == 0,
      que: rule == MahjongRule.sichuan ? que[seat] : null,
    );
    final score = evaluateWin(rule, hands[seat], melds[seat], ctx);
    if (score == null) {
      if (seat == humanSeat) _emit('error', {'msg': '牌型不能胡'});
      return;
    }
    won[seat] = true;
    winSeat = seat;
    winFrom = -1;
    winFan = score.fan;
    winNames = score.names;
    if (rule != MahjongRule.sichuan && lastKongKind == 'ming') {
      winKind = 'ming_flower';
    } else {
      winKind = 'self';
    }
    needAct = List.filled(n, false);
    passed = List.filled(n, false);
    _emit('won', {
      'seat': seat,
      'from': -1,
      'hand': hands[seat].map((t) => t.toJson()).toList(),
      'continue': rule == MahjongRule.sichuan,
      'won_seats': _wonSeatList(),
      'win_kind': winKind,
      'kong_kind': lastKongKind,
    });
    if (rule == MahjongRule.sichuan) {
      _settleSichuanWin(seat, winKind, -1);
      _afterSichuanWin(seat);
    } else {
      endGame();
    }
  }

  List<int> _wonSeatList() {
    final out = <int>[];
    for (var i = 0; i < n; i++) {
      if (won[i]) out.add(i);
    }
    return out;
  }

  void _settleSichuanWin(int seat, String kind, int from) {
    final fan = winFan;
    final pay = sichuanPay(fan);
    if (kind == 'self') {
      for (var i = 0; i < n; i++) {
        if (i == seat) continue;
        sichuanDelta[i] -= pay;
        sichuanDelta[seat] += pay;
      }
    } else {
      if (from >= 0 && from < n && from != seat) {
        sichuanDelta[from] -= pay;
        sichuanDelta[seat] += pay;
      }
    }
  }

  void _afterSichuanWin(int afterSeat) {
    phase = 'discard';
    needAct = List.filled(n, false);
    passed = List.filled(n, false);
    pendingJiaKong = false;
    // 血战到底：牌墙耗尽或仅剩一家未胡即结束。
    if (wallAvail() == 0 || _wonSeatList().length >= n - 1) {
      endGame();
      return;
    }
    _emit('tips', {'msg': '血战继续（已胡 ${_wonSeatList().length} 人）'});
    nextTurn(afterSeat);
  }

  // -------------------------------------------------------------------------
  // 回合推进
  // -------------------------------------------------------------------------

  void nextTurn(int after) {
    if (_disposed) return;
    for (var k = 1; k <= n; k++) {
      final i = (after + k) % n;
      if (won[i]) continue;
      if (wallAvail() == 0) {
        isHuang = true;
        endGame();
        return;
      }
      if (!drawOne(i)) {
        isHuang = true;
        endGame();
        return;
      }
      current = i;
      phase = 'discard';
      lastDrawWasKong = false;
      if (i == humanSeat) {
        _emit('draw', {
          'tile': hands[i].last.toJson(),
          'hand': hands[i].map((t) => t.toJson()).toList(),
          'melds': melds[i].map((m) => m.toJson()).toList(),
        });
      } else {
        _emit('seat_draw', {'seat': i});
      }
      _emit('turn', {'current': current, 'phase': phase, 'wall': wallAvail()});
      _beginTurn(i);
      return;
    }
    endGame();
  }

  void _beginTurn(int seat) {
    if (seat == humanSeat) {
      _sendSelfOptions(seat);
    } else {
      _schedule(_botDelay(350, 450), () => _botTurn(seat));
    }
  }

  void _botTurn(int seat) {
    if (_disposed || phase != 'discard' || current != seat) return;
    if (won[seat]) return;
    final ctx = WinContext(
      selfDraw: true,
      gangFlower: lastDrawWasKong,
      lastTile: wallAvail() == 0,
      que: rule == MahjongRule.sichuan ? que[seat] : null,
    );
    final score = evaluateWin(rule, hands[seat], melds[seat], ctx);
    if (score != null) {
      doSelfWin(seat);
      return;
    }
    for (final t in canAnKong(hands[seat])) {
      if (rule == MahjongRule.sichuan &&
          que[seat] >= 0 &&
          t.suit == que[seat]) {
        continue;
      }
      if (bot.shouldAnKong(rule, hand: hands[seat], melds: melds[seat], tile: t)) {
        doKong(seat, 'an', t);
        return;
      }
    }
    for (final t in canJiaKong(hands[seat], melds[seat])) {
      if (rule == MahjongRule.sichuan &&
          que[seat] >= 0 &&
          t.suit == que[seat]) {
        continue;
      }
      if (bot.shouldJiaKong(
          rule, hand: hands[seat], melds: melds[seat], tile: t)) {
        doKong(seat, 'jia', t);
        return;
      }
    }
    final rem = remainingTiles(_visibleFor(seat), honors: _honors);
    final d = bot.chooseDiscard(
      rule,
      hand: hands[seat],
      melds: melds[seat],
      remaining: rem,
      excludeSuit: rule == MahjongRule.sichuan ? que[seat] : -1,
    );
    doDiscard(seat, d);
  }

  List<Tile> _visibleFor(int seat) {
    final v = <Tile>[...hands[seat]];
    for (final row in discards) {
      v.addAll(row);
    }
    for (final row in melds) {
      for (final m in row) {
        v.addAll(m.tiles);
      }
    }
    return v;
  }

  Duration _botDelay(int base, int spread) =>
      Duration(milliseconds: base + rng.nextInt(spread));

  void _sendSelfOptions(int seat) {
    // 已胡玩家（血战到底）不再提示可胡/可杠：其手牌本身已是一副和牌，
    // 再问一次会给出「自摸」按钮，点了却什么都不会发生。
    if (won[seat]) return;
    final ctx = WinContext(
      selfDraw: true,
      gangFlower: lastDrawWasKong,
      lastTile: wallAvail() == 0,
      que: rule == MahjongRule.sichuan ? que[seat] : null,
    );
    final canWin = evaluateWin(rule, hands[seat], melds[seat], ctx) != null;
    var an = canAnKong(hands[seat]);
    var jia = canJiaKong(hands[seat], melds[seat]);
    if (rule == MahjongRule.sichuan && que[seat] >= 0) {
      an = an.where((t) => t.suit != que[seat]).toList();
      jia = jia.where((t) => t.suit != que[seat]).toList();
    }
    if (!canWin && an.isEmpty && jia.isEmpty) return;
    _emit('self_options', {
      'can_win': canWin,
      'an_kong': an.map((t) => t.toJson()).toList(),
      'jia_kong': jia.map((t) => t.toJson()).toList(),
      'hand': hands[seat].map((t) => t.toJson()).toList(),
      'melds': melds[seat].map((m) => m.toJson()).toList(),
    });
    if (canWin) {
      _emit('action_prompt', {
        'tile': hands[seat].last.toJson(),
        'from': -1,
        'can_pung': false,
        'can_kong': false,
        'can_win': true,
        'self': true,
      });
    }
  }

  // -------------------------------------------------------------------------
  // 杠
  // -------------------------------------------------------------------------

  void doKong(int seat, String kind, Tile tile) {
    if (phase != 'discard' || seat != current) return;
    if (rule == MahjongRule.sichuan &&
        que[seat] >= 0 &&
        tile.suit == que[seat]) {
      return;
    }
    switch (kind) {
      case 'an':
        if (countId(hands[seat], tile.id) < 4) return;
        final hand = removeN(hands[seat], tile, 4);
        if (hand == null) return;
        hands[seat] = hand;
        melds[seat].add(Meld(MeldType.anKong, [tile, tile, tile, tile]));
        kongRecords.add(KongRecord(seat, 'an', -1, tile.id));
        lastKongKind = 'an';
        lastKongFrom = -1;
        _emit('kong', {
          'seat': seat,
          'tile': tile.toJson(),
          'from': -1,
          'kind': 'an',
          'melds': _maskAnKong(melds[seat]).map((m) => m.toJson()).toList(),
          'show_tiles': 2,
          'hidden_tiles': 2,
        });
        if (seat == humanSeat) {
          _emit('hand', {
            'hand': hands[seat].map((t) => t.toJson()).toList(),
            'melds': melds[seat].map((m) => m.toJson()).toList(),
          });
        }
        afterKongDraw(seat);
        break;
      case 'jia':
        final idx = findPungMeldIndex(melds[seat], tile);
        if (idx < 0 || countId(hands[seat], tile.id) < 1) return;
        final hand = removeOne(hands[seat], tile);
        if (hand == null) return;
        hands[seat] = hand;
        melds[seat][idx] = Meld(MeldType.jiaKong, [tile, tile, tile, tile]);
        kongRecords.add(KongRecord(seat, 'jia', -1, tile.id));
        lastKongKind = 'jia';
        lastKongFrom = -1;
        lastFrom = seat;
        lastTile = tile;
        phase = 'wait_action';
        pendingJiaKong = true;
        passed = List.filled(n, false);
        needAct = List.filled(n, false);
        _emit('kong', {
          'seat': seat,
          'tile': tile.toJson(),
          'from': seat,
          'kind': 'jia',
          'melds': melds[seat].map((m) => m.toJson()).toList(),
          'robbable': true,
        });
        if (seat == humanSeat) {
          _emit('hand', {
            'hand': hands[seat].map((t) => t.toJson()).toList(),
            'melds': melds[seat].map((m) => m.toJson()).toList(),
          });
        }
        final robs = <int>[];
        for (var i = 0; i < n; i++) {
          if (i == seat || won[i]) continue;
          final opt = _optionsFor(i, tile, seat, robKong: true);
          if (opt['can_win'] == true) robs.add(i);
        }
        if (robs.isEmpty) {
          pendingJiaKong = false;
          needAct = List.filled(n, false);
          passed = List.filled(n, false);
          afterKongDraw(seat);
        } else {
          for (final s in robs) {
            needAct[s] = true;
          }
          if (robs.contains(humanSeat)) {
            _emit('action_prompt', {
              'tile': tile.toJson(),
              'from': seat,
              'can_pung': false,
              'can_kong': false,
              'can_win': true,
              'self': false,
              'rob_kong': true,
            });
          }
          for (final s in robs) {
            if (s != humanSeat) {
              _schedule(_botDelay(350, 300), () => _botWaitAction(s));
            }
          }
        }
        break;
    }
  }

  void afterKongDraw(int seat) {
    // 杠后补牌从「整副牌墙的最后一张」摸，允许动用封牌 —— 与服务端 main.go 的
    // afterKongDraw 完全一致（"kong supplement: always last tile of entire wall
    // (may use sealed)"）。
    //
    // 不能改成从牌头摸：wallAvail = 牌墙长度 - sealedN，取牌尾时两边同时减一，
    // 可摸牌数不变，效果等同于真实麻将「杠后从牌尾岭上补牌」；
    // 若改从牌头摸，每次杠都会额外吃掉一张可摸牌，牌局会明显变短，单机与联机也不一致。
    if (wall.isEmpty) {
      isHuang = true;
      endGame();
      return;
    }
    final t = wall.removeLast();
    if (sealedN > 0) sealedN--;
    hands[seat].add(t);
    current = seat;
    phase = 'discard';
    pendingJiaKong = false;
    lastDrawWasKong = true;
    needAct = List.filled(n, false);
    passed = List.filled(n, false);
    if (seat == humanSeat) {
      _emit('draw', {
        'tile': t.toJson(),
        'hand': hands[seat].map((x) => x.toJson()).toList(),
        'melds': melds[seat].map((m) => m.toJson()).toList(),
        'kong_draw': true,
        'kong_kind': lastKongKind,
      });
    } else {
      _emit('seat_draw', {'seat': seat});
    }
    _emit('turn', {'current': seat, 'phase': 'discard', 'wall': wallAvail()});
    _beginTurn(seat);
  }

  List<Meld> _maskAnKong(List<Meld> ms) => ms.map((m) {
        if (m.type == MeldType.anKong && m.tiles.length >= 2) {
          return Meld(m.type, [m.tiles[0], m.tiles[1]]);
        }
        return m;
      }).toList();

  // -------------------------------------------------------------------------
  // 结算
  // -------------------------------------------------------------------------

  List<int> scoreKongFees(int count, List<KongRecord> recs) {
    final delta = List<int>.filled(count, 0);
    if (count <= 1) return delta;
    for (final r in recs) {
      if (r.seat < 0 || r.seat >= count) continue;
      switch (r.kind) {
        case 'ming':
          if (r.from >= 0 && r.from < count && r.from != r.seat) {
            delta[r.from] -= 3;
            delta[r.seat] += 3;
          }
          break;
        case 'an':
          for (var i = 0; i < count; i++) {
            if (i == r.seat) continue;
            delta[i] -= 2;
            delta[r.seat] += 2;
          }
          break;
        case 'jia':
          // 补杠：其余三家各付 1 分（共 3 分）。
          // 服务端 ScoreKongFees 原本是「只有下家付 1 分」，本版两端统一改成三家各付。
          for (var i = 0; i < count; i++) {
            if (i == r.seat) continue;
            delta[i] -= 1;
            delta[r.seat] += 1;
          }
          break;
      }
    }
    return delta;
  }

  void endGame() {
    if (_disposed) return;
    final kon = scoreKongFees(n, kongRecords);
    final winDelta = List<int>.filled(n, 0);
    final detail = <String, dynamic>{};

    // 川麻是「血战到底」：已经胡了的家即使最后流局，前面累计的分也必须照算。
    // 旧实现把整块结算挂在 !isHuang 上，一旦牌墙摸空走到 isHuang=true 分支，
    // 先胡那几家的分会被静默丢掉（结算面板上全是 0）。
    final settledSeats = _wonSeatList();
    if (rule == MahjongRule.sichuan && settledSeats.isNotEmpty) {
      for (var i = 0; i < n; i++) {
        winDelta[i] += sichuanDelta[i];
      }
      detail.addAll({
        'win_seat': winSeat,
        'win_kind': winKind,
        'last_from': winFrom,
        'base': baseScore,
        'fan': winFan,
        'names': winNames,
        'pay': sichuanPay(winFan),
      });
    } else if (!isHuang && winSeat >= 0 && winSeat < n && won[winSeat]) {
      switch (rule) {
        case MahjongRule.guiyang:
          _settleGuiyang(winDelta, detail);
          break;
        case MahjongRule.guangdong:
          _settleGuangdong(winDelta, detail);
          break;
        default:
          _settleTuidaohu(winDelta, detail);
      }
    }

    final result = <Map<String, dynamic>>[];
    for (var i = 0; i < n; i++) {
      final d = kon[i] + winDelta[i];
      golds[i] += d;
      result.add({
        'name': names[i],
        'seat': i,
        'won': won[i],
        'hand': hands[i].map((t) => t.toJson()).toList(),
        'kong_delta': kon[i],
        'win_delta': winDelta[i],
        'delta': d,
        'gold': golds[i],
      });
    }
    final currentDealer = dealer;
    // 流局庄家连庄，有胡则庄家轮转（川麻只要有人胡过就不连庄）。
    final somebodyWon = settledSeats.isNotEmpty ||
        (!isHuang && winSeat >= 0 && winSeat < n && won[winSeat]);
    final nextDealer = somebodyWon ? (dealer + 1) % n : dealer;
    _emit('game_over', {
      'result': result,
      'huang': isHuang,
      'dealer': currentDealer,
      'next_dealer': nextDealer,
      'detail': detail,
      'kongs': kongRecords
          .map((r) => {
                'seat': r.seat,
                'kind': r.kind,
                'from': r.from,
                'tile_id': r.tileId,
              })
          .toList(),
    });
    dealer = nextDealer;
    phase = 'over';
  }

  void _settleTuidaohu(List<int> winDelta, Map<String, dynamic> detail) {
    final ws = winSeat;
    // 本作不做买马：胡牌收入 = 基础分 × 牌型倍数（七对 / 十三不靠 ×2，清一色 ×6）。
    var patternMul = tuidaohuPatternMultiplier(hands[ws], melds[ws]);
    if (patternMul < 1) patternMul = 1;
    final pay = baseScore * patternMul;
    if (winKind == 'ming_flower' || winKind == 'rob_jia') {
      // 点杠开花 / 抢杠胡：由放杠的那一家独赔 3 倍。
      var payer = winKind == 'ming_flower' ? lastKongFrom : winFrom;
      if (payer < -1) payer = -1;
      if (payer >= 0 && payer < n && payer != ws) {
        winDelta[payer] -= pay * 3;
        winDelta[ws] += pay * 3;
      } else {
        for (var i = 0; i < n; i++) {
          if (i == ws) continue;
          winDelta[i] -= pay;
          winDelta[ws] += pay;
        }
      }
    } else {
      for (var i = 0; i < n; i++) {
        if (i == ws) continue;
        winDelta[i] -= pay;
        winDelta[ws] += pay;
      }
    }
    detail.addAll({
      'win_seat': ws,
      'win_kind': winKind,
      'pattern_mul': patternMul,
      'pay': pay,
      'base': baseScore,
      'last_kong': lastKongKind,
    });
  }

  void _settleGuiyang(List<int> winDelta, Map<String, dynamic> detail) {
    final ws = winSeat;
    final fan = winFan;
    if (winKind == 'self') {
      for (var i = 0; i < n; i++) {
        if (i == ws) continue;
        winDelta[i] -= fan;
        winDelta[ws] += fan;
      }
    } else if (winFrom >= 0 && winFrom < n && winFrom != ws) {
      winDelta[winFrom] -= fan;
      winDelta[ws] += fan;
    }

    // 捉鸡：翻一张牌，幺鸡与翻出牌皆为鸡
    chickenFlip = wall.isNotEmpty ? wall.removeLast() : null;
    final chickenIds = <int>{21};
    if (chickenFlip != null) chickenIds.add(chickenFlip!.id);
    final counts = List<int>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      var c = 0;
      for (final id in chickenIds) {
        c += countId(hands[i], id);
        for (final m in melds[i]) {
          c += m.tiles.where((t) => t.id == id).length;
        }
      }
      if (chickenFlip != null && chickenFlip!.id == 21) c *= 2;
      counts[i] = c;
    }
    for (var i = 0; i < n; i++) {
      winDelta[i] += counts[i] * (n - 1);
      for (var j = 0; j < n; j++) {
        if (i == j) continue;
        winDelta[i] -= counts[j];
      }
    }
    detail.addAll({
      'win_seat': ws,
      'win_kind': winKind,
      'fan': fan,
      'names': winNames,
      'chicken_tile': chickenFlip?.toJson(),
      'chickens': counts,
    });
  }

  void _settleGuangdong(List<int> winDelta, Map<String, dynamic> detail) {
    final ws = winSeat;
    final fan = winFan;
    var payer = -1;
    if (winKind == 'self') {
      for (var i = 0; i < n; i++) {
        if (i == ws) continue;
        winDelta[i] -= fan;
        winDelta[ws] += fan;
      }
    } else if (winFrom >= 0 && winFrom < n && winFrom != ws) {
      payer = winFrom;
      winDelta[payer] -= fan;
      winDelta[ws] += fan;
    }
    detail.addAll({
      'win_seat': ws,
      'win_kind': winKind,
      'fan': fan,
      'names': winNames,
      'payer': payer,
    });
  }

  // -------------------------------------------------------------------------
  // 牌墙工具
  // -------------------------------------------------------------------------

  int wallAvail() {
    final a = wall.length - sealedN;
    return a < 0 ? 0 : a;
  }

  bool drawOne(int seat) {
    if (wallAvail() == 0) return false;
    hands[seat].add(wall.removeAt(0));
    return true;
  }

  // -------------------------------------------------------------------------
  // 消息入口
  // -------------------------------------------------------------------------

  void handle(String type, Map<String, dynamic> data) {
    switch (type) {
      case 'ping':
        _emit('pong', {'t': DateTime.now().millisecondsSinceEpoch ~/ 1000});
        break;
      case 'discard':
        final raw = data['tile'];
        if (raw is Map) {
          doDiscard(humanSeat, Tile.fromJson(Map<String, dynamic>.from(raw)));
        }
        break;
      case 'action':
        final a = '${data['action'] ?? ''}';
        if (a.isNotEmpty) doAction(humanSeat, a);
        break;
      case 'self_win':
        doSelfWin(humanSeat);
        break;
      case 'rob_kong':
        final a = '${data['action'] ?? 'win'}';
        doAction(humanSeat, a.isEmpty ? 'win' : a);
        break;
      case 'kong':
        final kind = '${data['kind'] ?? ''}';
        final raw = data['tile'];
        if (raw is Map && (kind == 'an' || kind == 'jia')) {
          doKong(humanSeat, kind, Tile.fromJson(Map<String, dynamic>.from(raw)));
        }
        break;
      case 'exchange':
        final raw = data['tiles'];
        if (raw is List) {
          final tiles = raw
              .whereType<Map>()
              .map((e) => Tile.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          _doExchange(humanSeat, tiles);
        }
        break;
      case 'dingque':
        final suit = Tile.asInt(data['suit']);
        _doDingque(humanSeat, suit);
        break;
      case 'set_name':
        final nm = '${data['name'] ?? ''}'.trim();
        if (nm.isNotEmpty) {
          names[humanSeat] = nm;
          _emit('profile', {
            'name': names[humanSeat],
            'gold': golds[humanSeat],
            'username': 'offline',
            'user_id': 0,
            'guest': true,
          });
        }
        break;
      case 'list_rooms':
        _emit('room_list', <dynamic>[]);
        break;
      default:
        break;
    }
  }
}
