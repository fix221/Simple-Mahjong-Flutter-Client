import 'dart:convert';
import 'dart:io';

/// 本机设置：仅记住用户自己填写的服务器地址与昵称（存于设备本地）。
/// 纯 Dart 文件实现，不依赖任何原生插件，Windows/Android/iOS 通用。
class AppSettings {
  static const _fileName = 'mahjong_settings.json';
  static Map<String, dynamic> _cache = <String, dynamic>{};
  static bool _loaded = false;

  static Future<Directory> _dir() async {
    final env = Platform.environment;
    if (Platform.isWindows) {
      final appData = env['APPDATA'];
      if (appData != null && appData.trim().isNotEmpty) {
        return Directory(appData);
      }
    } else if (Platform.isIOS) {
      final home = env['HOME'];
      if (home != null && home.trim().isNotEmpty) {
        return Directory('$home${Platform.pathSeparator}Documents');
      }
    } else if (Platform.isMacOS || Platform.isLinux) {
      final home = env['HOME'];
      if (home != null && home.trim().isNotEmpty) {
        return Directory('$home${Platform.pathSeparator}.mahjong');
      }
    }
    // Android 等：应用缓存目录，可持久保存。
    return Directory.systemTemp;
  }

  static Future<File> _file() async {
    final d = await _dir();
    try {
      if (!await d.exists()) await d.create(recursive: true);
    } catch (_) {}
    return File('${d.path}${Platform.pathSeparator}$_fileName');
  }

  static Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (await f.exists()) {
        final m = jsonDecode(await f.readAsString());
        if (m is Map) _cache = Map<String, dynamic>.from(m);
      }
    } catch (_) {}
  }

  static Future<void> _save() async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode(_cache));
    } catch (_) {}
  }

  static Future<String> serverUrl() async {
    await _ensureLoaded();
    return '${_cache['server_url'] ?? ''}';
  }

  static Future<void> setServerUrl(String url) async {
    await _ensureLoaded();
    final v = url.trim();
    if (v.isEmpty) {
      _cache.remove('server_url');
    } else {
      _cache['server_url'] = v;
    }
    await _save();
  }

  static Future<String> playerName() async {
    await _ensureLoaded();
    return '${_cache['player_name'] ?? ''}';
  }

  static Future<void> setPlayerName(String name) async {
    await _ensureLoaded();
    final v = name.trim();
    if (v.isEmpty) {
      _cache.remove('player_name');
    } else {
      _cache['player_name'] = v;
    }
    await _save();
  }
}
