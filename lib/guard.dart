import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 防作弊（Android）：挑戰進行中持續響鈴，離開 App 會被拉回來。
/// iOS 不允許 App 阻止使用者離開，所以在 iOS 上這些都不做事。
class AppGuard {
  static const _ch = MethodChannel('wake_alarm/guard');

  static Future<void> start({required bool scream}) => _call('start', {'scream': scream});
  static Future<void> stop() => _call('stop');

  /// Android 原生鬧鐘：時間到直接播放鈴聲並打開挑戰畫面（不靠通知）
  static Future<void> scheduleNative({
    required int id,
    required DateTime at,
    required DateTime end,
    required String body,
    required bool scream,
  }) =>
      _call('schedule', {
        'id': id,
        'at': at.millisecondsSinceEpoch,
        'end': end.millisecondsSinceEpoch,
        'body': body,
        'scream': scream,
      });
  static Future<void> cancelNative(int id) => _call('cancel', {'id': id});
  static Future<void> cancelAllNative() => _call('cancelAll');

  static Future<bool> canOverlay() async => await _ask('canOverlay');
  static Future<bool> canFullScreen() async => await _ask('canFullScreen');
  static Future<void> openOverlaySettings() => _call('openOverlay');
  static Future<void> openFullScreenSettings() => _call('openFullScreen');

  static Future<void> _call(String m, [Map<String, Object?>? args]) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod(m, args);
    } catch (e) {
      debugPrint('防作弊 $m 出錯：$e');
    }
  }

  static Future<bool> _ask(String m) async {
    if (!Platform.isAndroid) return true;
    try {
      return (await _ch.invokeMethod<bool>(m)) ?? true;
    } catch (_) {
      return true;
    }
  }
}

bool _askedThisLaunch = false;

/// 開啟 App 時檢查防作弊需要的權限；缺少的話跳出說明（每次啟動最多問一次）
Future<void> checkGuardPermissions(BuildContext context) async {
  if (!Platform.isAndroid || _askedThisLaunch) return;
  final overlay = await AppGuard.canOverlay();
  final full = await AppGuard.canFullScreen();
  if ((overlay && full) || !context.mounted) return;
  _askedThisLaunch = true;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('開啟防作弊權限'),
      content: const Text(
        '為了讓鬧鐘響時自動在鎖定畫面打開挑戰，而且沒做完不能離開，需要以下權限：\n\n'
        '・顯示在其他應用程式上層：離開 App 會被拉回挑戰畫面\n'
        '・全螢幕通知：鬧鐘響時直接在鎖定畫面打開挑戰',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('之後再說')),
        if (!full)
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              unawaited(AppGuard.openFullScreenSettings());
            },
            child: const Text('全螢幕通知'),
          ),
        if (!overlay)
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              unawaited(AppGuard.openOverlaySettings());
            },
            child: const Text('上層顯示'),
          ),
      ],
    ),
  );
}
