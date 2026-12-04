import 'package:flutter_test/flutter_test.dart';
import 'package:mahjong_client/game_client.dart';

void main() {
  test('room 消息解析机器人字段', () {
    final c = GameClient();
    c.debugHandle('room', {
      'id': 'ABCD',
      'rule': 'guiyang',
      'owner': 'P1',
      'in_game': false,
      'players': [
        {'id': 'P1', 'name': '我', 'online': true, 'gold': 10000},
        {
          'id': 'BOT-1',
          'name': '机器人1',
          'online': true,
          'gold': 10000,
          'is_bot': true,
          'bot_level': 2,
        },
      ],
    });
    final r = c.room!;
    expect(r.players.length, 2);
    expect(r.players[0].isBot, isFalse);
    expect(r.players[1].isBot, isTrue);
    expect(r.players[1].levelName, '困难');
  });
}
