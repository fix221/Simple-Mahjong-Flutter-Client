import 'package:flutter_test/flutter_test.dart';
import 'package:mahjong_client/game_client.dart';

Map<String, dynamic> tile(int suit, int num) => {'suit': suit, 'num': num};

void main() {
  test('弃牌不会因座位扩容被清空', () {
    final c = GameClient();
    c.debugHandle('game_start', {
      'seat': 0,
      'rule': 'tuidaohu',
      'hand': <Map<String, dynamic>>[],
      'exchange': false,
      'players': ['我', '下家', '对家', '上家'],
      'dealer': 0,
      'sealed': 0,
    });

    // 高座位先出牌
    c.debugHandle('discarded', {'seat': 3, 'tile': tile(0, 1)});
    c.debugHandle('discarded', {'seat': 2, 'tile': tile(1, 2)});

    // 轮到低座位摸牌：会调用 _ensureSeats(current+1)，旧实现会截断数组
    c.debugHandle('turn', {'current': 1, 'phase': 'discard', 'wall': 20});
    c.debugHandle('draw', {
      'tile': tile(2, 3),
      'hand': [tile(2, 3)],
      'melds': <dynamic>[],
    });

    // 低座位也出牌
    c.debugHandle('discarded', {'seat': 1, 'tile': tile(2, 4)});
    c.debugHandle('discarded', {'seat': 0, 'tile': tile(0, 5)});

    expect(c.discardsOf(3).length, 1, reason: '上家的弃牌应保留');
    expect(c.discardsOf(2).length, 1, reason: '对家的弃牌应保留');
    expect(c.discardsOf(1).length, 1);
    expect(c.discardsOf(0).length, 1);
  });
}
