import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/tiles.dart';
import '../game_client.dart';
import '../models.dart';
import 'mahjong_tile.dart';
import 'palette.dart';

/// 牌桌：自己在下方，对家在上，左右为上下家。
/// v2 重点：全场副露（碰/杠/吃）可见、定缺标注、回合高亮。
class Table3D extends StatelessWidget {
  final GameClient client;
  final void Function(Tile tile, int index)? onHandTap;

  const Table3D({super.key, required this.client, this.onHandTap});

  int get _n {
    final n = client.playerNames.length;
    if (n >= 2) return n;
    return 4;
  }

  int seatOfRel(int rel) {
    if (client.mySeat < 0) return rel % _n;
    return (client.mySeat + rel) % _n;
  }

  int relOf(int seat) {
    if (client.mySeat < 0) return seat % _n;
    return (seat - client.mySeat + _n * 4) % _n;
  }

  static Color queColor(int suit) {
    switch (suit) {
      case 0:
        return const Color(0xFFE53935); // 万
      case 1:
        return const Color(0xFF1E88E5); // 筒
      case 2:
        return const Color(0xFF43A047); // 条
      default:
        return Colors.blueGrey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final isLandscape = box.maxWidth > box.maxHeight;
      final compact = isLandscape || box.maxHeight < 620;
      // 自己区域高度预算：据其推导手牌尺寸，保证牌桌不被挤压、页面不溢出。
      final selfBudget = math.min(
        box.maxHeight * (isLandscape ? 0.34 : 0.30),
        isLandscape ? 150.0 : 240.0,
      );
      final tw = _selfTileSize(box.maxWidth, selfBudget);
      return ColoredBox(
        color: TablePalette.feltDeep,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                  8, compact ? 4 : 6, 8, compact ? 2 : 4),
              child: _hud(compact: compact),
            ),
            // 牌桌在剩余空间内取最大正方形，任何屏幕都不会溢出。
            Expanded(
              child: LayoutBuilder(builder: (ctx, c) {
                final side = math.min(c.maxWidth, c.maxHeight);
                return Center(
                  child: SizedBox(
                    width: side,
                    height: side,
                    child: _squareTable(side),
                  ),
                );
              }),
            ),
            _selfArea(box.maxWidth, tileW: tw, compact: compact),
          ],
        ),
      );
    });
  }

  /// 手牌尺寸：宽度上限 + 自己区域高度预算共同决定。
  double _selfTileSize(double maxW, double budget) {
    final byWidth = (maxW / 14).clamp(26.0, 58.0);
    final byHeight = (budget - 44) / 2.6;
    return math.max(20.0, math.min(byWidth, byHeight)).clamp(20.0, 58.0);
  }

  // ---------------------------------------------------------------------------
  // HUD
  // ---------------------------------------------------------------------------

  Widget _hud({bool compact = false}) {
    final myTurn = client.current == client.mySeat && client.phase == 'discard';
    final turnName = (client.current >= 0 &&
            client.current < client.playerNames.length)
        ? client.playerNames[client.current]
        : '--';
    final gap = compact ? 5.0 : 8.0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 12, vertical: compact ? 5 : 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          _pill(
            client.rule.isEmpty ? '麻将' : MahjongRule.shortName(client.rule),
            color: TablePalette.primaryGreen,
            compact: compact,
          ),
          SizedBox(width: gap),
          _pill('余牌 $wallLabel', color: const Color(0xFF37474F), compact: compact),
          if (client.sealedN > 0) ...[
            SizedBox(width: gap),
            _pill('封 ${client.sealedN}',
                color: const Color(0xFF5D4037), compact: compact),
          ],
          const Spacer(),
          if (myTurn)
            _pill('● 轮到你出牌',
                color: TablePalette.turn, compact: compact, dark: true)
          else
            Text(
              '轮到 $turnName',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white70,
                fontSize: compact ? 12 : 13,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }

  String get wallLabel => '${client.wall}';

  Widget _pill(String text,
      {required Color color, bool compact = false, bool dark = false}) {
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10, vertical: compact ? 3 : 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: dark ? Colors.black87 : Colors.white,
          fontSize: compact ? 11 : 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 方桌
  // ---------------------------------------------------------------------------

  Widget _squareTable(double side) {
    final pad = side * 0.035;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(side * 0.07),
        border: Border.all(color: const Color(0xFF2B1A10), width: side * 0.014),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(side * 0.055),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _FeltPainter()),
            // 顶：对家
            Positioned(
              top: pad,
              left: pad,
              right: pad,
              child: _remoteSeat(seatOfRel(2), Axis.horizontal,
                  tile: side * 0.058, side: side),
            ),
            // 左：上家
            Positioned(
              left: pad * 0.4,
              top: side * 0.15,
              bottom: side * 0.15,
              width: side * 0.18,
              child: _remoteSeat(seatOfRel(3), Axis.vertical,
                  tile: side * 0.058, side: side),
            ),
            // 右：下家
            Positioned(
              right: pad * 0.4,
              top: side * 0.15,
              bottom: side * 0.15,
              width: side * 0.18,
              child: _remoteSeat(seatOfRel(1), Axis.vertical,
                  tile: side * 0.058, side: side),
            ),
            // 中央弃牌 + 信息
            Positioned(
              left: side * 0.185,
              right: side * 0.185,
              top: side * 0.17,
              bottom: side * 0.17,
              child: _center(side),
            ),
            // 底：自己名字（手牌在方桌外）
            Positioned(
              bottom: pad,
              left: pad,
              right: pad,
              child: Center(child: _nameChip(seatOfRel(0), side)),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 座位名牌 + 定缺
  // ---------------------------------------------------------------------------

  Widget _nameChip(int seat, double side) {
    if (seat < 0 || seat >= client.playerNames.length) {
      return const SizedBox.shrink();
    }
    final name = client.playerNames[seat];
    final turn = client.current == seat && client.phase == 'discard';
    final dealer = client.dealer == seat;
    final won = client.wonSeats.contains(seat);
    final isMe = seat == client.mySeat;
    final que = (seat < client.allQue.length) ? client.allQue[seat] : -1;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        gradient: turn
            ? const LinearGradient(
                colors: [Color(0xFFFFD54F), Color(0xFFFFA000)])
            : null,
        color: turn ? null : Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: turn ? Colors.white : Colors.white24,
          width: turn ? 2.5 : 1,
        ),
        boxShadow: turn
            ? [
                BoxShadow(
                  color: Colors.amber.withValues(alpha: 0.8),
                  blurRadius: 14,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        runSpacing: 3,
        children: [
          if (dealer) _tag('庄', const Color(0xFFD32F2F)),
          if (won) _tag('胡', TablePalette.turn),
          if (isMe) _tag('我', TablePalette.leaderBlue),
          Text(
            name,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: turn ? Colors.black : Colors.white,
            ),
          ),
          if (ruleIsSichuan && que >= 0) _queTag(que),
        ],
      ),
    );
  }

  bool get ruleIsSichuan => client.rule == MahjongRule.sichuan;

  Widget _tag(String text, Color color) {
    return Container(
      margin: const EdgeInsets.only(right: 3),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _queTag(int suit) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: queColor(suit),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white, width: 1),
      ),
      child: Text(
        '缺${GameClient.queName(suit)}',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 远程座位
  // ---------------------------------------------------------------------------

  int _handCount(int seat) {
    if (seat == client.mySeat) return client.hand.length;
    final c = client.handCountOf(seat);
    return c <= 0 ? 13 : c;
  }

  Widget _remoteSeat(int seat, Axis axis,
      {required double tile, required double side}) {
    final count = _handCount(seat).clamp(0, 14);
    final melds = client.meldsOf(seat);
    final revealed = (seat < client.revealedHands.length)
        ? client.revealedHands[seat]
        : const <Tile>[];
    final showFace = client.revealAll && revealed.isNotEmpty;

    // 顶部横排最多 14 张，按可用宽度自适应，避免横向溢出。
    double useTile = tile;
    if (axis == Axis.horizontal) {
      final fit = ((side * 0.90 / 14) - 2) / 1.12;
      useTile = math.min(tile, fit).clamp(7.0, tile);
    }

    final backs = <Widget>[
      if (showFace)
        for (final t in revealed)
          Padding(
            padding: EdgeInsets.all(axis == Axis.horizontal ? 1.0 : 0.5),
            child: MahjongTile(
              tile: t,
              width: useTile,
              height: useTile * 1.35,
              small: true,
            ),
          )
      else
        for (var i = 0; i < count; i++)
          Padding(
            padding: EdgeInsets.all(axis == Axis.horizontal ? 1.0 : 0.5),
            child: MahjongTile(
              faceDown: true,
              width: useTile,
              height: useTile * 1.35,
              small: true,
            ),
          ),
    ];

    final header = _nameChip(seat, side);
    // 侧边副露 4 张需塞进 0.18*side 的窄条内，尺寸按可用宽度反推。
    final sideMeldW = ((side * 0.18 - 16) / 4).clamp(5.0, 22.0);
    final meldW = axis == Axis.horizontal ? useTile * 0.95 : sideMeldW;
    final meldH = axis == Axis.horizontal ? useTile * 1.2 : sideMeldW * 1.35;

    if (axis == Axis.horizontal) {
      return SingleChildScrollView(
        child: RepaintBoundary(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              header,
              const SizedBox(height: 4),
              if (melds.isNotEmpty) ...[
                _meldWrap(seat, meldW, meldH),
                const SizedBox(height: 4),
              ],
              Row(mainAxisSize: MainAxisSize.min, children: backs),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      child: RepaintBoundary(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            header,
            const SizedBox(height: 4),
            if (melds.isNotEmpty) ...[
              _meldWrap(seat, meldW, meldH),
              const SizedBox(height: 4),
            ],
            Column(mainAxisSize: MainAxisSize.min, children: backs),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 副露（碰/杠/吃）渲染
  // ---------------------------------------------------------------------------

  static ({String label, Color color}) meldStyle(int type) {
    switch (type) {
      case 0:
        return (label: '碰', color: TablePalette.primaryGreen);
      case 1:
        return (label: '暗杠', color: const Color(0xFF6A1B9A));
      case 2:
        return (label: '明杠', color: const Color(0xFFEF6C00));
      case 3:
        return (label: '补杠', color: const Color(0xFF00838F));
      case 4:
        return (label: '吃', color: TablePalette.leaderBlue);
      default:
        return (label: '副露', color: Colors.blueGrey);
    }
  }

  Widget _meldTile(MahjongTile tile, Color badgeColor) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(color: badgeColor.withValues(alpha: 0.9), blurRadius: 6),
        ],
      ),
      child: tile,
    );
  }

  Widget _meld(dynamic m, int seat, double w, double h) {
    if (m is! Map) return const SizedBox.shrink();
    final type = Tile.asInt(m['type']);
    final style = meldStyle(type);
    final tiles = <Tile>[];
    final raw = m['tiles'];
    if (raw is List) {
      for (final t in raw) {
        if (t is Map) tiles.add(Tile.fromJson(Map<String, dynamic>.from(t)));
      }
    }
    final isMine = seat == client.mySeat;
    // 暗杠：对家只看到 2 张，这里补成 4 张并盖住，避免暴露牌面。
    final showList = (type == 1 && !isMine)
        ? List.generate(4, (i) => tiles.isEmpty ? null : tiles[i % tiles.length])
        : tiles;

    return Container(
      margin: const EdgeInsets.only(right: 6, bottom: 4),
      padding: const EdgeInsets.fromLTRB(3, 14, 3, 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: style.color, width: 1.2),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final t in showList)
                _meldTile(
                  MahjongTile(
                    tile: t,
                    faceDown: (type == 1 && !isMine) || t == null,
                    width: w,
                    height: h,
                    small: true,
                  ),
                  style.color,
                ),
            ],
          ),
          Positioned(
            top: -13,
            left: -1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: style.color,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                style.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _meldWrap(int seat, double w, double h) {
    final melds = client.meldsOf(seat);
    if (melds.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 0,
      runSpacing: 6,
      children: [
        for (final m in melds) _meld(m, seat, w, h),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 中央
  // ---------------------------------------------------------------------------

  Widget _center(double side) {
    return LayoutBuilder(builder: (context, cons) {
      final w = cons.maxWidth;
      final h = cons.maxHeight;
      // 真实牌河：横排每行 6 张、竖排每列 6 张，按区域尺寸反推单张大小。
      final byH = ((w * 0.72 - 16) / 6) - 5;
      final byVcol = ((w * 0.33 - 16) / 3) - 5;
      final byVrow = ((h * 0.72 - 16) / 6) / 1.35 - 5;
      final tile =
          math.min(byH, math.min(byVcol, byVrow)).clamp(5.0, 22.0).toDouble();
      return Stack(
        children: [
          // 对家（上）
          _discardArea(
            rel: 2,
            left: w * 0.14,
            top: 0,
            width: w * 0.72,
            height: h * 0.33,
            tile: tile,
            anchor: Alignment.topCenter,
          ),
          // 自己（下）
          _discardArea(
            rel: 0,
            left: w * 0.14,
            top: h * 0.67,
            width: w * 0.72,
            height: h * 0.33,
            tile: tile,
            anchor: Alignment.bottomCenter,
          ),
          // 上家（左）
          _discardArea(
            rel: 3,
            left: 0,
            top: h * 0.14,
            width: w * 0.33,
            height: h * 0.72,
            tile: tile,
            anchor: Alignment.centerLeft,
          ),
          // 下家（右）
          _discardArea(
            rel: 1,
            left: w * 0.67,
            top: h * 0.14,
            width: w * 0.33,
            height: h * 0.72,
            tile: tile,
            anchor: Alignment.centerRight,
          ),
          Center(child: _centerInfo(side)),
        ],
      );
    });
  }

  /// 某一家弃牌区：真实牌河排布——每行（横）/每列（竖）固定 6 张。
  Widget _discardArea({
    required int rel,
    required double left,
    required double top,
    required double width,
    required double height,
    required double tile,
    required Alignment anchor,
  }) {
    final seat = seatOfRel(rel);
    final tiles = client.discardsOf(seat);
    final vertical = rel == 1 || rel == 3; // 左右两家竖排
    final lines = <List<int>>[];
    for (var i = 0; i < tiles.length; i += 6) {
      lines.add([for (var j = i; j < i + 6 && j < tiles.length; j++) j]);
    }

    Widget oneTile(int i) {
      final isLatest = client.lastDiscardSeat == seat && i == tiles.length - 1;
      // RepaintBoundary：已落下的弃牌是静态内容，隔离其绘制，
      // 避免每次消息触发整树 rebuild 时对历史弃牌重复重绘。
      return RepaintBoundary(
        child: TileAppear(
          key: ValueKey('d-$seat-$i-${tiles[i].id}'),
          offsetY: vertical ? 0 : 10,
          child: Padding(
            padding: const EdgeInsets.all(1),
            child: MahjongTile(
              tile: tiles[i],
              width: tile,
              height: tile * 1.35,
              small: true,
              // 高亮该家最新打出的一张，便于看清局势。
              highlight: isLatest,
            ),
          ),
        ),
      );
    }

    final grid = vertical
        ? Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in lines)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [for (final i in line) oneTile(i)],
                ),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final line in lines)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [for (final i in line) oneTile(i)],
                ),
            ],
          );

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white10),
        ),
        padding: const EdgeInsets.all(3),
        child: ClipRect(
          child: Align(
            alignment: anchor,
            child: tiles.isEmpty
                ? const SizedBox.shrink()
                : SingleChildScrollView(child: grid),
          ),
        ),
      ),
    );
  }

  Widget _centerInfo(double side) {
    final myTurn = client.current == client.mySeat && client.phase == 'discard';
    final turnName =
        (client.current >= 0 && client.current < client.playerNames.length)
            ? client.playerNames[client.current]
            : null;
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          padding: EdgeInsets.symmetric(
              horizontal: side * 0.02, vertical: side * 0.012),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.38),
            borderRadius: BorderRadius.circular(side * 0.03),
            border: Border.all(
              // 轮到自己时桌心整块变金边，视线不用来回找。
              color: myTurn ? TablePalette.turn : Colors.white24,
              width: myTurn ? 1.6 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                client.rule.isEmpty
                    ? '麻将'
                    : MahjongRule.shortName(client.rule),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontWeight: FontWeight.bold,
                  fontSize: side * 0.03,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '余牌 ${client.wall}',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: side * 0.024,
                ),
              ),
              if (turnName != null) ...[
                const SizedBox(height: 4),
                Text(
                  myTurn ? '轮到你出牌' : '轮 $turnName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: myTurn ? TablePalette.turn : Colors.white60,
                    fontWeight: FontWeight.w800,
                    fontSize: side * 0.026,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 自己的区域：副露 + 手牌 + 定缺
  // ---------------------------------------------------------------------------

  Widget _selfArea(
    double maxW, {
    required double tileW,
    bool compact = false,
  }) {
    final hand = client.hand;
    final tw = tileW;
    final th = tw * 1.4;
    final myTurn = client.current == client.mySeat && client.phase == 'discard';

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [TablePalette.selfBgTop, TablePalette.selfBgBottom],
        ),
        border: Border(
          top: BorderSide(
            color: myTurn ? TablePalette.turn : TablePalette.primaryGreen,
            width: myTurn ? 3 : 1.5,
          ),
        ),
        boxShadow: myTurn
            ? [
                BoxShadow(
                  color: TablePalette.turn.withValues(alpha: 0.35),
                  blurRadius: 16,
                  spreadRadius: -2,
                ),
              ]
            : null,
      ),
      padding: EdgeInsets.fromLTRB(8, compact ? 4 : 6, 8, compact ? 6 : 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 自己的副露 + 定缺
          Row(
            children: [
              if (ruleIsSichuan && client.myQue >= 0)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: queColor(client.myQue),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Text(
                      '我的定缺：${GameClient.queName(client.myQue)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (client.meldsOf(client.mySeat).isNotEmpty) ...[
                        const Text('副露',
                            style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(width: 6),
                        _meldWrap(client.mySeat, tw * 0.85, th * 0.85),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // 轮到自己出牌时的引导提示（固定高度，避免提示消失时布局跳动）
          SizedBox(
            height: 22,
            child: myTurn && !client.inExchange && !client.inDingQue
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: TablePalette.turn,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.touch_app,
                                size: 14, color: Colors.black87),
                            SizedBox(width: 5),
                            Text(
                              '该你出牌',
                              style: TextStyle(
                                color: Colors.black87,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
          // 手牌
          if (hand.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('等待手牌…', style: TextStyle(color: Colors.white54)),
            )
          else
            Builder(builder: (_) {
              // 刚摸到的牌单独移到最右并留出间隔，方便一眼看清。
              final order = List<int>.generate(hand.length, (i) => i);
              var drawn = -1;
              if (!client.inExchange && !client.inDingQue) {
                final hi = <int>[
                  for (var i = 0; i < hand.length; i++)
                    if (client.isHighlightedAt(i)) i,
                ];
                if (hi.length == 1) drawn = hi.first;
              }
              if (drawn >= 0 && order.length > 1) {
                order.remove(drawn);
                order.add(drawn);
              }

              Widget handTile(int idx) {
                final isDrawn = drawn >= 0 && idx == drawn;
                final tileWidget = Padding(
                  padding: EdgeInsets.only(left: isDrawn ? 16 : 2, right: 2),
                  child: MahjongTile(
                    tile: hand[idx],
                    width: tw,
                    height: th,
                    selected: client.isIndexSelected(idx),
                    highlight: client.isHighlightedAt(idx),
                    dimmed:
                        client.myQue >= 0 && hand[idx].suit == client.myQue,
                    onTap: onHandTap == null
                        ? null
                        : () => onHandTap!(hand[idx], idx),
                  ),
                );
                if (!isDrawn) {
                  // 普通手牌是静态内容，用 RepaintBoundary 隔离绘制，减少整树重建时的重复重绘。
                  return RepaintBoundary(child: tileWidget);
                }
                // 摸牌入场动画。
                return TileAppear(
                  key: ValueKey('draw-${client.drawSerial}'),
                  child: tileWidget,
                );
              }

              return SizedBox(
                height: th + 18,
                child: Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var k = 0; k < order.length; k++)
                          handTile(order[k]),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _FeltPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [TablePalette.feltHigh, TablePalette.feltMid, TablePalette.feltLow],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.85,
          colors: [
            const Color(0xFF5FCF7A).withValues(alpha: 0.16),
            Colors.transparent,
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
