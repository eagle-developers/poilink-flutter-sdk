import 'dart:async';

import 'messages.g.dart';
import 'models.dart';

class _SyncRegistration {
  _SyncRegistration(this.onGrants, this.onComplete, this.onError);

  final GrantsCallback onGrants;
  final SyncCompleteCallback? onComplete;
  final ErrorCallback? onError;
}

class PoilinkEventDispatcher implements PoilinkEventApi {
  PoilinkEventDispatcher._();

  static final PoilinkEventDispatcher instance = PoilinkEventDispatcher._();

  int _nextHandle = 1;

  int get pendingProgressMissionCount => _progressMission.length;

  final Map<int, WebPortalOptions> _webPortal = {};
  final Map<int, ErrorCallback?> _progressMission = {};
  final Map<int, _SyncRegistration> _sync = {};

  // 表示中の WebView は作成時の handle でイベントを送り続ける（iOS の表示中 preload、Android の embedded など）ため、
  // 後から show / preload しても前の handle は消さない。消すのは閉じたときと、ネイティブがオプションを手放したとき
  int registerWebPortal(WebPortalOptions? options) {
    final handle = _nextHandle++;
    if (options != null) _webPortal[handle] = options;
    return handle;
  }

  int registerProgressMission(ErrorCallback? onError) {
    final handle = _nextHandle++;
    _progressMission[handle] = onError;
    return handle;
  }

  int registerSync(
      GrantsCallback onGrants, SyncCompleteCallback? onComplete, ErrorCallback? onError) {
    final handle = _nextHandle++;
    _sync[handle] = _SyncRegistration(onGrants, onComplete, onError);
    return handle;
  }

  int get registeredWebPortalCount => _webPortal.length;

  @override
  void onWebPortalShown(int handle) {
    _guard(() => _webPortal[handle]?.onShown?.call());
  }

  @override
  void onWebPortalClose(int handle) {
    final options = _webPortal.remove(handle);
    _guard(() => options?.onClose?.call());
  }

  @override
  void onWebPortalReleased(int handle) {
    _webPortal.remove(handle);
  }

  @override
  void onWebPortalError(int handle, int errorCode, String message) {
    _guard(() => _webPortal[handle]?.onError?.call(errorCode, message));
  }

  @override
  void onMissionChallenge(int handle, String missionId) {
    _guard(() => _webPortal[handle]?.onMissionChallenge?.call(missionId));
  }

  @override
  Future<bool> onRewardReceive(
      int handle, String grantId, String itemCode, int quantity, String missionCode) async {
    final callback = _webPortal[handle]?.onRewardReceive;
    if (callback == null) return false;
    try {
      final result = callback(grantId, itemCode, quantity, missionCode);
      if (result is Future) await result;
      return true;
    } catch (e, st) {
      Zone.current.handleUncaughtError(e, st);
      return false;
    }
  }

  @override
  void onPointReceive(
      int handle, String achievementId, int points, String missionCode) {
    _guard(() => _webPortal[handle]?.onPointReceive
        ?.call(achievementId, points, missionCode));
  }

  @override
  void onProgressMissionComplete(int handle) {
    _progressMission.remove(handle);
  }

  @override
  void onProgressMissionError(int handle, int errorCode, String message) {
    final onError = _progressMission.remove(handle);
    _guard(() => onError?.call(errorCode, message));
  }

  // false を返したページはネイティブが受取確認せず、同期を onError で止める（次の同期で同じ分が届く）
  @override
  bool onGrantsPage(int handle, List<PendingItemGrantMsg?> grants) {
    final reg = _sync[handle];
    if (reg == null) return false;
    try {
      reg.onGrants([
        for (final g in grants)
          if (g != null) _toGrant(g),
      ]);
      return true;
    } catch (e, st) {
      Zone.current.handleUncaughtError(e, st);
      return false;
    }
  }

  @override
  void onSyncComplete(int handle, SyncItemGrantsResultMsg result) {
    final reg = _sync.remove(handle);
    _guard(() => reg?.onComplete?.call(_toResult(result)));
  }

  @override
  void onSyncError(int handle, int errorCode, String message) {
    final reg = _sync.remove(handle);
    _guard(() => reg?.onError?.call(errorCode, message));
  }
}

// 例外を Pigeon の返信に吸わせず、アプリの未処理例外として届ける（ネイティブ側は返信を見ないため握りつぶされる）
void _guard(void Function() body) {
  try {
    body();
  } catch (e, st) {
    Zone.current.handleUncaughtError(e, st);
  }
}

PendingItemGrant _toGrant(PendingItemGrantMsg m) => PendingItemGrant(
      grantId: m.grantId ?? '',
      itemCode: m.itemCode ?? '',
      quantity: m.quantity ?? 0,
      grantedAtUnixMs: m.grantedAtUnixMs ?? 0,
      missionCode: m.missionCode ?? '',
    );

SyncItemGrantsResult _toResult(SyncItemGrantsResultMsg m) => SyncItemGrantsResult(
      totalSynced: m.totalSynced ?? 0,
      totalMarked: m.totalMarked ?? 0,
      pageCount: m.pageCount ?? 0,
    );
