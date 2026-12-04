import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'engine/bot.dart';
import 'engine/tiles.dart';
import 'game_client.dart';
import 'models.dart';
import 'settings.dart';
import 'widgets/table_3d.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 允许横屏 + 竖屏
  SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF08120A),
  ));
  runApp(const MahjongApp());
}

class MahjongApp extends StatelessWidget {
  const MahjongApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF2E7D32),
      brightness: Brightness.dark,
    );
    return MaterialApp(
      title: '麻将',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF08120A),
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          elevation: 0,
          backgroundColor: Color(0xFF0D1F10),
          foregroundColor: Colors.white,
          titleTextStyle: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        cardTheme: CardThemeData(
          color: const Color(0xFF12241A),
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF102018),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.white24),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.white24),
          ),
        ),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final client = GameClient();
  final urlCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  final userCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  final roomCtrl = TextEditingController();
  bool _registerMode = false;
  int _offlineDiff = BotLevel.hard;
  String _onlineRule = MahjongRule.tuidaohu;
  int _onlineBots = 1;
  int _onlineBotLevel = BotLevel.normal;
  int _roomBotLevel = BotLevel.normal;
  bool _lastNotifiedMyTurn = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    nameCtrl.text = _randomGuestName();
    client.addListener(_onUpdate);
    _loadSaved();
  }

  /// 生成本地默认游客昵称（不落库，仅在无缓存名时使用）。
  String _randomGuestName() {
    final rand = DateTime.now().millisecondsSinceEpoch % 100000;
    return '玩家$rand';
  }

  /// 读取本机保存的服务器地址与昵称（首次为空）。
  Future<void> _loadSaved() async {
    final url = await AppSettings.serverUrl();
    final name = await AppSettings.playerName();
    if (!mounted) return;
    setState(() {
      if (url.isNotEmpty && urlCtrl.text.isEmpty) urlCtrl.text = url;
      if (name.isNotEmpty) nameCtrl.text = name;
    });
  }

  void _connect() {
    AppSettings.setServerUrl(urlCtrl.text);
    AppSettings.setPlayerName(nameCtrl.text);
    client.connect(urlCtrl.text, nameCtrl.text);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 回前台续连；切后台不主动断开，尽量保活
    if (state == AppLifecycleState.resumed) {
      client.onAppResumed();
    }
  }

  void _onUpdate() {
    if (!mounted) return;
    // 回合提示：轮到我且刚切换到我时，给出轻触觉 + 提示音，避免错过操作。
    final myTurnNow =
        client.inGame && !client.gameOver &&
        client.current == client.mySeat && client.phase == 'discard';
    if (myTurnNow && !_lastNotifiedMyTurn) {
      _lastNotifiedMyTurn = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        HapticFeedback.lightImpact();
        SystemSound.play(SystemSoundType.click);
      });
    } else if (!myTurnNow) {
      _lastNotifiedMyTurn = false;
    }
    setState(() {});
    if (client.notice.isNotEmpty) {
      final n = client.notice;
      client.notice = '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(n),
              duration: const Duration(seconds: 2),
              // 浮动显示并抬高，避免盖住底部的操作栏（碰/杠/胡/过）。
              behavior: SnackBarBehavior.floating,
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 88),
            ),
          );
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    client.removeListener(_onUpdate);
    client.disconnect();
    // dispose 会取消心跳/定时器/流订阅并关闭 socket，避免资源泄漏
    client.dispose();
    urlCtrl.dispose();
    nameCtrl.dispose();
    userCtrl.dispose();
    passCtrl.dispose();
    roomCtrl.dispose();
    super.dispose();
  }

  bool get _landscape {
    final s = MediaQuery.sizeOf(context);
    return s.width > s.height;
  }

  /// 顶栏标题。
  /// 旧实现写死 `loggedIn ? username : ...`，而单机模式 loggedIn=true、username=''，
  /// 标题会渲染成「 · 10000币 · OFFLINE」；这里统一取「谁 · 多少币 · 身份」。
  String get _titleText {
    if (!client.connected) {
      return _landscape ? '麻将' : '麻将 · 推倒胡/川麻/捉鸡/广东';
    }
    final who = client.username.isNotEmpty
        ? client.username
        : (client.playerName.trim().isEmpty ? '游客' : client.playerName);
    final parts = <String>[who, '${client.gold}币'];
    if (client.isOffline) {
      parts.add('单机');
    } else if (client.playerId.isNotEmpty) {
      parts.add(client.playerId);
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _titleText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (client.connected)
            IconButton(
              tooltip: '断开',
              onPressed: () => client.disconnect().then((_) => setState(() {})),
              icon: const Icon(Icons.link_off),
            ),
        ],
      ),
      body: SafeArea(
        child: !client.connected
            ? Padding(
                padding: EdgeInsets.all(_landscape ? 8 : 12),
                child: _connectPage(),
              )
            : client.isOffline
                ? (client.inGame || client.gameOver
                    ? _gameTable()
                    : _offlineEnd())
                : (client.inGame || client.gameOver)
                    ? _gameTable()
                    : Padding(
                        padding: EdgeInsets.all(_landscape ? 8 : 12),
                        child: client.room != null
                            ? _room()
                            : (client.loggedIn || client.status.startsWith('游客')
                                ? _lobby()
                                : _authPage()),
                      ),
      ),
    );
  }

  Widget _logo() {
    return Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF43A047), Color(0xFF1B5E20)],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.green.withValues(alpha: 0.35),
            blurRadius: 18,
            spreadRadius: 1,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: const Text(
        '麻',
        style: TextStyle(
          fontSize: 40,
          fontWeight: FontWeight.w900,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _sectionCard({required Widget child}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    );
  }

  Widget _connectPage() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            Center(child: _logo()),
            const SizedBox(height: 12),
            Text(
              '麻将',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .headlineMedium
                  ?.copyWith(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            const Text(
              '推倒胡 · 川麻 · 贵阳捉鸡 · 广东大和',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white60, fontSize: 13),
            ),
            const SizedBox(height: 20),
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.wifi, color: Color(0xFF66BB6A), size: 20),
                      const SizedBox(width: 8),
                      Text('连接服务器',
                          style: Theme.of(context).textTheme.titleMedium),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'WebSocket 地址',
                      hintText: 'ws://服务器地址:8081/ws',
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 昵称以前只藏在「游客进入」里，联机和单机都改不了名字；
                  // 提到这里后两种模式共用同一个名字。
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: '昵称',
                      hintText: '牌桌上显示的名字，可留空',
                    ),
                    onChanged: (v) => AppSettings.setPlayerName(v),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _connect,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Text('连接', style: TextStyle(fontSize: 17)),
                    ),
                  ),
                  if (client.status.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(client.status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.amber, fontSize: 13)),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.smart_toy_outlined,
                          color: Color(0xFF66BB6A), size: 20),
                      const SizedBox(width: 8),
                      Text('离线人机（无需联网）',
                          style: Theme.of(context).textTheme.titleMedium),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('机器人难度', style: TextStyle(fontSize: 13)),
                  const SizedBox(height: 8),
                  Center(
                    child: SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: BotLevel.easy, label: Text('简单')),
                        ButtonSegment(value: BotLevel.normal, label: Text('普通')),
                        ButtonSegment(value: BotLevel.hard, label: Text('困难')),
                      ],
                      selected: {_offlineDiff},
                      onSelectionChanged: (s) =>
                          setState(() => _offlineDiff = s.first),
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final r in const [
                    MahjongRule.tuidaohu,
                    MahjongRule.sichuan,
                    MahjongRule.guiyang,
                    MahjongRule.guangdong,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () {
                          final n = nameCtrl.text.trim();
                          AppSettings.setPlayerName(n);
                          client.startOffline(
                            r,
                            difficulty: _offlineDiff,
                            name: n,
                          );
                        },
                        child: Text(
                          '单机 · ${MahjongRule.displayName(r)}',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  const Text(
                    '1 名玩家 + 3 名机器人，本地引擎运行，可离线游玩。',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.white54),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _offlineEnd() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('本局结束 · ${MahjongRule.displayName(client.rule)}',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            if (client.lastError.isNotEmpty)
              Expanded(
                child: SingleChildScrollView(
                  child: Text(client.lastError, textAlign: TextAlign.center),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => client.restartOffline(),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                child: Text('再来一局', style: TextStyle(fontSize: 18)),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => client.stopOffline(),
              child: const Text('返回主界面'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _authPage() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(_registerMode ? '注册账号' : '登录',
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(client.status, textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.amber)),
            const SizedBox(height: 16),
            TextField(
              controller: userCtrl,
              decoration: const InputDecoration(
                labelText: '用户名',
                hintText: '3-24位字母数字_',
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '密码',
                hintText: '至少4位',
                border: OutlineInputBorder(),
              ),
            ),
            if (_registerMode) ...[
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '昵称（可选）',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                if (_registerMode) {
                  client.register(userCtrl.text, passCtrl.text,
                      nickname: nameCtrl.text);
                } else {
                  client.login(userCtrl.text, passCtrl.text);
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(_registerMode ? '注册并登录' : '登录',
                    style: const TextStyle(fontSize: 18)),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => setState(() => _registerMode = !_registerMode),
              child: Text(_registerMode ? '已有账号？去登录' : '没有账号？注册'),
            ),
            const Divider(height: 32),
            const Text(
              '以游客身份进入（金币不持久，昵称沿用上面填写的名字）',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () {
                final n = nameCtrl.text.trim();
                AppSettings.setPlayerName(n);
                client.enterAsGuest(n);
              },
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('游客进入'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lobby() {
    final list = Expanded(
      child: client.roomList.isEmpty
          ? const Center(child: Text('暂无房间'))
          : ListView.builder(
              itemCount: client.roomList.length,
              itemBuilder: (_, i) {
                final r = client.roomList[i];
                return Card(
                  child: ListTile(
                    dense: _landscape,
                    title: Text(
                        '[${r.id}] ${MahjongRule.displayName(r.rule)}'),
                    subtitle:
                        Text('${r.count}/4 ${r.inGame ? "对局中" : "等待"}'),
                    trailing: r.inGame || r.count >= 4
                        ? null
                        : FilledButton(
                            onPressed: () => client.joinRoom(r.id),
                            child: const Text('加入'),
                          ),
                  ),
                );
              },
            ),
    );

    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(client.status, style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(onPressed: client.listRooms, child: const Text('刷新房间')),
          ],
        ),
        const SizedBox(height: 10),
        const Text('在线创建房间',
            style: TextStyle(fontSize: 13, color: Colors.white70)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in const [
              MahjongRule.tuidaohu,
              MahjongRule.sichuan,
              MahjongRule.guiyang,
              MahjongRule.guangdong,
            ])
              ChoiceChip(
                label: Text(MahjongRule.shortName(r)),
                selected: _onlineRule == r,
                onSelected: (_) => setState(() => _onlineRule = r),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            const Text('机器人', style: TextStyle(fontSize: 13)),
            DropdownButton<int>(
              value: _onlineBots,
              isDense: true,
              items: const [
                DropdownMenuItem(value: 0, child: Text('0')),
                DropdownMenuItem(value: 1, child: Text('1')),
                DropdownMenuItem(value: 2, child: Text('2')),
                DropdownMenuItem(value: 3, child: Text('3')),
              ],
              onChanged: (v) => setState(() => _onlineBots = v ?? 0),
            ),
            const Text('难度', style: TextStyle(fontSize: 13)),
            DropdownButton<int>(
              value: _onlineBotLevel,
              isDense: true,
              items: const [
                DropdownMenuItem(value: BotLevel.easy, child: Text('简单')),
                DropdownMenuItem(value: BotLevel.normal, child: Text('普通')),
                DropdownMenuItem(value: BotLevel.hard, child: Text('困难')),
              ],
              onChanged: (v) =>
                  setState(() => _onlineBotLevel = v ?? BotLevel.normal),
            ),
            FilledButton.tonal(
              onPressed: () => client.createRoom(
                _onlineRule,
                bots: _onlineBots,
                botLevel: _onlineBotLevel,
              ),
              child: Text('创建${MahjongRule.displayName(_onlineRule)}'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: roomCtrl,
                decoration: const InputDecoration(
                  labelText: '房间号',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                textCapitalization: TextCapitalization.characters,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () => client.joinRoom(roomCtrl.text),
              child: const Text('加入'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text('房间列表',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      ],
    );

    if (_landscape) {
      return Row(
        children: [
          SizedBox(width: 320, child: controls),
          const SizedBox(width: 12),
          list,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [controls, Expanded(child: list)],
    );
  }

  Widget _room() {
    final r = client.room!;
    final isOwner = r.owner == client.playerId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('房间 ${r.id} · ${MahjongRule.displayName(r.rule)}',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Text(client.status),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            children: r.players.map((p) {
              final mark = p.id == r.owner ? ' (房主)' : '';
              final trailing = (isOwner && !r.inGame && p.isBot)
                  ? IconButton(
                      tooltip: '移除机器人',
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent),
                      onPressed: () => client.removeBot(p.id),
                    )
                  : null;
              return ListTile(
                leading: Icon(
                  p.isBot ? Icons.smart_toy_outlined : Icons.person,
                  color: p.isBot ? const Color(0xFF66BB6A) : null,
                ),
                title: Text('${p.name}$mark'),
                subtitle: p.isBot
                    ? Text('机器人 · ${p.levelName}')
                    : Text(p.online ? '在线' : '离线'),
                trailing: trailing,
              );
            }).toList(),
          ),
        ),
        if (isOwner && !r.inGame) ...[
          Row(
            children: [
              const Text('机器人难度', style: TextStyle(fontSize: 13)),
              const SizedBox(width: 8),
              DropdownButton<int>(
                value: _roomBotLevel,
                isDense: true,
                items: const [
                  DropdownMenuItem(value: BotLevel.easy, child: Text('简单')),
                  DropdownMenuItem(value: BotLevel.normal, child: Text('普通')),
                  DropdownMenuItem(value: BotLevel.hard, child: Text('困难')),
                ],
                onChanged: (v) =>
                    setState(() => _roomBotLevel = v ?? BotLevel.normal),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: r.players.length >= 4
                      ? null
                      : () => client.addBot(_roomBotLevel),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(r.players.length >= 4 ? '房间已满' : '添加机器人'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: r.players.length >= 2 ? client.startGame : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                '开始游戏（${r.players.length}/4）',
                style: const TextStyle(fontSize: 18),
              ),
            ),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              r.inGame ? '对局进行中' : '等待房主开始游戏',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54),
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () {
            client.leaveRoom();
            client.listRooms();
          },
          child: const Text('离开房间'),
        ),
      ],
    );
  }

  Widget _gameTable() {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Table3D(
            client: client,
            onHandTap: (tile, index) {
              if (client.gameOver) return;
              if (client.inExchange) {
                client.toggleSelectAt(index);
              } else {
                // 定缺阶段 / 非自己回合的误触，由 GameClient.discard 内部拦截并提示。
                client.discard(tile);
              }
            },
          ),
        ),
        if (client.inDingQue) _dingQueBar(),
        if (client.inExchange) _exchangeBar(),
        if (client.showActions && !client.gameOver) _actionBar(),
      ],
    );
    if (!client.gameOver) return content;
    return Stack(
      children: [
        content,
        Positioned.fill(child: _resultOverlay()),
      ],
    );
  }

  /// 本局是否真有人胡。
  /// 川麻血战会出现「已经有人胡过 + 最后牌墙摸空」同时成立的情况，
  /// 这时标题不该写「流局结算」——分是照算的。
  bool get _someoneWon => client.settleRows.any((r) => r.won);

  /// 结算面板：牌桌仍显示（各家手牌已亮出），上方覆盖成绩。
  ///
  /// 成绩用表格渲染。旧版是把服务端拼好的多行文本整段贴出来，
  /// 数字对不齐，四家输赢要逐行去读。
  Widget _resultOverlay() {
    final rows = client.settleRows;
    final fallback = client.settleText.isEmpty ? '对局结束' : client.settleText;
    final chips = _resultChips();
    return Container(
      color: Colors.black.withValues(alpha: 0.66),
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 580),
        child: Card(
          color: const Color(0xFF16261A),
          elevation: 12,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFF2E7D32), width: 1.5),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  client.lastHuang && !_someoneWon
                      ? '流局结算'
                      : (_someoneWon ? '胡牌结算' : '本局结算'),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: Colors.amber,
                  ),
                ),
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: chips,
                  ),
                ],
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: rows.isEmpty
                        ? Text(
                            fallback,
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.6,
                              color: Colors.white,
                            ),
                          )
                        : _settleTable(rows),
                  ),
                ),
                const SizedBox(height: 14),
                if (client.isOffline)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 36, vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => client.restartOffline(),
                    child: const Text(
                      '再来一局',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  )
                else
                  FilledButton(
                    onPressed: () => client.dismissGameOver(),
                    child: const Text('继续'),
                  ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () {
                    if (client.isOffline) {
                      client.stopOffline();
                    } else {
                      client.dismissGameOver();
                    }
                  },
                  child: Text(client.isOffline ? '返回主界面' : '返回大厅'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _winKindName(String k) {
    switch (k) {
      case 'self':
        return '自摸';
      case 'ron':
        return '点炮';
      case 'rob_jia':
        return '抢杠胡';
      case 'ming_flower':
        return '点杠开花';
      default:
        return k;
    }
  }

  static String _signed(int v) => v > 0 ? '+$v' : '$v';

  /// 结算摘要：方式 / 番数（番型）/ 牌型倍数。
  List<Widget> _resultChips() {
    if (!_someoneWon) return const [];
    final chips = <Widget>[];
    if (client.lastWinKind.isNotEmpty) {
      chips.add(_resultChip(
        '方式 ${_winKindName(client.lastWinKind)}',
        const Color(0xFF37474F),
      ));
    }
    if (client.settleFan > 0) {
      final names = client.settleFanNames;
      chips.add(_resultChip(
        '番数 ${client.settleFan}${names.isEmpty ? "" : "（${names.join("、")}）"}',
        const Color(0xFF6A1B9A),
      ));
    }
    if (client.patternMul > 1) {
      chips.add(_resultChip(
        '牌型倍数 ×${client.patternMul}',
        const Color(0xFF00838F),
      ));
    }
    return chips;
  }

  Widget _resultChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _headCell(String text, TextAlign align) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
      child: Text(
        text,
        textAlign: align,
        style: const TextStyle(
          fontSize: 12,
          color: Colors.white54,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _numCell(String text, {Color color = Colors.white}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
      child: Text(
        text,
        textAlign: TextAlign.right,
        style: TextStyle(
          fontSize: 13,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// 四家成绩表：玩家 / 结果 / 杠 / 胡 / 合计 / 金币，自己那行高亮。
  Widget _settleTable(List<SettleRow> rows) {
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2.4),
        1: FlexColumnWidth(1.0),
        2: FlexColumnWidth(1.0),
        3: FlexColumnWidth(1.0),
        4: FlexColumnWidth(1.5),
        5: FlexColumnWidth(1.6),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(children: [
          _headCell('玩家', TextAlign.left),
          _headCell('结果', TextAlign.center),
          _headCell('杠', TextAlign.right),
          _headCell('胡', TextAlign.right),
          _headCell('合计', TextAlign.right),
          _headCell('金币', TextAlign.right),
        ]),
        for (final r in rows)
          TableRow(
            decoration: r.seat == client.mySeat
                ? BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(6),
                  )
                : null,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        r.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: r.seat == client.mySeat
                              ? Colors.amber
                              : Colors.white,
                        ),
                      ),
                    ),
                    if (r.seat == client.mySeat)
                      const Text(
                        ' 我',
                        style: TextStyle(fontSize: 10, color: Colors.amber),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                child: Text(
                  r.won ? '胡' : '—',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: r.won ? const Color(0xFF66BB6A) : Colors.white38,
                  ),
                ),
              ),
              _numCell(_signed(r.kongDelta),
                  color: r.kongDelta == 0 ? Colors.white54 : Colors.white),
              _numCell(_signed(r.winDelta),
                  color: r.winDelta == 0 ? Colors.white54 : Colors.white),
              _numCell(
                _signed(r.delta),
                color: r.isGain
                    ? const Color(0xFF81C784)
                    : (r.isLoss ? const Color(0xFFE57373) : Colors.white54),
              ),
              _numCell('${r.gold}', color: Colors.white70),
            ],
          ),
      ],
    );
  }

  Widget _exchangeBar() {
    return Container(
      width: double.infinity,
      color: Colors.black.withValues(alpha: 0.72),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      child: Column(
        children: [
          Text(
            '换三张：选择 3 张同花色的牌交换（已选 ${client.selectedCount}/3）',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Colors.amber,
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              padding:
                  const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed:
                client.selectedCount == 3 ? client.confirmExchange : null,
            child: const Text(
              '确认换三张',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }


  Widget _dingQueBar() {
    final done = client.myQue >= 0;
    Widget btn(String label, int suit) {
      final chosen = client.myQue == suit;
      final color = Table3D.queColor(suit);
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  chosen ? color : color.withValues(alpha: done ? 0.3 : 0.85),
              padding: const EdgeInsets.symmetric(vertical: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: done ? null : () => client.chooseDingQue(suit),
            child: Text(
              '缺$label',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      color: Colors.black.withValues(alpha: 0.72),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      child: Column(
        children: [
          Text(
            done ? '已定缺 ${GameClient.queName(client.myQue)}，等待其他玩家…' : '请选择定缺花色（选一门不要的牌）',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Colors.amber,
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [btn('万', 0), btn('筒', 1), btn('条', 2)]),
        ],
      ),
    );
  }


  Widget _actionBar() {
    Widget big(String label, Color color, VoidCallback onTap) {
      return FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: onTap,
        child: Text(
          label,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
      );
    }

    return Container(
      width: double.infinity,
      color: Colors.black.withValues(alpha: 0.72),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      child: Center(
        child: Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            if (client.canPung && !client.actionSelf)
              big('碰', const Color(0xFF2E7D32), () => client.action('pung')),
            if (client.canMingKong && !client.actionSelf)
              big('直杠', const Color(0xFFEF6C00), client.mingKong),
            if (client.actionSelf && client.anKongOptions.isNotEmpty)
              big('暗杠${client.anKongOptions.first.label}',
                  const Color(0xFF6A1B9A),
                  () => _confirmAnKong(client.anKongOptions.first)),
            if (client.actionSelf && client.jiaKongOptions.isNotEmpty)
              big('补杠${client.jiaKongOptions.first.label}',
                  const Color(0xFF00838F),
                  () => client.jiaKong(client.jiaKongOptions.first)),
            if (client.canWin)
              big(
                client.robKong
                    ? '抢杠胡'
                    : (client.actionSelf ? '自摸' : '胡'),
                const Color(0xFFC62828),
                () => client.action('win'),
              ),
            // 「过」故意做成描边次要按钮：它和碰/杠/胡并排且同样是实心大按钮时，
            // 很容易误点（点掉一次胡牌机会是不可逆的）。
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white70,
                side: const BorderSide(color: Colors.white30),
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                if (client.actionSelf) {
                  client.dismissActions();
                } else {
                  client.passAction();
                }
              },
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.close, size: 18),
                  SizedBox(width: 4),
                  Text(
                    '过',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmAnKong(Tile t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('暗杠确认'),
        content: Text('确认暗杠 ${t.label}？\n对外亮出 2 张，另外 2 张隐藏。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认暗杠')),
        ],
      ),
    );
    if (ok == true) {
      client.anKong(t);
    }
  }
}