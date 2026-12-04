import 'dart:async';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mahjong_client/engine/bot.dart';
import 'package:mahjong_client/engine/local_server.dart';
import 'package:mahjong_client/engine/shanten.dart';
import 'package:mahjong_client/engine/tiles.dart';
import 'package:mahjong_client/models.dart';

List<Tile> tilesOf(dynamic raw) {
  if (raw is! List) return [];
  return raw
      .whereType<Map>()
      .map((e) => Tile.fromJson(Map<String, dynamic>.from(e)))
      .toList();
}

/// 用普通机器人代替真人自动打完一局，验证状态机可正常结束。
void autoPlay(String rule, int seed) {
  fakeAsync((async) {
    var over = false;
    var humanHand = <Tile>[];
    var humanQue = -1;
    final driver = MahjongBot(level: BotLevel.normal, random: math.Random(seed + 777));
    late LocalServer server;

    server = LocalServer(
      rule: rule,
      difficulty: BotLevel.hard,
      random: math.Random(seed),
      emit: (type, data) {
        final d = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
        switch (type) {
          case 'game_start':
            humanHand = tilesOf(d['hand']);
            if (d['exchange'] == true) {
              Timer(const Duration(milliseconds: 1), () {
                final picked = driver.chooseExchange(humanHand);
                server.handle('exchange', {
                  'tiles': picked.map((t) => t.toJson()).toList(),
                });
              });
            }
            break;
          case 'exchange_done':
            humanHand = tilesOf(d['hand']);
            if (d['need_dingque'] == true) {
              Timer(const Duration(milliseconds: 1), () {
                final suit = driver.chooseDingque(humanHand);
                server.handle('dingque', {'suit': suit});
              });
            }
            break;
          case 'game_ready':
            humanHand = tilesOf(d['hand']);
            humanQue = Tile.asInt(d['que']);
            break;
          case 'draw':
          case 'hand':
            humanHand = tilesOf(d['hand']);
            break;
          case 'turn':
            final cur = Tile.asInt(d['current']);
            final ph = '${d['phase']}';
            if (cur == 0 && ph == 'discard') {
              Timer(const Duration(milliseconds: 3), () {
                if (server.current == 0 &&
                    server.phase == 'discard' &&
                    humanHand.isNotEmpty) {
                  final rem = remainingTiles(humanHand,
                      honors: MahjongRule.hasHonors(rule));
                  final t = driver.chooseDiscard(
                    rule,
                    hand: humanHand,
                    melds: const [],
                    remaining: rem,
                    excludeSuit:
                        rule == MahjongRule.sichuan ? humanQue : -1,
                  );
                  server.handle('discard', {'tile': t.toJson()});
                }
              });
            }
            break;
          case 'self_options':
            final canWin = d['can_win'] == true;
            final an = tilesOf(d['an_kong']);
            final jia = tilesOf(d['jia_kong']);
            Timer(const Duration(milliseconds: 1), () {
              if (server.current != 0 || server.phase != 'discard') return;
              if (canWin) {
                server.handle('self_win', <String, dynamic>{});
              } else if (an.isNotEmpty) {
                server.handle('kong', {'kind': 'an', 'tile': an.first.toJson()});
              } else if (jia.isNotEmpty) {
                server.handle('kong', {'kind': 'jia', 'tile': jia.first.toJson()});
              }
            });
            break;
          case 'action_prompt':
            final self = d['self'] == true;
            Timer(const Duration(milliseconds: 1), () {
              if (self) {
                if (d['can_win'] == true) {
                  server.handle('self_win', <String, dynamic>{});
                }
                return;
              }
              if (server.phase != 'wait_action') return;
              if (d['can_win'] == true) {
                server.handle('action', {'action': 'win'});
              } else if (d['can_pung'] == true && driver.rng.nextBool()) {
                server.handle('action', {'action': 'pung'});
              } else {
                server.handle('action', {'action': 'pass'});
              }
            });
            break;
          case 'game_over':
            over = true;
            break;
        }
      },
    );

    server.start();
    async.elapse(const Duration(minutes: 20));
    expect(over, isTrue, reason: '$rule seed=$seed 未能在限定时间内结束');
    server.dispose();
  });
}

void main() {
  test('离线庄家按 initialDealer 设置', () {
    fakeAsync((async) {
      final s = LocalServer(
        rule: MahjongRule.tuidaohu,
        initialDealer: 2,
        emit: (_, _) {},
      );
      s.start();
      async.elapse(const Duration(milliseconds: 300));
      expect(s.dealer, 2);
      s.dispose();
    });
  });

  for (final rule in const [
    MahjongRule.tuidaohu,
    MahjongRule.sichuan,
    MahjongRule.guiyang,
    MahjongRule.guangdong,
  ]) {
    for (final seed in const [1, 2, 3]) {
      test('自动对局 $rule seed=$seed', () {
        autoPlay(rule, seed);
      });
    }
  }
}
