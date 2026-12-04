import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'engine/bot.dart';
import 'engine/local_server.dart';
import 'engine/tiles.dart';
import 'models.dart';

/// 连接 Go 麻将服: ws://host:8081/ws
/// 断线后自动重连；session 按进程 PID 分文件，同机多开互不抢座位。
class GameClient extends ChangeNotifier {
  /// 新账号 / 单机模式起始金币（集中管理，避免魔法数散落）。
  static const int initialGold = 10000;
  /// 默认玩家昵称。
  static const String defaultPlayerName = '玩家';

  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  Timer? _heartbeat;
  Timer? _reconnectTimer;
  Timer? _handshakeTimer;
  int _reconnectAttempt = 0;
  bool _socketOpening = false;
  DateTime _lastActive = DateTime.now();

  String serverUrl = '';
  String playerId = '';
  /// 持久化会话 ID：杀进程后再开也应恢复
  String sessionId = '';
  String playerName = '';
  int gold = initialGold;
  String username = '';
  int userId = 0;
  bool loggedIn = false;
  bool guestMode = true;
  String status = '未连接';
  bool connected = false;
  bool _manualDisconnect = false;
  bool _sessionLoaded = false;

  /// 离线单机模式
  LocalServer? _local;
  bool offline = false;
  int offlineDifficulty = BotLevel.hard;
  /// 下一局离线对战的庄家座位（跨局轮转）。
  int offlineDealer = 0;
  bool get isOffline => offline;

  RoomState? room;
  List<RoomInfo> roomList = [];

  bool inGame = false;
  int mySeat = -1;
  List<String> playerNames = [];
  List<Tile> hand = [];
  List<dynamic> melds = []; // 自己的副露
  List<Tile> anKongOptions = [];
  List<Tile> jiaKongOptions = [];
  bool canAnOrJia = false;
  List<String> discardLog = [];
  int current = -1;
  /// 最近一张弃牌（用于桌面高亮）。
  Tile? lastDiscardTile;
  int lastDiscardSeat = -1;
  /// 摸牌序号（用于摸牌动画每次重新触发）。
  int drawSerial = 0;
  String phase = '';
  int wall = 0;
  bool inExchange = false;
  bool inDingQue = false;
  List<int> selectedIndices = [];

  int myQue = -1;
  List<int> allQue = [];
  final Map<int, int> highlightIds = {};

  bool showActions = false;
  bool canPung = false;
  bool canWin = false;
  bool actionSelf = false;

  String lastError = '';
  final Set<int> wonSeats = {};
  String rule = '';
  String notice = '';

  // tuidaohu UI state
  int dealer = 0;
  int sealedN = 0;
  bool canMingKong = false;
  bool robKong = false;
  bool lastKongDraw = false;
  String lastWinKind = '';
  String settleText = '';
  /// 结算结构化明细：结算面板用表格渲染，不再从 settleText 里反推数字。
  List<SettleRow> settleRows = [];
  int settleFan = 0;
  List<String> settleFanNames = [];
  /// 推倒胡牌型倍数（七对 / 十三不靠 ×2，清一色 ×6）。本作不做买马。
  int patternMul = 1;
  bool lastHuang = false;

  /// Per-seat table data for 3D view
  List<List<Tile>> seatDiscards = [];
  List<List<dynamic>> seatMelds = [];
  List<int> seatHandCounts = [];

  /// 结算后亮出的各家手牌（按座位）。为空表示未结算。
  List<List<Tile>> revealedHands = [];
  bool gameOver = false;
  bool get revealAll => revealedHands.isNotEmpty;

  /// 关闭结算面板，返回大厅/房间。
  void dismissGameOver() {
    gameOver = false;
    // 同时收回亮出的手牌，否则回到大厅/房间后别人的牌还是明着的。
    revealedHands = [];
    notifyListeners();
  }

  /// Per-process session so two clients on one device keep different player IDs.
  File get _sessionFile {
    final dir = Directory.systemTemp;
    return File(
      '${dir.path}${Platform.pathSeparator}mahjong_client_session_$pid.json',
    );
  }

  Future<void> _loadSession() async {
    if (_sessionLoaded) return;
    _sessionLoaded = true;
    try {
      final f = _sessionFile;
      if (await f.exists()) {
        final m = jsonDecode(await f.readAsString());
        if (m is Map) {
          final sid = '${m['session_id'] ?? ''}';
          final name = '${m['name'] ?? ''}';
          final un = '${m['username'] ?? ''}';
          final uid = Tile.asInt(m['user_id']);
          if (sid.isNotEmpty) sessionId = sid;
          if (name.isNotEmpty) playerName = name;
          if (un.isNotEmpty) {
            username = un;
            loggedIn = true;
            guestMode = false;
          }
          if (uid > 0) userId = uid;
          if (m['logged_in'] == true) {
            loggedIn = true;
            guestMode = false;
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _saveSession() async {
    try {
      await _sessionFile.writeAsString(jsonEncode({
        'session_id': sessionId,
        'name': playerName,
        'username': username,
        'user_id': userId,
        'logged_in': loggedIn,
      }));
    } catch (_) {}
  }

  Future<void> connect(String url, String name) async {
    _manualDisconnect = false;
    // 手动重连是一次全新的尝试，退避计数必须归零，
    // 否则上次累积的 attempt 会让新连接起步就等很久。
    _reconnectAttempt = 0;
    serverUrl = url.trim();
    await _loadSession();
    // 用户输入的名字优先；若空则用本地缓存名
    final n = name.trim();
    if (n.isNotEmpty) {
      playerName = n;
    } else if (playerName.isEmpty) {
      playerName = defaultPlayerName;
    }
    await _saveSession();
    await _openSocket();
  }

  Future<void> _openSocket() async {
    if (_socketOpening) return; // 防重入：避免并发双连接竞态
    _socketOpening = true;
    try {
      await _openSocketInner();
    } finally {
      _socketOpening = false;
    }
  }

  Future<void> _openSocketInner() async {
    await _cleanupSocket(closeSink: true);
    await _loadSession();
    status = sessionId.isNotEmpty ? '重连中...' : '连接中...';
    notifyListeners();
    try {
      final uri = Uri.parse(serverUrl);
      _ch = WebSocketChannel.connect(uri);
      // 仅当 WebSocket 底层握手成功、sub 建立后才置为已连接；
      // 这里握手由 stream 首帧驱动，仍先给连接中状态。
      status = '已连接，等待服务器...';
      notifyListeners();
      _sub = _ch!.stream.listen(
        _onData,
        onError: (e) {
          status = '连接错误: $e';
          connected = false;
          notifyListeners();
          _scheduleReconnect();
        },
        onDone: () {
          status = '连接已断开';
          connected = false;
          notifyListeners();
          if (!_manualDisconnect) {
            _scheduleReconnect();
          }
        },
      );
      connected = true;
      _startHeartbeat();
      // 握手超时：若在 _HANDSHAKE_TIMEOUT 内未收到服务器任何消息，判为连接失败并重连，
      // 避免目标不可达时 UI 长期停留在“已连接”假象。
      _handshakeTimer?.cancel();
      _handshakeTimer = Timer(_HANDSHAKE_TIMEOUT, () {
        if (!connected || _manualDisconnect) return;
        status = '连接超时（服务器无响应）';
        connected = false;
        notifyListeners();
        _cleanupSocket(closeSink: true);
        _scheduleReconnect();
      });
    } catch (e) {
      _handshakeTimer?.cancel();
      status = '连接失败: $e';
      connected = false;
      notifyListeners();
      _scheduleReconnect();
    }
  }

  static const Duration _HANDSHAKE_TIMEOUT = Duration(seconds: 8);

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _lastActive = DateTime.now();
    _heartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!connected) return;
      // 若超过 50s 未收到服务器任何消息(pong/数据),判定为死链,强制重连。
      final idle = DateTime.now().difference(_lastActive);
      if (idle.inSeconds > 50) {
        status = '服务器心跳超时，重新连接...';
        connected = false;
        notifyListeners();
        _cleanupSocket(closeSink: true);
        _scheduleReconnect();
        return;
      }
      send('ping');
    });
  }

  void _scheduleReconnect() {
    if (_manualDisconnect) return;
    if (serverUrl.isEmpty) return;
    _reconnectTimer?.cancel();
    // 指数退避:1,2,4,8,16,30,30,... 封顶 30s。
    final delaySec = math.min(1 << (_reconnectAttempt > 5 ? 5 : _reconnectAttempt), 30);
    _reconnectAttempt++;
    _reconnectTimer = Timer(Duration(seconds: delaySec), () {
      if (_manualDisconnect || connected) return;
      status = sessionId.isNotEmpty ? '自动恢复会话...' : '自动重连...';
      notifyListeners();
      _openSocket();
    });
  }

  Future<void> disconnect() async {
    if (offline) {
      stopOffline();
      return;
    }
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _heartbeat?.cancel();
    // 手动断开：清本地会话，下次是新 ID
    sessionId = '';
    try {
      if (await _sessionFile.exists()) await _sessionFile.delete();
    } catch (_) {}
    await _cleanupSocket(closeSink: true);
    connected = false;
    playerId = '';
    room = null;
    inGame = false;
    status = '已断开';
    notifyListeners();
  }

  /// 开始一局离线人机对战。[dealer] 为庄家座位，不传则随机。
  /// [name] 为牌桌上显示的昵称（沿用连接页填写的名字）。
  void startOffline(
    String rule, {
    int bots = 3,
    int difficulty = BotLevel.hard,
    int? dealer,
    String? name,
  }) {
    stopOffline();
    offline = true;
    offlineDifficulty = difficulty;
    final seatCount = bots + 1;
    final initDealer =
        (dealer ?? (DateTime.now().millisecondsSinceEpoch % seatCount))
            .clamp(0, seatCount - 1);
    offlineDealer = initDealer;
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _heartbeat?.cancel();
    sessionId = '';
    playerId = 'OFFLINE';
    final keepName = (name ?? playerName).trim();
    playerName = keepName.isEmpty ? '我' : keepName;
    username = '';
    userId = 0;
    loggedIn = true;
    guestMode = true;
    serverUrl = '';
    room = null;
    gold = initialGold;
    inGame = true;
    connected = true;
    this.rule = rule;
    mySeat = 0;
    status = '单机开局 · ${MahjongRule.displayName(rule)}';
    _local = LocalServer(
      rule: rule,
      botCount: bots,
      difficulty: difficulty,
      initialDealer: initDealer,
      humanName: playerName,
      emit: (type, data) => _handle(ServerMsg(type: type, data: data)),
    );
    _local!.start();
    notifyListeners();
  }

  /// 退出离线模式并回到主界面。
  void stopOffline() {
    if (_local != null) {
      _local!.dispose();
      _local = null;
    }
    if (offline || connected) {
      offline = false;
      connected = false;
      inGame = false;
      inDingQue = false;
      inExchange = false;
      showActions = false;
      sessionId = '';
      playerId = '';
      status = '未连接';
      notifyListeners();
    }
  }

  /// 离线再来一局（庄家按上一局结果轮转）。
  void restartOffline() {
    final r = rule.isEmpty ? MahjongRule.tuidaohu : rule;
    startOffline(r, difficulty: offlineDifficulty, dealer: offlineDealer);
  }

  Future<void> _cleanupSocket({required bool closeSink}) async {
    _heartbeat?.cancel();
    _heartbeat = null;
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    await _sub?.cancel();
    _sub = null;
    if (closeSink) {
      try {
        await _ch?.sink.close();
      } catch (_) {}
    }
    _ch = null;
  }

  @override
  void dispose() {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _heartbeat?.cancel();
    _sub?.cancel();
    _ch?.sink.close();
    _local?.dispose();
    _local = null;
    super.dispose();
  }

  void onAppResumed() {
    if (_manualDisconnect) return;
    if (!connected && serverUrl.isNotEmpty) {
      status = '恢复连接...';
      notifyListeners();
      _openSocket();
    } else if (connected) {
      send('ping');
    }
  }

  void send(String type, [Map<String, dynamic>? data]) {
    if (_local != null) {
      _local!.handle(type, data ?? <String, dynamic>{});
      return;
    }
    if (_ch == null || !connected) return;
    final payload = <String, dynamic>{'type': type};
    if (data != null) payload['data'] = data;
    try {
      _ch!.sink.add(jsonEncode(payload));
    } catch (_) {}
  }

  void _trySendResume() {
    if (sessionId.isEmpty) return;
    send('resume', {
      'player_id': sessionId,
      'name': playerName,
    });
    status = '正在恢复 ID $sessionId ...';
    notifyListeners();
  }

  void _onData(dynamic raw) {
    // 收到首条服务器消息即证明握手成功，取消握手超时。
    _handshakeTimer?.cancel();
    _lastActive = DateTime.now();
    if (_reconnectAttempt > 0) _reconnectAttempt = 0; // 收到数据即重置退避
    try {
      final msg = ServerMsg.fromRaw(raw as String);
      _handle(msg);
    } catch (e) {
      status = '解析消息失败: $e';
      notifyListeners();
    }
  }

  @visibleForTesting
  void debugHandle(String type, dynamic data) {
    _handle(ServerMsg(type: type, data: data));
  }

  Map<String, dynamic> _map(dynamic d) {
    if (d is Map<String, dynamic>) return d;
    if (d is Map) return Map<String, dynamic>.from(d);
    return {};
  }

  List<Tile> _tiles(dynamic d) {
    if (d is! List) return [];
    return d
        .whereType<Map>()
        .map((e) => Tile.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  void _setHighlightFromTiles(List<Tile> tiles) {
    highlightIds.clear();
    for (final t in tiles) {
      highlightIds[t.id] = (highlightIds[t.id] ?? 0) + 1;
    }
  }

  void _setHighlightOne(Tile? t) {
    highlightIds.clear();
    if (t != null) highlightIds[t.id] = 1;
  }

  static String queName(int s) {
    if (s == 0) return '万';
    if (s == 1) return '筒';
    if (s == 2) return '条';
    return '?';
  }

  void _bindSession(String id) {
    if (id.isEmpty) return;
    playerId = id;
    sessionId = id;
    _saveSession();
  }

  void _handle(ServerMsg msg) {
    final d = msg.data;
    switch (msg.type) {
      case 'connected':
        final m = _map(d);
        final newId = '${m['id'] ?? ''}';
        playerId = newId;
        if (m['gold'] != null) gold = Tile.asInt(m['gold']);
        if (offline) {
          status = '单机模式';
          break;
        }
        // resume first if same machine session
        if (sessionId.isNotEmpty && sessionId != newId) {
          status = '连接成功，自动恢复...';
          notifyListeners();
          Future.microtask(_trySendResume);
        } else {
          _bindSession(newId);
          status = '已连接，请登录或游客进入';
        }
        break;
      case 'auth_ok':
        final m = _map(d);
        loggedIn = true;
        guestMode = false;
        userId = Tile.asInt(m['user_id']);
        username = '${m['username'] ?? username}';
        if (m['name'] != null) playerName = '${m['name']}';
        if (m['gold'] != null) gold = Tile.asInt(m['gold']);
        if (m['id'] != null) _bindSession('${m['id']}');
        status = '登录成功 $username · $gold币';
        notice = '欢迎，$playerName';
        _saveSession();
        listRooms();
        break;
      case 'auth_fail':
        final m = _map(d);
        lastError = '${m['msg'] ?? '登录失败'}';
        status = lastError;
        notice = lastError;
        break;
      case 'resume_ok':
        final m = _map(d);
        final rid = '${m['id'] ?? sessionId}';
        _bindSession(rid);
            if (m['gold'] != null) gold = Tile.asInt(m['gold']);
        if (m['name'] != null) playerName = '${m['name']}';
        if (m['room'] is Map) {
          room = RoomState.fromJson(Map<String, dynamic>.from(m['room'] as Map));
        }
        inGame = m['in_game'] == true;
        mySeat = Tile.asInt(m['seat']);
        rule = '${m['rule'] ?? rule}';
        final names = m['players'];
        if (names is List) {
          playerNames = names.map((e) => '$e').toList();
        }
        if (inGame) {
          hand = _tiles(m['hand']);
          hand.sort((a, b) => a.id.compareTo(b.id));
          melds = m['melds'] is List ? List<dynamic>.from(m['melds'] as List) : [];
          _resetTableSeats();
          _ingestDiscardsMatrix(m['discards']);
          _ingestMeldsMatrix(m['all_melds']);
          if (mySeat >= 0) {
            _ensureSeats(mySeat + 1);
            seatMelds[mySeat] = List<dynamic>.from(melds);
            seatHandCounts[mySeat] = hand.length;
          }
          final hc = m['hand_count'];
          // optional per-seat not provided; keep defaults
          if (hc != null && mySeat >= 0) {
            seatHandCounts[mySeat] = Tile.asInt(hc);
          }
          phase = '${m['phase'] ?? ''}';
          current = Tile.asInt(m['current']);
          wall = Tile.asInt(m['wall']);
          myQue = m.containsKey('que') ? Tile.asInt(m['que']) : myQue;
          final aq = m['all_que'];
          if (aq is List) {
            allQue = aq.map((e) => Tile.asInt(e)).toList();
          }
          final won = m['won'];
          if (won is List) {
            wonSeats.clear();
            for (var i = 0; i < won.length; i++) {
              if (won[i] == true) wonSeats.add(i);
            }
          }
          inExchange = m['need_exchange'] == true;
          inDingQue = m['need_dingque'] == true;
          selectedIndices = [];
          showActions = false;
          status = '重连成功 ID=$playerId 座位$mySeat';
          notice = '已恢复同一用户 ID 并回到牌桌';
        } else {
          status = '重连成功 ID=$playerId';
          notice = '已恢复同一用户 ID';
          listRooms();
        }
        break;
      case 'resume_fail':
        final m = _map(d);
        // 旧会话失效：改用当前新 ID 并保存
        _bindSession(playerId);
            inGame = false;
        room = null;
        notice = '${m['msg'] ?? '会话失效，已使用新 ID'}';
        status = '新 ID=$playerId（${m['msg'] ?? '旧会话失效'}）';
        listRooms();
        break;
      case 'profile':
        final m = _map(d);
        if (m['name'] != null) playerName = '${m['name']}';
        if (m['gold'] != null) gold = Tile.asInt(m['gold']);
        if (m['username'] != null) username = '${m['username']}';
        if (m['user_id'] != null) userId = Tile.asInt(m['user_id']);
        if (m['guest'] == true) {
          guestMode = true;
          loggedIn = false;
        } else if (userId > 0) {
          guestMode = false;
          loggedIn = true;
        }
        status = '$playerName · $gold币 · ID=$playerId';
        _saveSession();
        break;
      case 'pong':
        return;
      case 'tips':
        final m = _map(d);
        notice = '${m['msg'] ?? ''}';
        if (notice.isNotEmpty) status = notice;
        break;
      case 'player_left':
        final m = _map(d);
        final name = '${m['name'] ?? '有人'}';
        final reason = '${m['reason'] ?? ''}';
        final offline = m['offline'] == true;
        if (reason == 'disconnect' || offline) {
          notice = '$name 断线了，等待重连';
        } else {
          notice = '$name 离开了房间';
        }
        status = notice;
        discardLog.add(notice);
        if (discardLog.length > 16) {
          discardLog = discardLog.sublist(discardLog.length - 16);
        }
        break;
      case 'player_reconnected':
        final m = _map(d);
        final name = '${m['name'] ?? '有人'}';
        notice = '$name 已重新连接';
        status = notice;
        discardLog.add(notice);
        break;
      case 'room':
        room = RoomState.fromJson(_map(d));
        if (playerId.isNotEmpty) _bindSession(playerId);
        status = '房间 ${room?.id} · ID=$playerId';
        break;
      case 'room_list':
        roomList = [];
        if (d is List) {
          for (final e in d) {
            if (e is Map) {
              roomList.add(RoomInfo.fromJson(Map<String, dynamic>.from(e)));
            }
          }
        }
        break;
      case 'game_start':
        final m = _map(d);
        inGame = true;
        if (playerId.isNotEmpty) _bindSession(playerId);
        rule = '${m['rule'] ?? ''}';
        mySeat = Tile.asInt(m['seat']);
        hand = _tiles(m['hand']);
        hand.sort((a, b) => a.id.compareTo(b.id));
        inExchange = m['exchange'] == true;
        inDingQue = false;
        phase = inExchange ? 'exchange' : '';
        current = -1;
        discardLog = [];
        lastDiscardTile = null;
        lastDiscardSeat = -1;
        selectedIndices = [];
        showActions = false;
        wonSeats.clear();
        revealedHands = [];
        gameOver = false;
        myQue = -1;
        allQue = [];
        highlightIds.clear();
        melds = [];
        anKongOptions = [];
        jiaKongOptions = [];
        canAnOrJia = false;
        canMingKong = false;
        robKong = false;
        lastKongDraw = false;
        settleText = '';
        settleRows = [];
        settleFan = 0;
        settleFanNames = [];
        patternMul = 1;
        lastHuang = false;
        dealer = Tile.asInt(m['dealer']);
        sealedN = Tile.asInt(m['sealed']);
        final names = m['players'];
        playerNames = [];
        if (names is List) {
          playerNames = names.map((e) => '$e').toList();
        }
        _resetTableSeats();
        if (mySeat >= 0) {
          _ensureSeats(playerNames.length);
          seatHandCounts[mySeat] = hand.length;
        }
        status = inExchange ? '选 3 张同花色换牌' : '游戏开始（庄P$dealer）';
        break;
      case 'turn':
        final m = _map(d);
        current = Tile.asInt(m['current']);
        phase = '${m['phase'] ?? ''}';
        wall = Tile.asInt(m['wall']);
        if (current == mySeat && phase == 'discard') {
          status = myQue >= 0
              ? '轮到你出牌（定缺：${queName(myQue)}）'
              : '轮到你出牌';
        }
        break;
      case 'discarded':
        final m = _map(d);
        final seat = Tile.asInt(m['seat']);
        final tile = m['tile'] is Map
            ? Tile.fromJson(Map<String, dynamic>.from(m['tile'] as Map))
            : null;
        if (tile != null) {
          _ensureSeats(math.max(seat + 1, playerNames.length));
          if (seat >= 0 && seat < seatDiscards.length) {
            seatDiscards[seat] = [...seatDiscards[seat], tile];
          }
          lastDiscardTile = tile;
          lastDiscardSeat = seat;
          if (seat >= 0 && seat < seatHandCounts.length) {
            // after discard, hand is 13-ish; server doesn't send count
            if (seat == mySeat) {
              seatHandCounts[seat] = hand.length;
            } else if (seatHandCounts[seat] > 0) {
              seatHandCounts[seat] = seatHandCounts[seat] - 1;
            }
          }
          discardLog.add('P$seat 打 ${tile.label}');
          if (discardLog.length > 16) {
            discardLog = discardLog.sublist(discardLog.length - 16);
          }
        }
        if (seat == mySeat) highlightIds.clear();
        showActions = false;
        break;
      case 'draw':
        final m = _map(d);
        drawSerial++;
        hand = _tiles(m['hand']);
        hand.sort((a, b) => a.id.compareTo(b.id));
        if (m['melds'] is List) {
          melds = List<dynamic>.from(m['melds'] as List);
          if (mySeat >= 0) {
            _ensureSeats(mySeat + 1);
            seatMelds[mySeat] = List<dynamic>.from(melds);
          }
        }
        if (mySeat >= 0) {
          _ensureSeats(mySeat + 1);
          seatHandCounts[mySeat] = hand.length;
        }
        // current seat just drew
        if (current >= 0) {
          _ensureSeats(current + 1);
          if (current != mySeat) {
            seatHandCounts[current] = seatHandCounts[current] + 1;
          }
        }
        final t = m['tile'] is Map
            ? Tile.fromJson(Map<String, dynamic>.from(m['tile'] as Map))
            : null;
        _setHighlightOne(t);
        lastKongDraw = m['kong_draw'] == true;
        if (t != null) {
          status = lastKongDraw ? '杠后补牌 ${t.label}' : '摸到 ${t.label}';
        }
        break;
      case 'seat_draw':
        final m = _map(d);
        final seat = Tile.asInt(m['seat']);
        if (seat >= 0) {
          _ensureSeats(seat + 1);
          if (seat != mySeat) {
            seatHandCounts[seat] = seatHandCounts[seat] + 1;
          }
        }
        break;
      case 'hand':
        final m = _map(d);
        hand = _tiles(m['hand']);
        hand.sort((a, b) => a.id.compareTo(b.id));
        if (m['melds'] is List) {
          melds = List<dynamic>.from(m['melds'] as List);
          if (mySeat >= 0) {
            _ensureSeats(mySeat + 1);
            seatMelds[mySeat] = List<dynamic>.from(melds);
          }
        }
        if (mySeat >= 0) {
          _ensureSeats(mySeat + 1);
          seatHandCounts[mySeat] = hand.length;
        }
        break;
      case 'action_prompt':
        final m = _map(d);
        canPung = m['can_pung'] == true;
        canWin = m['can_win'] == true;
        actionSelf = m['self'] == true;
        canMingKong = m['can_kong'] == true && !(m['self'] == true);
        robKong = m['rob_kong'] == true;
        // self an/jia come via self_options, not here
        canAnOrJia = false;
        showActions = canPung || canWin || canMingKong;
        if (robKong && canWin) {
          status = '可以抢杠胡！';
        } else if (canWin) {
          status = actionSelf ? '可以自摸！' : '可以胡！';
        } else {
          status = '可以操作';
        }
        break;
      case 'exchange_ok':
        inExchange = false;
        selectedIndices = [];
        status = '已提交换牌，等待其他人...';
        break;
      case 'exchange_done':
        final m = _map(d);
        hand = _tiles(m['hand']);
        hand.sort((a, b) => a.id.compareTo(b.id));
        final received = _tiles(m['received']);
        _setHighlightFromTiles(received);
        inExchange = false;
        selectedIndices = [];
        if (m['need_dingque'] == true) {
          inDingQue = true;
          phase = 'dingque';
          status = '换牌完成，请定缺（缺一门）';
        } else {
          status = '换牌完成';
        }
        break;
      case 'dingque_ok':
        final m = _map(d);
        myQue = Tile.asInt(m['suit']);
        status = '已定缺：${queName(myQue)}，等待其他人...';
        break;
      case 'dingque_update':
        break;
      case 'game_ready':
        final m = _map(d);
        hand = _tiles(m['hand']);
        hand.sort((a, b) => a.id.compareTo(b.id));
        myQue = Tile.asInt(m['que']);
        allQue = [];
        final aq = m['all_que'];
        if (aq is List) {
          allQue = aq.map((e) => Tile.asInt(e)).toList();
        }
        inDingQue = false;
        phase = 'discard';
        // 川麻的庄家是在定缺结束后才确立的，这里补同步，否则「庄」标签标错座位。
        if (m['dealer'] != null) dealer = Tile.asInt(m['dealer']);
        final draw = m['draw'] is Map
            ? Tile.fromJson(Map<String, dynamic>.from(m['draw'] as Map))
            : null;
        _setHighlightOne(draw);
        status = '定缺完成（缺${queName(myQue)}），开始出牌';
        break;
      case 'pung':
        final m = _map(d);
        final seat = Tile.asInt(m['seat']);
        final from = Tile.asInt(m['from']);
        status = 'P$seat 碰了';
        showActions = false;
        highlightIds.clear();
        _ensureSeats((seat > from ? seat : from) + 1);
        if (m['melds'] is List) {
          seatMelds[seat] = List<dynamic>.from(m['melds'] as List);
          if (seat == mySeat) melds = seatMelds[seat];
        }
        // remove claimed discard
        if (from >= 0 && from < seatDiscards.length && seatDiscards[from].isNotEmpty) {
          seatDiscards[from] = seatDiscards[from].sublist(0, seatDiscards[from].length - 1);
        }
        if (seat >= 0 && seat < seatHandCounts.length) {
          // pung uses 2 from hand; display count ≈ remaining
          if (seat == mySeat) {
            seatHandCounts[seat] = hand.length;
          } else {
            seatHandCounts[seat] = (seatHandCounts[seat] - 2).clamp(0, 14);
          }
        }
        break;
      case 'kong':
        final mk = _map(d);
        final seat = Tile.asInt(mk['seat']);
        final from = Tile.asInt(mk['from']);
        final kind = '${mk['kind'] ?? ''}';
        final kindCn = kind == 'an'
            ? '暗杠'
            : kind == 'ming'
                ? '直杠'
                : kind == 'jia'
                    ? '补杠'
                    : kind;
        status = 'P$seat $kindCn';
        if (mk['robbable'] == true) status += '（可抢杠）';
        if (kind == 'an' && mk['show_tiles'] != null) {
          status += '（亮2张）';
        }
        showActions = false;
        _ensureSeats((seat > from ? seat : from) + 1);
        if (mk['melds'] is List) {
          seatMelds[seat] = List<dynamic>.from(mk['melds'] as List);
          if (seat == mySeat) melds = seatMelds[seat];
        }
        if (kind == 'ming' && from >= 0 && from < seatDiscards.length && seatDiscards[from].isNotEmpty) {
          seatDiscards[from] = seatDiscards[from].sublist(0, seatDiscards[from].length - 1);
        }
        if (seat >= 0 && seat < seatHandCounts.length) {
          if (seat == mySeat) {
            seatHandCounts[seat] = hand.length;
          } else if (kind == 'an') {
            seatHandCounts[seat] = (seatHandCounts[seat] - 4).clamp(0, 14);
          } else if (kind == 'ming') {
            seatHandCounts[seat] = (seatHandCounts[seat] - 3).clamp(0, 14);
          } else if (kind == 'jia') {
            seatHandCounts[seat] = (seatHandCounts[seat] - 1).clamp(0, 14);
          }
        }
        discardLog.add(status);
        break;
      case 'self_options':
        final so = _map(d);
        canWin = so['can_win'] == true;
        anKongOptions = _tiles(so['an_kong']);
        jiaKongOptions = _tiles(so['jia_kong']);
        canAnOrJia = anKongOptions.isNotEmpty || jiaKongOptions.isNotEmpty;
        canMingKong = false;
        robKong = false;
        if (so['melds'] is List) melds = List<dynamic>.from(so['melds'] as List);
        if (so['hand'] is List) {
          hand = _tiles(so['hand']);
          hand.sort((a, b) => a.id.compareTo(b.id));
        }
        actionSelf = true;
        showActions = canWin || canAnOrJia;
        if (canWin) {
          status = '可以自摸/杠';
        } else if (canAnOrJia) {
          status = '可以暗杠/补杠';
        }
        break;
      case 'won':
        final m = _map(d);
        final seat = Tile.asInt(m['seat']);
        final cont = m['continue'] == true;
        lastWinKind = '${m['win_kind'] ?? ''}';
        wonSeats.add(seat);
        final ws = m['won_seats'];
        if (ws is List) {
          wonSeats
            ..clear()
            ..addAll(ws.map((e) => Tile.asInt(e)));
        }
        final kindHint = lastWinKind == 'rob_jia'
            ? '抢杠胡'
            : lastWinKind == 'ming_flower'
                ? '点杠开花'
                : lastWinKind == 'self'
                    ? '自摸'
                    : '胡';
        if (cont) {
          inGame = true;
          canPung = false;
          canWin = false;
          canMingKong = false;
          canAnOrJia = false;
          robKong = false;
          actionSelf = false;
          // 已胡之后杠选项作废，不清会在血战继续时残留上一轮的按钮。
          anKongOptions = [];
          jiaKongOptions = [];
          highlightIds.clear();
          status = 'P$seat $kindHint！血战继续（已胡 ${wonSeats.length} 人）';
          notice = status;
        } else {
          inGame = false;
          status = 'P$seat $kindHint！';
        }
        showActions = false;
        discardLog.add('P$seat $kindHint');
        break;
      case 'game_over':
        inGame = false;
        inDingQue = false;
        inExchange = false;
        showActions = false;
        status = '对局结束';
        final m = _map(d);
        lastHuang = m['huang'] == true;
        if (m['dealer'] != null) dealer = Tile.asInt(m['dealer']);
        final detail = m['detail'];
        patternMul = 1;
        var fan = 0;
        var fanNames = <String>[];
        Tile? chickenTile;
        var chickens = <int>[];
        if (detail is Map) {
          patternMul = Tile.asInt(detail['pattern_mul']);
          if (patternMul <= 0) patternMul = 1;
          lastWinKind = '${detail['win_kind'] ?? lastWinKind}';
          fan = Tile.asInt(detail['fan']);
          final names = detail['names'];
          if (names is List) fanNames = names.map((e) => '$e').toList();
          final ct = detail['chicken_tile'];
          if (ct is Map) {
            chickenTile = Tile.fromJson(Map<String, dynamic>.from(ct));
          }
          final ck = detail['chickens'];
          if (ck is List) chickens = ck.map((e) => Tile.asInt(e)).toList();
        }
        final lines = <String>[];
        if (lastHuang) {
          lines.add('流局（黄牌）· 仅结算杠费 · 庄家连庄');
        } else {
          lines.add('胡牌结算');
          if (lastWinKind.isNotEmpty) lines.add('方式: $lastWinKind');
          if (fan > 0) {
            lines.add('番数: $fan 番${fanNames.isEmpty ? "" : "（${fanNames.join("、")}）"}');
          }
          if (patternMul > 1) {
            lines.add('牌型倍数: ×$patternMul');
          }
          if (chickenTile != null) {
            lines.add('翻鸡: ${chickenTile.label}  各家鸡数: ${chickens.join("/")}');
          }
        }
        settleRows = [];
        final result = m['result'];
        final revealLen = (playerNames.isNotEmpty)
            ? playerNames.length
            : (result is List ? result.length : 4);
        revealedHands = List.generate(revealLen, (_) => <Tile>[]);
        if (result is List) {
          for (final r in result) {
            if (r is Map) {
              final row = SettleRow.fromJson(Map<String, dynamic>.from(r));
              settleRows.add(row);
              // 用座位号判定「自己」：昵称可以重复、也能随时改，按名字匹配会串。
              if (row.seat == mySeat) gold = row.gold;
              final rh = _tiles(r['hand'])
                ..sort((a, b) => a.id.compareTo(b.id));
              if (row.seat >= 0 && row.seat < revealedHands.length) {
                revealedHands[row.seat] = rh;
              }
              final sign = row.delta >= 0 ? '+${row.delta}' : '${row.delta}';
              lines.add('${row.name} ${row.won ? "胡" : "未胡"}  '
                  '杠${row.kongDelta} 胡${row.winDelta} 合计$sign  金币${row.gold}');
            }
          }
        }
        settleRows.sort((a, b) => a.seat.compareTo(b.seat));
        settleFan = fan;
        settleFanNames = List<String>.from(fanNames);
        gameOver = true;
        if (offline && m['next_dealer'] != null) {
          offlineDealer = Tile.asInt(m['next_dealer']);
        }
        settleText = lines.join('\n');
        lastError = settleText;
        break;
      case 'error':
        final m = _map(d);
        lastError = '${m['msg'] ?? '错误'}';
        status = lastError;
        notice = lastError;
        break;
    }
    notifyListeners();
  }


  /// 只扩容、不截断，避免高座位玩家的弃牌/副露被清空。
  void _ensureSeats(int n) {
    if (n <= 0) n = 4;
    while (seatDiscards.length < n) {
      seatDiscards.add([]);
    }
    while (seatMelds.length < n) {
      seatMelds.add([]);
    }
    while (seatHandCounts.length < n) {
      seatHandCounts.add(13);
    }
  }

  void _resetTableSeats() {
    final n = playerNames.isEmpty ? 4 : playerNames.length;
    seatDiscards = List.generate(n, (_) => <Tile>[]);
    seatMelds = List.generate(n, (_) => <dynamic>[]);
    seatHandCounts = List.generate(n, (_) => 13);
  }

  List<Tile> discardsOf(int seat) {
    if (seat < 0 || seat >= seatDiscards.length) return const [];
    return seatDiscards[seat];
  }

  List<dynamic> meldsOf(int seat) {
    if (seat < 0 || seat >= seatMelds.length) return const [];
    return seatMelds[seat];
  }

  int handCountOf(int seat) {
    if (seat == mySeat) return hand.length;
    if (seat < 0 || seat >= seatHandCounts.length) {
      // default closed hand size before sync
      return 13;
    }
    final c = seatHandCounts[seat];
    return c > 0 ? c : 13;
  }


  void _ingestDiscardsMatrix(dynamic raw) {
    if (raw is! List) return;
    _ensureSeats(raw.length);
    for (var i = 0; i < raw.length; i++) {
      seatDiscards[i] = _tiles(raw[i]);
    }
  }

  void _ingestMeldsMatrix(dynamic raw) {
    if (raw is! List) return;
    _ensureSeats(raw.length);
    for (var i = 0; i < raw.length; i++) {
      final row = raw[i];
      seatMelds[i] = row is List ? List<dynamic>.from(row) : <dynamic>[];
    }
  }
  void register(String username, String password, {String nickname = ''}) {
    send('register', {
      'username': username.trim(),
      'password': password,
      'nickname': nickname.trim().isEmpty ? username.trim() : nickname.trim(),
    });
    status = '注册中...';
    notifyListeners();
  }

  void login(String username, String password) {
    send('login', {
      'username': username.trim(),
      'password': password,
    });
    status = '登录中...';
    notifyListeners();
  }

  void enterAsGuest([String? name]) {
    final n = (name ?? playerName).trim();
    playerName = n.isEmpty ? '游客' : n;
    guestMode = true;
    loggedIn = false;
    userId = 0;
    username = '';
    send('set_name', {'name': playerName});
    status = '游客：$playerName';
    listRooms();
    notifyListeners();
  }

  void listRooms() => send('list_rooms');
  void createRoom(String rule, {int bots = 0, int botLevel = 1}) =>
      send('create_room', {'rule': rule, 'bots': bots, 'bot_level': botLevel});
  void addBot([int level = 1]) => send('add_bot', {'level': level});
  void removeBot(String id) => send('remove_bot', {'id': id});
  void joinRoom(String id) => send('join_room', {'room_id': id.toUpperCase()});

  void leaveRoom() {
    send('leave_room');
    room = null;
    inGame = false;
    // 离开房间仍保留 sessionId，ID 不变
    notifyListeners();
  }

  void startGame() => send('start_game');

  void discard(Tile t) {
    // 误触保护：对局结束、换三张/定缺阶段点了手牌，或者根本不是自己回合，
    // 以前会照样把出牌请求发出去。这里拦下来，并给出提示说明为什么没反应。
    if (gameOver || !inGame) return;
    if (inExchange || inDingQue || phase == 'exchange' || phase == 'dingque') {
      _reject('请先完成换三张 / 定缺');
      return;
    }
    if (current != mySeat || phase == 'wait_action') {
      _reject('还没轮到你出牌');
      return;
    }
    send('discard', {'tile': t.toJson()});
    status = '出牌 ${t.label}';
    notifyListeners();
  }

  /// 无效操作：状态栏 + 浮动提示都给，牌桌上没有状态栏，只写 status 会看不见。
  void _reject(String msg) {
    status = msg;
    notice = msg;
    notifyListeners();
  }

  void chooseDingQue(int suit) {
    if (!inDingQue) return;
    send('dingque', {'suit': suit});
    status = '提交定缺...';
    notifyListeners();
  }

  void toggleSelectAt(int index) {
    if (!inExchange) return;
    if (index < 0 || index >= hand.length) return;
    if (selectedIndices.contains(index)) {
      selectedIndices.remove(index);
    } else {
      if (selectedIndices.length >= 3) return;
      final t = hand[index];
      if (selectedIndices.isNotEmpty &&
          hand[selectedIndices.first].suit != t.suit) {
        status = '换三张必须同花色';
        notifyListeners();
        return;
      }
      selectedIndices.add(index);
    }
    notifyListeners();
  }

  void confirmExchange() {
    if (selectedIndices.length != 3) return;
    for (final i in selectedIndices) {
      if (i < 0 || i >= hand.length) return;
    }
    send('exchange', {
      'tiles': selectedIndices.map((i) => hand[i].toJson()).toList(),
    });
    status = '提交换牌...';
    notifyListeners();
  }

  void anKong(Tile t) {
    send('kong', {'kind': 'an', 'tile': t.toJson()});
    showActions = false;
    canAnOrJia = false;
    anKongOptions = [];
    jiaKongOptions = [];
    notifyListeners();
  }

  void jiaKong(Tile t) {
    send('kong', {'kind': 'jia', 'tile': t.toJson()});
    showActions = false;
    canAnOrJia = false;
    anKongOptions = [];
    jiaKongOptions = [];
    notifyListeners();
  }

  void mingKong() {
    send('action', {'action': 'kong'});
    showActions = false;
    canMingKong = false;
    notifyListeners();
  }

  /// 自己回合的「过」：只关 UI，不必通知服务器
  void dismissActions() {
    showActions = false;
    canAnOrJia = false;
    canMingKong = false;
    anKongOptions = [];
    jiaKongOptions = [];
    canPung = false;
    canWin = false;
    robKong = false;
    notifyListeners();
  }

  void action(String a) {
    if (a == 'win' && actionSelf) {
      send('self_win');
    } else if (a == 'win' && robKong) {
      send('rob_kong', {'action': 'win'});
    } else {
      send('action', {'action': a});
    }
    showActions = false;
    canAnOrJia = false;
    canMingKong = false;
    anKongOptions = [];
    jiaKongOptions = [];
    canPung = false;
    canWin = false;
    robKong = false;
    notifyListeners();
  }

  /// 别人打出牌后的过
  void passAction() {
    if (actionSelf) {
      dismissActions();
      return;
    }
    action('pass');
  }

  bool isIndexSelected(int index) => selectedIndices.contains(index);
  int get selectedCount => selectedIndices.length;

  bool isHighlightedAt(int index) {
    if (index < 0 || index >= hand.length) return false;
    final id = hand[index].id;
    var need = highlightIds[id] ?? 0;
    if (need <= 0) return false;
    var seen = 0;
    for (var i = 0; i <= index; i++) {
      if (hand[i].id == id) {
        if (i == index) return seen < need;
        seen++;
      }
    }
    return false;
  }
}
