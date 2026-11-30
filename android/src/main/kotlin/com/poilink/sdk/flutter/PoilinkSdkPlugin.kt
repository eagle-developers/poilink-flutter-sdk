package com.poilink.sdk.flutter

import android.app.Activity
import android.os.Handler
import android.os.Looper
import com.poilink.sdk.CycleType
import com.poilink.sdk.MissionData
import com.poilink.sdk.MissionListFilter
import com.poilink.sdk.RewardType
import com.poilink.sdk.PendingItemGrant
import com.poilink.sdk.PoilinkSDK
import com.poilink.sdk.ProgressMissionMode
import com.poilink.sdk.SyncItemGrantsResult
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import java.lang.ref.PhantomReference
import java.lang.ref.Reference
import java.lang.ref.ReferenceQueue
import java.util.function.Consumer

class PoilinkSdkPlugin : FlutterPlugin, ActivityAware, PoilinkHostApi {
  private var eventApi: PoilinkEventApi? = null
  private var activity: Activity? = null
  private val mainHandler = Handler(Looper.getMainLooper())
  private val releasedWebPortals = ReferenceQueue<WebPortalReleaseToken>()
  private val webPortalReleaseRefs = HashMap<Reference<*>, Long>()
  // engine が外れると Dart の返事が来ないので、待っているページは処理できなかった扱いで返す
  private val pendingGrantsPages = HashMap<Long, Consumer<Boolean>>()
  private var nextGrantsPageId = 0L

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    PoilinkHostApi.setUp(binding.binaryMessenger, this)
    eventApi = PoilinkEventApi(binding.binaryMessenger)
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    PoilinkHostApi.setUp(binding.binaryMessenger, null)
    eventApi = null
    val pending = pendingGrantsPages.values.toList()
    pendingGrantsPages.clear()
    pending.forEach { it.accept(false) }
  }

  override fun onAttachedToActivity(binding: ActivityPluginBinding) {
    activity = binding.activity
  }

  override fun onDetachedFromActivity() {
    activity = null
  }

  override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
    activity = binding.activity
  }

  override fun onDetachedFromActivityForConfigChanges() {
    activity = null
  }

  override fun setConfig(clientId: String, clientSecret: String) {
    PoilinkSDK.setConfig(clientId, clientSecret)
  }

  override fun initialize(callback: (Result<Unit>) -> Unit) {
    val act = activity
    if (act == null) {
      callback(Result.failure(FlutterError("1001", "Activity is null", null)))
      return
    }
    PoilinkSDK.initialize(act,
      { callback(Result.success(Unit)) },
      { code, msg -> callback(Result.failure(FlutterError(code.toString(), msg, null))) }
    )
  }

  override fun authenticate(appUserId: String, callback: (Result<Unit>) -> Unit) {
    PoilinkSDK.authenticate(appUserId,
      { callback(Result.success(Unit)) },
      { code, msg -> callback(Result.failure(FlutterError(code.toString(), msg, null))) }
    )
  }

  override fun unauthenticate() {
    PoilinkSDK.unauthenticate()
  }

  override fun getRefreshToken(callback: (Result<String>) -> Unit) {
    PoilinkSDK.getRefreshToken(
      { token -> callback(Result.success(token)) },
      { code, msg -> callback(Result.failure(FlutterError(code.toString(), msg, null))) }
    )
  }

  override fun setRefreshToken(appUserId: String, refreshToken: String, callback: (Result<Unit>) -> Unit) {
    PoilinkSDK.setRefreshToken(appUserId, refreshToken,
      { callback(Result.success(Unit)) },
      { code, msg -> callback(Result.failure(FlutterError(code.toString(), msg, null))) }
    )
  }

  override fun progressMission(handle: Long, missionCode: String, amount: Long, mode: Long) {
    drainReleasedWebPortals()
    val rangeError = amountRangeError(missionCode, mode, amount)
    if (rangeError != null) {
      runOnMain { eventApi?.onProgressMissionError(handle, VALIDATION_ERROR_CODE, rangeError) { } }
      return
    }
    PoilinkSDK._internalProgressMissionBridge(missionCode, nativeAmount(amount), nativeMode(mode),
      { runOnMain { eventApi?.onProgressMissionComplete(handle) { } } }) { code, msg ->
      runOnMain { eventApi?.onProgressMissionError(handle, code.toLong(), msg) { } }
    }
  }

  override fun progressMissionImmediate(
    missionCode: String,
    amount: Long,
    mode: Long,
    idempotencyKey: String?,
    callback: (Result<List<MissionDataMsg>>) -> Unit
  ) {
    val rangeError = amountRangeError(missionCode, mode, amount)
    if (rangeError != null) {
      runOnMain { callback(Result.failure(FlutterError(VALIDATION_ERROR_CODE.toString(), rangeError, null))) }
      return
    }
    PoilinkSDK._internalProgressMissionImmediateBridge(missionCode, nativeAmount(amount), nativeMode(mode),
      { list -> callback(Result.success(list.map(::toMissionMsg))) },
      { code, msg -> callback(Result.failure(FlutterError(code.toString(), msg, null))) },
      idempotencyKey
    )
  }

  override fun getMissionList(filter: MissionListFilterMsg?, callback: (Result<List<MissionDataMsg>>) -> Unit) {
    drainReleasedWebPortals()
    val nativeFilter = filter?.let {
      val f = MissionListFilter()
      f.cycleType = CycleType.fromValue((it.cycleType ?: 0).toInt())
      f.rewardType = RewardType.fromValue((it.rewardType ?: 0).toInt())
      val code = it.progressCode
      if (!code.isNullOrEmpty()) f.progressCode = code
      f
    }
    val list = if (nativeFilter != null) PoilinkSDK.getMissionList(nativeFilter) else PoilinkSDK.getMissionList()
    callback(Result.success(list.map(::toMissionMsg)))
  }

  override fun showWebPortal(options: WebPortalOptionsMsg) {
    PoilinkSDK._internalShowWebPortalBridge(buildWebPortalOptions(options))
  }

  override fun preloadWebPortal(options: WebPortalOptionsMsg) {
    PoilinkSDK._internalPreloadWebPortalBridge(buildWebPortalOptions(options))
  }

  override fun closeWebPortal() {
    drainReleasedWebPortals()
    PoilinkSDK.closeWebPortal()
  }

  override fun refreshWebPortal() {
    drainReleasedWebPortals()
    PoilinkSDK.refreshWebPortal()
  }

  override fun syncItemGrants(handle: Long) {
    drainReleasedWebPortals()
    PoilinkSDK._internalSyncItemGrantsBridge(
      { grants, done ->
        runOnMain {
          val api = eventApi
          if (api == null) {
            done.accept(false)
            return@runOnMain
          }
          val id = nextGrantsPageId++
          pendingGrantsPages[id] = done
          api.onGrantsPage(handle, grants.map(::toGrantMsg)) { result ->
            pendingGrantsPages.remove(id)
            done.accept(result.getOrNull() == true)
          }
        }
      },
      { result -> runOnMain { eventApi?.onSyncComplete(handle, toResultMsg(result)) { } } },
      { code, msg -> runOnMain { eventApi?.onSyncError(handle, code.toLong(), msg) { } } }
    )
  }

  private fun buildWebPortalOptions(msg: WebPortalOptionsMsg): PoilinkSDK.WebPortalOptions {
    drainReleasedWebPortals()
    // SDK がオプションを手放したことを知る手段がないため、コールバックが掴む token の回収で検知して Dart 側の登録を消す（回収済みの分はプラグインが呼ばれたときにまとめて伝える）
    val token = WebPortalReleaseToken(msg.handle ?: 0L)
    webPortalReleaseRefs[PhantomReference(token, releasedWebPortals)] = token.handle
    val opts = PoilinkSDK.WebPortalOptions()
    opts.volume = msg.volume?.toFloat()
    opts.showMode = PoilinkSDK.ShowMode.fromValue((msg.showMode ?: 0).toInt())
    val x = msg.embeddedX
    val y = msg.embeddedY
    val w = msg.embeddedWidth
    val h = msg.embeddedHeight
    if (x != null && y != null && w != null && h != null) {
      // ネイティブは Int で受けるため、範囲外はサイズ不正としてネイティブに判定させる
      val inRange = listOf(x, y, w, h).all { it in Int.MIN_VALUE..Int.MAX_VALUE }
      opts.embeddedFrame = if (inRange) {
        PoilinkSDK.EmbeddedFrame(x.toInt(), y.toInt(), w.toInt(), h.toInt())
      } else {
        PoilinkSDK.EmbeddedFrame(0, 0, 0, 0)
      }
    }
    opts.onShown = PoilinkSDK.SuccessCallback { runOnMain { eventApi?.onWebPortalShown(token.handle) { } } }
    opts.onClose = PoilinkSDK.SuccessCallback { runOnMain { eventApi?.onWebPortalClose(token.handle) { } } }
    opts.onError = PoilinkSDK.ErrorCallback { code, msg2 ->
      runOnMain { eventApi?.onWebPortalError(token.handle, code.toLong(), msg2) { } }
    }
    opts.onMissionChallenge = PoilinkSDK.MissionChallengeCallback { missionId ->
      runOnMain { eventApi?.onMissionChallenge(token.handle, missionId) { } }
    }
    if (msg.hasOnRewardReceive == true) {
      opts.onRewardReceive = PoilinkSDK.RewardReceiveCallback { grantId, itemCode, quantity, missionCode ->
        val reservation = PoilinkSDK._internalReserveAutoMark()
        runOnMain {
          val api = eventApi
          if (api == null) {
            PoilinkSDK._internalCompleteAutoMark(reservation, emptyList())
            return@runOnMain
          }
          api.onRewardReceive(token.handle, grantId, itemCode, quantity.toLong(), missionCode) { result ->
            val marked = if (result.getOrNull() == true && grantId.isNotEmpty()) listOf(grantId) else emptyList()
            PoilinkSDK._internalCompleteAutoMark(reservation, marked)
          }
        }
      }
    }
    if (msg.hasOnPointReceive == true) {
      opts.onPointReceive = PoilinkSDK.PointReceiveCallback { achievementId, points, missionCode ->
        runOnMain { eventApi?.onPointReceive(token.handle, achievementId, points, missionCode) { } }
      }
    }
    return opts
  }

  private fun drainReleasedWebPortals() {
    while (true) {
      val ref = releasedWebPortals.poll() ?: return
      val handle = webPortalReleaseRefs.remove(ref) ?: continue
      eventApi?.onWebPortalReleased(handle) { }
    }
  }

  // Android の SDK callback は呼び出しスレッドが一定でないため main に集約 (iOS は main 保証で不要)
  private fun runOnMain(block: () -> Unit) {
    mainHandler.post(block)
  }
}

private const val VALIDATION_ERROR_CODE = 1011L

// Dart の int は 64bit でネイティブの amount は Int のため、ネイティブに届かない値だけここで判定する。
// ネイティブが先に返すエラー（missionCode）があるときと負の値はネイティブに判定させる
private fun amountRangeError(missionCode: String, mode: Long, amount: Long): String? {
  if (amount <= Int.MAX_VALUE) return null
  if (missionCode.all { it <= ' ' }) return null
  if (missionCode.contains('\u0000')) return null
  if (ProgressMissionMode.values().none { it.value.toLong() == mode }) return null
  return "amount must be less than or equal to ${Int.MAX_VALUE}"
}

private fun nativeMode(mode: Long): Int =
  if (mode < Int.MIN_VALUE || mode > Int.MAX_VALUE) -1 else mode.toInt()

private fun nativeAmount(amount: Long): Int = when {
  amount > Int.MAX_VALUE -> Int.MAX_VALUE
  amount < Int.MIN_VALUE -> Int.MIN_VALUE
  else -> amount.toInt()
}

private fun toMissionMsg(m: MissionData): MissionDataMsg = MissionDataMsg(
  inAppMissionId = m.inAppMissionId,
  progressCode = m.progressCode,
  title = m.title,
  details = m.details,
  point = m.point,
  targetProgress = m.targetProgress.toLong(),
  currentProgress = m.currentProgress.toLong(),
  hasAchievement = m.hasAchievement,
  isClaimed = m.isClaimed,
  displayOrder = m.displayOrder.toLong(),
  cycleType = m.cycleType.value.toLong(),
  rewardType = m.rewardType.value.toLong(),
  rewardItemCode = m.rewardItemCode,
  rewardItemQuantity = m.rewardItemQuantity.toLong()
)

private fun toGrantMsg(m: PendingItemGrant): PendingItemGrantMsg = PendingItemGrantMsg(
  grantId = m.grantId,
  itemCode = m.itemCode,
  quantity = m.quantity.toLong(),
  grantedAtUnixMs = m.grantedAtUnixMs,
  missionCode = m.missionCode
)

private fun toResultMsg(m: SyncItemGrantsResult): SyncItemGrantsResultMsg = SyncItemGrantsResultMsg(
  totalSynced = m.totalSynced.toLong(),
  totalMarked = m.totalMarked.toLong(),
  pageCount = m.pageCount.toLong()
)

private class WebPortalReleaseToken(val handle: Long)
