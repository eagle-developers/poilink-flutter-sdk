import Flutter
import UIKit
import poilink_sdk

public class PoilinkSdkPlugin: NSObject, FlutterPlugin {
  private let impl: PoilinkHostApiImpl

  private init(impl: PoilinkHostApiImpl) {
    self.impl = impl
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let messenger = registrar.messenger()
    let impl = PoilinkHostApiImpl()
    impl.eventApi = PoilinkEventApi(binaryMessenger: messenger)
    PoilinkHostApiSetup.setUp(binaryMessenger: messenger, api: impl)
    registrar.publish(PoilinkSdkPlugin(impl: impl))
  }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    impl.eventApi = nil
    impl.failPendingGrantsPages()
    PoilinkHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: nil)
  }
}

class PoilinkHostApiImpl: PoilinkHostApi {
  var eventApi: PoilinkEventApi?
  // engine が外れると Dart の返事が来ないので、待っているページは処理できなかった扱いで返す
  private var pendingGrantsPages: [UUID: (Bool) -> Void] = [:]

  func failPendingGrantsPages() {
    let pending = pendingGrantsPages.values
    pendingGrantsPages.removeAll()
    pending.forEach { $0(false) }
  }

  func setConfig(clientId: String, clientSecret: String) throws {
    PoilinkSDK.setConfig(clientId: clientId, clientSecret: clientSecret)
  }

  func initialize(completion: @escaping (Result<Void, Error>) -> Void) {
    PoilinkSDK.initialize(
      onSuccess: { completion(.success(())) },
      onError: { code, msg in completion(.failure(flutterError(code, msg))) }
    )
  }

  func authenticate(appUserId: String, completion: @escaping (Result<Void, Error>) -> Void) {
    PoilinkSDK.authenticate(
      appUserId: appUserId,
      onSuccess: { completion(.success(())) },
      onError: { code, msg in completion(.failure(flutterError(code, msg))) }
    )
  }

  func unauthenticate() throws {
    PoilinkSDK.unauthenticate()
  }

  func getRefreshToken(completion: @escaping (Result<String, Error>) -> Void) {
    PoilinkSDK.getRefreshToken(
      onSuccess: { token in completion(.success(token)) },
      onError: { code, msg in completion(.failure(flutterError(code, msg))) }
    )
  }

  func setRefreshToken(appUserId: String, refreshToken: String, completion: @escaping (Result<Void, Error>) -> Void) {
    PoilinkSDK.setRefreshToken(
      appUserId: appUserId,
      refreshToken: refreshToken,
      onSuccess: { completion(.success(())) },
      onError: { code, msg in completion(.failure(flutterError(code, msg))) }
    )
  }

  func progressMission(handle: Int64, missionCode: String, amount: Int64, mode: Int64) throws {
    if let message = amountRangeError(missionCode: missionCode, mode: mode, amount: amount) {
      DispatchQueue.main.async { [weak self] in
        self?.eventApi?.onProgressMissionError(handle: handle, errorCode: validationErrorCode, message: message) { _ in }
      }
      return
    }
    PoilinkSDK.progressMission(
      missionCode: missionCode,
      amount: nativeAmount(amount),
      mode: nativeMode(mode),
      onComplete: { [weak self] in
        self?.eventApi?.onProgressMissionComplete(handle: handle) { _ in }
      },
      onError: { [weak self] code, msg in
        self?.eventApi?.onProgressMissionError(handle: handle, errorCode: Int64(code), message: msg) { _ in }
      }
    )
  }

  func progressMissionImmediate(
    missionCode: String,
    amount: Int64,
    mode: Int64,
    idempotencyKey: String?,
    completion: @escaping (Result<[MissionDataMsg], Error>) -> Void
  ) {
    if let message = amountRangeError(missionCode: missionCode, mode: mode, amount: amount) {
      DispatchQueue.main.async { completion(.failure(flutterError(Int32(validationErrorCode), message))) }
      return
    }
    PoilinkSDK.progressMissionImmediate(
      missionCode: missionCode,
      amount: nativeAmount(amount),
      mode: nativeMode(mode),
      onSuccess: { list in completion(.success(list.map(toMissionMsg))) },
      onError: { code, msg in completion(.failure(flutterError(code, msg))) },
      idempotencyKey: idempotencyKey
    )
  }

  func getMissionList(filter: MissionListFilterMsg?, completion: @escaping (Result<[MissionDataMsg], Error>) -> Void) {
    let nativeFilter: MissionListFilter?
    if let f = filter {
      nativeFilter = MissionListFilter.buildForNative(
        cycleType: Int32(f.cycleType ?? 0),
        rewardType: Int32(f.rewardType ?? 0),
        progressCode: f.progressCode
      )
    } else {
      nativeFilter = nil
    }
    let list = PoilinkSDK.getMissionList(filter: nativeFilter)
    completion(.success(list.map(toMissionMsg)))
  }

  func showWebPortal(options: WebPortalOptionsMsg) throws {
    PoilinkSDK._internalShowWebPortalBridge(options: buildWebPortalOptions(options))
  }

  func preloadWebPortal(options: WebPortalOptionsMsg) throws {
    PoilinkSDK._internalPreloadWebPortalBridge(options: buildWebPortalOptions(options))
  }

  func closeWebPortal() throws {
    PoilinkSDK.closeWebPortal()
  }

  func refreshWebPortal() throws {
    PoilinkSDK.refreshWebPortal()
  }

  func syncItemGrants(handle: Int64) throws {
    PoilinkSDK._internalSyncItemGrantsBridge(
      onGrantsPage: { [weak self] grants, done in
        guard let self = self, let api = self.eventApi else {
          done(false)
          return
        }
        let id = UUID()
        self.pendingGrantsPages[id] = done
        api.onGrantsPage(handle: handle, grants: grants.map(toGrantMsg)) { [weak self] result in
          self?.pendingGrantsPages.removeValue(forKey: id)
          if case .success(true) = result {
            done(true)
          } else {
            done(false)
          }
        }
      },
      onComplete: { [weak self] result in
        self?.eventApi?.onSyncComplete(handle: handle, result: toResultMsg(result)) { _ in }
      },
      onError: { [weak self] code, msg in
        self?.eventApi?.onSyncError(handle: handle, errorCode: Int64(code), message: msg) { _ in }
      }
    )
  }

  private func buildWebPortalOptions(_ msg: WebPortalOptionsMsg) -> PoilinkSDK.WebPortalOptions {
    // SDK がオプションを手放したことを、コールバックが掴む token の解放で検知して Dart 側の登録を消す
    let token = WebPortalReleaseToken(handle: msg.handle ?? 0, impl: self)
    let opts = PoilinkSDK.WebPortalOptions()
    if let v = msg.volume { opts.volume = NSNumber(value: v) }
    opts.showMode = PoilinkSDK.ShowMode(rawValue: Int(msg.showMode ?? 0)) ?? .fullscreen
    if let x = msg.embeddedX, let y = msg.embeddedY, let w = msg.embeddedWidth, let h = msg.embeddedHeight {
      // Dart から来るのは物理ピクセル、iOS の公開 API はポイントで受け取る
      let scale = UIScreen.main.scale
      // ネイティブの C API と Android は Int32 で受けるため、範囲外はサイズ不正としてネイティブに判定させる
      let inRange = [x, y, w, h].allSatisfy { Int32(exactly: $0) != nil }
      opts.embeddedFrame = NSValue(cgRect: CGRect(
        x: CGFloat(x) / scale, y: CGFloat(y) / scale,
        width: inRange ? CGFloat(w) / scale : 0, height: CGFloat(h) / scale))
    }
    opts.onShown = { [weak self] in
      self?.eventApi?.onWebPortalShown(handle: token.handle) { _ in }
    }
    opts.onClose = { [weak self] in
      self?.eventApi?.onWebPortalClose(handle: token.handle) { _ in }
    }
    opts.onError = { [weak self] code, msg in
      self?.eventApi?.onWebPortalError(handle: token.handle, errorCode: Int64(code), message: msg) { _ in }
    }
    opts.onMissionChallenge = { [weak self] missionId in
      self?.eventApi?.onMissionChallenge(handle: token.handle, missionId: missionId) { _ in }
    }
    if msg.hasOnRewardReceive == true {
      opts.onRewardReceive = { [weak self] grantId, itemCode, quantity, missionCode in
        let reservation = PoilinkSDK._internalReserveAutoMark()
        guard let api = self?.eventApi else {
          reservation?.complete([])
          return
        }
        api.onRewardReceive(
          handle: token.handle, grantId: grantId, itemCode: itemCode, quantity: Int64(quantity), missionCode: missionCode
        ) { result in
          guard case .success(true) = result, !grantId.isEmpty else {
            reservation?.complete([])
            return
          }
          reservation?.complete([grantId])
        }
      }
    }
    if msg.hasOnPointReceive == true {
      opts.onPointReceive = { [weak self] achievementId, points, missionCode in
        self?.eventApi?.onPointReceive(
          handle: token.handle, achievementId: achievementId, points: points, missionCode: missionCode
        ) { _ in }
      }
    }
    return opts
  }
}

private final class WebPortalReleaseToken {
  let handle: Int64
  private weak var impl: PoilinkHostApiImpl?

  init(handle: Int64, impl: PoilinkHostApiImpl) {
    self.handle = handle
    self.impl = impl
  }

  deinit {
    let handle = self.handle
    let impl = self.impl
    DispatchQueue.main.async {
      impl?.eventApi?.onWebPortalReleased(handle: handle) { _ in }
    }
  }
}

private let validationErrorCode: Int64 = 1011

// Dart の int は 64bit でネイティブの amount は Int32 のため、ネイティブに届かない値だけここで判定する。
// ネイティブが先に返すエラー（missionCode）があるときと負の値はネイティブに判定させる
private func amountRangeError(missionCode: String, mode: Int64, amount: Int64) -> String? {
  guard amount > Int64(Int32.max) else { return nil }
  if missionCode.unicodeScalars.allSatisfy({ $0.value <= 0x20 }) { return nil }
  if missionCode.unicodeScalars.contains(where: { $0.value == 0 }) { return nil }
  if ProgressMissionMode(rawValue: Int(mode)) == nil { return nil }
  return "amount must be less than or equal to \(Int32.max)"
}

// C API の (PoilinkProgressMissionModeBridge)mode と同じく、範囲外の値もそのまま渡してネイティブに mode is invalid を返させる
private func nativeMode(_ mode: Int64) -> ProgressMissionMode {
  return unsafeBitCast(Int(mode), to: ProgressMissionMode.self)
}

private func nativeAmount(_ amount: Int64) -> Int32 {
  return Int32(exactly: amount) ?? (amount < 0 ? Int32.min : Int32.max)
}

private func flutterError(_ code: Int32, _ message: String) -> PigeonError {
  return PigeonError(code: String(code), message: message, details: nil)
}

private func toMissionMsg(_ m: MissionData) -> MissionDataMsg {
  return MissionDataMsg(
    inAppMissionId: m.inAppMissionId,
    progressCode: m.progressCode,
    title: m.title,
    details: m.details,
    point: m.point,
    targetProgress: Int64(m.targetProgress),
    currentProgress: Int64(m.currentProgress),
    hasAchievement: m.hasAchievement,
    isClaimed: m.isClaimed,
    displayOrder: Int64(m.displayOrder),
    cycleType: Int64(m.cycleType.rawValue),
    rewardType: Int64(m.rewardType.rawValue),
    rewardItemCode: m.rewardItemCode,
    rewardItemQuantity: Int64(m.rewardItemQuantity)
  )
}

private func toGrantMsg(_ m: PendingItemGrant) -> PendingItemGrantMsg {
  return PendingItemGrantMsg(
    grantId: m.grantId,
    itemCode: m.itemCode,
    quantity: Int64(m.quantity),
    grantedAtUnixMs: m.grantedAtUnixMs,
    missionCode: m.missionCode
  )
}

private func toResultMsg(_ m: SyncItemGrantsResult) -> SyncItemGrantsResultMsg {
  return SyncItemGrantsResultMsg(
    totalSynced: Int64(m.totalSynced),
    totalMarked: Int64(m.totalMarked),
    pageCount: Int64(m.pageCount)
  )
}
