import 'package:flutter/material.dart';

/// 牌桌主题配色集中定义（Material Color）。
///
/// 集中管理否则散落各处的魔法颜色值：改一处即可全局生效，
/// 且让 widget 里看名字即知语义（金色=轮次高亮、深绿=毛毡……），
/// 不重复定义、不产生魔法数。仅为在 widget 内**复用≥2 次**的
/// 语义色建常量；一次性配色保持内联，避免无谓间接层。
class TablePalette {
  TablePalette._();

  /// 牌桌/座位当前的“活跃”金——轮次高亮、操作引导、出牌提示。
  static const Color turn = Color(0xFFF9A825);

  /// 轮次高亮的浅金渐变起始色。
  static const Color turnLight = Color(0xFFFFD54F);

  /// 轮次高亮的深金渐变结束色。
  static const Color turnDark = Color(0xFFFFA000);

  /// 主绿色——牌桌主调、操作“碰”、川麻缺的对照可用色。
  static const Color primaryGreen = Color(0xFF2E7D32);

  /// 对应用户操作蓝色（碰/吃标签、坐名牌“我”）。
  static const Color leaderBlue = Color(0xFF1565C0);

  /// 牌桌毛毡基色（最深背景）与手牌区渐变。
  static const Color feltDeep = Color(0xFF0C1A0C);
  static const Color feltHigh = Color(0xFF2F7D46);
  static const Color feltMid = Color(0xFF20623A);
  static const Color feltLow = Color(0xFF123B24);
  static const Color selfBgTop = Color(0xFF12280F);
  static const Color selfBgBottom = Color(0xFF081407);

  /// 座位名牌 / HUD / 面板的统一半透明黑底。
  static const Color overlay = Color(0x99000000); // black 0.6
}