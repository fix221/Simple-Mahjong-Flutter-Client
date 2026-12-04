import '../models.dart';

/// Asset paths for tile face photos / drawings.
///
/// Put files under `assets/tiles/`:
///   - face: `{suit}_{num}.png`  e.g. `0_1.png` = 1万, `3_1.png` = 东, `4_1.png` = 中
///   - back: `back.png`
///
/// To use real photos: export 128x180 (or any portrait) PNGs with the same names and replace.
class TileAssets {
  static const String dir = 'assets/tiles';

  static String back() => '$dir/back.png';

  static String? face(Tile tile) => switch (tile.suit) {
        0 => '$dir/0_${tile.num}.png',
        1 => '$dir/1_${tile.num}.png',
        2 => '$dir/2_${tile.num}.png',
        3 => '$dir/3_${tile.num}.png',
        4 => '$dir/4_${tile.num}.png',
        _ => null,
      };

  /// Optional higher-res photo override folder (same filenames).
  static String? facePhoto(Tile tile) => null;

  static String? backPhoto() => '$dir/photo/back.png';

  /// 全部真实存在的牌面 asset 路径（万筒条×9 + 风×4 + 箭×3 = 34 张）。
  /// 用于开局预缓存（precacheImage），避免对局中首次摸到某牌时异步解图的卡顿。
  static List<String> allFacePaths() {
    final paths = <String>[];
    for (var suit = 0; suit <= 4; suit++) {
      final maxNum = suit <= 2 ? 9 : (suit == 3 ? 4 : 3);
      for (var num = 1; num <= maxNum; num++) {
        paths.add(face(Tile(suit: suit, num: num))!);
      }
    }
    return paths;
  }
}
