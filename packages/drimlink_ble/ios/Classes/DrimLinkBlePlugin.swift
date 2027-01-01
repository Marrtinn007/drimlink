import Flutter
import UIKit
import CoreBluetooth
import UserNotifications
import Intents
import Photos
import CoreImage
import MultipeerConnectivity
import AVFoundation
import AudioToolbox
import LocalAuthentication

/// Active high-speed batch transfer job using CoreBluetooth hardware flow control
/// (.withoutResponse burst window + periodic .withResponse GATT barrier ACK).
private final class BatchWriteJob {
  let peripheralId: String
  let chunks: [Data]
  var nextIndex: Int = 0
  var awaitingBarrierAck: Bool = false
  let barrierInterval: Int = 12
  let completion: (Error?) -> Void

  init(peripheralId: String, chunks: [Data], completion: @escaping (Error?) -> Void) {
    self.peripheralId = peripheralId
    self.chunks = chunks
    self.completion = completion
  }
}

public class DrimLinkBlePlugin: NSObject,
  FlutterPlugin,
  FlutterStreamHandler,
  CBCentralManagerDelegate,
  CBPeripheralManagerDelegate,
  CBPeripheralDelegate,
  UNUserNotificationCenterDelegate,
  MCSessionDelegate,
  MCNearbyServiceAdvertiserDelegate,
  MCNearbyServiceBrowserDelegate,
  AVAudioPlayerDelegate
{
  private static let kCentralRestoreId = "com.drimlink.ble.central"
  private static let kPeripheralRestoreId = "com.drimlink.ble.peripheral"
  private static let kDefaultsUserId = "drimlink_ble_user_id"
  private static let kDefaultsServiceUuid = "drimlink_ble_service_uuid"
  private static let kDefaultsIngressUuid = "drimlink_ble_ingress_uuid"
  private static let kDefaultsIdentityUuid = "drimlink_ble_identity_uuid"
  private static let kDefaultsShouldRun = "drimlink_ble_should_run"
  private static let kManufacturerCompanyId: [UInt8] = [0x1A, 0xD7] // 0xD71A little-endian
  private static let kMcServiceType = "drimlink"

  private var eventSink: FlutterEventSink?

  // CoreBluetooth managers
  private var centralManager: CBCentralManager?
  private var peripheralManager: CBPeripheralManager?

  // Configured UUIDs & identity
  private var serviceUUID: CBUUID?
  private var ingressCharUUID: CBUUID?
  private var identityCharUUID: CBUUID?
  private var localUserId: String = ""
  private var shouldRunDualRole: Bool = false
  private var gattServiceAdded: Bool = false

  // Peripheral GATT characteristics
  private var ingressCharacteristic: CBMutableCharacteristic?
  private var identityCharacteristic: CBMutableCharacteristic?

  // Central discovered peripherals & GATT cache
  private var peripherals: [String: CBPeripheral] = [:]
  private var discoveredIngressChars: [String: CBCharacteristic] = [:]
  private var discoveredIdentityChars: [String: CBCharacteristic] = [:]
  private var discoveredPeerUserIds: [String: String] = [:]
  private var lastDiscoveryEmitAt: [String: TimeInterval] = [:]
  private var lastIdentityProbeAt: [String: TimeInterval] = [:]
  private var centralConnectedIds: Set<String> = []

  // Pending async callbacks keyed by peripheral UUID string
  private var pendingPrepares: [String: [(Result<[String: Any], Error>) -> Void]] = [:]
  private var pendingPrepareTimers: [String: DispatchWorkItem] = [:]
  private var pendingWrites: [String: (Error?) -> Void] = [:]
  private var activeBatchJobs: [String: BatchWriteJob] = [:]

  // Heartbeat timer keeps connected peers alive & recovers advertising in background
  private var heartbeatTimer: Timer?

  // Short background execution lease so Dart completes chunk assembly, AEAD decryption & UNNotification while locked
  private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
  private var bgTaskReleaseWork: DispatchWorkItem?
  private var pendingNotificationTap: [String: Any]?
  private var pendingBtPermissionResults: [FlutterResult] = []
  private var pendingBtPermTimer: DispatchWorkItem?

  // P2P Wi-Fi Burst (MultipeerConnectivity AWDL)
  private var mcPeerId: MCPeerID?
  private var mcSession: MCSession?
  private var mcAdvertiser: MCNearbyServiceAdvertiser?
  private var mcBrowser: MCNearbyServiceBrowser?
  private var wifiBurstActive: Bool = false
  private var wifiBurstDesired: Bool = false

  // Offline Voice Messages (AVFoundation)
  private var audioRecorder: AVAudioRecorder?
  private var audioRecordUrl: URL?
  private var audioRecordStartedAt: Date?
  private var audioPlayer: AVAudioPlayer?
  private var soundPreviewPlayer: AVAudioPlayer?
  private var playingVoiceMsgId: String?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let methodChannel = FlutterMethodChannel(
      name: "com.drimlink.ble/methods",
      binaryMessenger: registrar.messenger()
    )
    let eventChannel = FlutterEventChannel(
      name: "com.drimlink.ble/events",
      binaryMessenger: registrar.messenger()
    )
    let instance = DrimLinkBlePlugin()
    registrar.addMethodCallDelegate(instance, channel: methodChannel)
    eventChannel.setStreamHandler(instance)
    registrar.register(
      DrimNativeTabBarFactory(messenger: registrar.messenger()),
      withId: "com.drimlink.ble/tab_bar"
    )
    UNUserNotificationCenter.current().delegate = instance
  }

  public override init() {
    super.init()
    restorePersistedConfig()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleAppWillTerminate),
      name: UIApplication.willTerminateNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleAppDidEnterBackground),
      name: UIApplication.didEnterBackgroundNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleAppWillEnterForeground),
      name: UIApplication.willEnterForegroundNotification,
      object: nil
    )
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
    endBackgroundExecutionLease()
  }

  @objc private func handleAppDidEnterBackground() {
    guard shouldRunDualRole else { return }
    extendBackgroundExecutionLease(reason: "enterBackground", duration: 14.0)
    // Pause foreground-only AWDL sockets while locked; CoreBluetooth Dual-Role stays live in background!
    if wifiBurstActive {
      stopWifiBurstInternal(keepDesired: true)
    }
    if centralManager?.state == .poweredOn {
      startScanningIfReady()
    }
    if let pm = peripheralManager, pm.state == .poweredOn, !pm.isAdvertising {
      setupGattAndAdvertiseIfReady()
    }
  }

  @objc private func handleAppWillEnterForeground() {
    UIApplication.shared.applicationIconBadgeNumber = 0
    UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    guard shouldRunDualRole else { return }
    if centralManager?.state == .poweredOn {
      startScanningIfReady()
      syncConnectedPeersInternal()
    }
    if let pm = peripheralManager, pm.state == .poweredOn, !pm.isAdvertising {
      setupGattAndAdvertiseIfReady()
    }
    if wifiBurstDesired && !wifiBurstActive && !localUserId.isEmpty {
      startWifiBurstInternal(userId: localUserId)
    }
  }

  private func extendBackgroundExecutionLease(reason: String, duration: TimeInterval = 14.0) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      guard UIApplication.shared.applicationState != .active else { return }

      if self.bgTaskId == .invalid {
        self.bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "com.drimlink.ble.\(reason)") { [weak self] in
          self?.endBackgroundExecutionLease()
        }
      }
      self.bgTaskReleaseWork?.cancel()
      let work = DispatchWorkItem { [weak self] in
        self?.endBackgroundExecutionLease()
      }
      self.bgTaskReleaseWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
  }

  private func endBackgroundExecutionLease() {
    bgTaskReleaseWork?.cancel()
    bgTaskReleaseWork = nil
    if bgTaskId != .invalid {
      let task = bgTaskId
      bgTaskId = .invalid
      UIApplication.shared.endBackgroundTask(task)
    }
  }

  @objc private func handleAppWillTerminate() {
    stopHeartbeat()
    peripheralManager?.stopAdvertising()
    peripheralManager?.removeAllServices()
    gattServiceAdded = false
    stopWifiBurstInternal()
    centralManager?.stopScan()
    for (_, p) in peripherals where p.state == .connected || p.state == .connecting {
      centralManager?.cancelPeripheralConnection(p)
    }
  }

  // MARK: - Persistence for CoreBluetooth State Restoration

  private func persistConfig() {
    let defaults = UserDefaults.standard
    defaults.set(localUserId, forKey: Self.kDefaultsUserId)
    defaults.set(serviceUUID?.uuidString, forKey: Self.kDefaultsServiceUuid)
    defaults.set(ingressCharUUID?.uuidString, forKey: Self.kDefaultsIngressUuid)
    defaults.set(identityCharUUID?.uuidString, forKey: Self.kDefaultsIdentityUuid)
    defaults.set(shouldRunDualRole, forKey: Self.kDefaultsShouldRun)
  }

  private func restorePersistedConfig() {
    let defaults = UserDefaults.standard
    if let uid = defaults.string(forKey: Self.kDefaultsUserId), !uid.isEmpty {
      localUserId = uid.lowercased()
    }
    if let s = defaults.string(forKey: Self.kDefaultsServiceUuid), !s.isEmpty {
      serviceUUID = CBUUID(string: s)
    }
    if let i = defaults.string(forKey: Self.kDefaultsIngressUuid), !i.isEmpty {
      ingressCharUUID = CBUUID(string: i)
    }
    if let id = defaults.string(forKey: Self.kDefaultsIdentityUuid), !id.isEmpty {
      identityCharUUID = CBUUID(string: id)
    }
    shouldRunDualRole = defaults.bool(forKey: Self.kDefaultsShouldRun)
  }

  // MARK: - FlutterStreamHandler

  public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    emitAdapterState()
    if let tap = pendingNotificationTap {
      pendingNotificationTap = nil
      emitEvent(tap)
    }
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }

  private func emitEvent(_ payload: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(payload)
    }
  }

  private func emitAdapterState() {
    let centralState = stateString(centralManager?.state)
    let peripheralState = stateString(peripheralManager?.state)
    let isScanning = centralManager?.isScanning ?? false
    let isAdvertising = peripheralManager?.isAdvertising ?? false
    emitEvent([
      "type": "stateChanged",
      "centralState": centralState,
      "peripheralState": peripheralState,
      "isScanning": isScanning,
      "isAdvertising": isAdvertising
    ])
  }

  // MARK: - Heartbeat Timer

  private func startHeartbeat() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.heartbeatTimer?.invalidate()
      self.heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
        self?.syncConnectedPeersInternal()
      }
    }
  }

  private func stopHeartbeat() {
    DispatchQueue.main.async { [weak self] in
      self?.heartbeatTimer?.invalidate()
      self?.heartbeatTimer = nil
    }
  }

  private func syncConnectedPeersInternal() {
    guard shouldRunDualRole else { return }
    if let cm = centralManager, cm.state == .poweredOn, let sUUID = serviceUUID {
      let connected = cm.retrieveConnectedPeripherals(withServices: [sUUID])
      for p in connected {
        let pId = p.identifier.uuidString
        peripherals[pId] = p
        p.delegate = self
        if activeBatchJobs[pId] != nil {
          continue
        }
        // Perform a LIVE GATT liveness ping instead of blindly trusting iOS Continuity ACL cache
        if p.state == .connected, let idChar = discoveredIdentityChars[pId] {
          p.readValue(for: idChar)
        } else if pendingPrepares[pId] == nil {
          connectAndPreparePeripheral(peripheralId: pId) { _ in }
        }
      }
      if !cm.isScanning {
        startScanningIfReady()
      }
    }
    if let pm = peripheralManager, pm.state == .poweredOn, !pm.isAdvertising {
      setupGattAndAdvertiseIfReady()
    }
  }

  // MARK: - MethodChannel

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startDualRole":
      guard let args = call.arguments as? [String: Any],
            let userId = args["userId"] as? String,
            let serviceStr = args["serviceUuid"] as? String,
            let ingressStr = args["ingressCharUuid"] as? String,
            let identityStr = args["identityCharUuid"] as? String
      else {
        result(FlutterError(code: "INVALID_ARGS", message: "Missing startDualRole parameters", details: nil))
        return
      }
      self.localUserId = userId.lowercased()
      self.serviceUUID = CBUUID(string: serviceStr)
      self.ingressCharUUID = CBUUID(string: ingressStr)
      self.identityCharUUID = CBUUID(string: identityStr)
      self.shouldRunDualRole = true
      persistConfig()

      if centralManager == nil {
        centralManager = CBCentralManager(
          delegate: self,
          queue: nil,
          options: [CBCentralManagerOptionRestoreIdentifierKey: Self.kCentralRestoreId]
        )
      } else if centralManager?.state == .poweredOn {
        startScanningIfReady()
      }

      if peripheralManager == nil {
        peripheralManager = CBPeripheralManager(
          delegate: self,
          queue: nil,
          options: [CBPeripheralManagerOptionRestoreIdentifierKey: Self.kPeripheralRestoreId]
        )
      } else if peripheralManager?.state == .poweredOn {
        setupGattAndAdvertiseIfReady()
      }

      startHeartbeat()
      emitAdapterState()
      result(true)

    case "stopDualRole":
      shouldRunDualRole = false
      persistConfig()
      stopHeartbeat()
      centralManager?.stopScan()
      peripheralManager?.stopAdvertising()
      peripheralManager?.removeAllServices()
      gattServiceAdded = false
      for (_, p) in peripherals where p.state == .connected || p.state == .connecting {
        centralManager?.cancelPeripheralConnection(p)
      }
      discoveredIngressChars.removeAll()
      discoveredIdentityChars.removeAll()
      // Every job must be answered, otherwise Dart keeps waiting for it.
      let unfinished = activeBatchJobs.values
      activeBatchJobs.removeAll()
      unfinished.forEach { $0.completion(makeError("BLE stopped")) }
      stopWifiBurstInternal()
      emitAdapterState()
      result(true)
      // Lets iOS suspend the app right away when it is no longer on screen.
      DispatchQueue.main.async { [weak self] in self?.endBackgroundExecutionLease() }

    case "refreshScan":
      if shouldRunDualRole, centralManager?.state == .poweredOn {
        centralManager?.stopScan()
        startScanningIfReady()
      }
      if shouldRunDualRole, peripheralManager?.state == .poweredOn, !(peripheralManager?.isAdvertising ?? false) {
        setupGattAndAdvertiseIfReady()
      }
      syncConnectedPeersInternal()
      emitAdapterState()
      result(true)

    case "syncConnectedPeers":
      syncConnectedPeersInternal()
      result(true)

    case "connectAndPrepare":
      guard let args = call.arguments as? [String: Any],
            let peripheralId = args["peripheralId"] as? String
      else {
        result(FlutterError(code: "INVALID_ARGS", message: "Missing peripheralId", details: nil))
        return
      }
      connectAndPreparePeripheral(peripheralId: peripheralId) { outcome in
        DispatchQueue.main.async {
          switch outcome {
          case .success(let info):
            result(info)
          case .failure(let err):
            result(FlutterError(code: "CONNECT_FAILED", message: err.localizedDescription, details: nil))
          }
        }
      }

    case "writeChunk":
      guard let args = call.arguments as? [String: Any],
            let peripheralId = args["peripheralId"] as? String,
            let typedBytes = args["bytes"] as? FlutterStandardTypedData
      else {
        result(FlutterError(code: "INVALID_ARGS", message: "Missing peripheralId or bytes", details: nil))
        return
      }
      let withResponse = (args["withResponse"] as? Bool) ?? true
      writeSingleChunk(peripheralId: peripheralId, data: typedBytes.data, withResponse: withResponse) { err in
        DispatchQueue.main.async {
          if let err = err {
            result(FlutterError(code: "WRITE_FAILED", message: err.localizedDescription, details: nil))
          } else {
            result(true)
          }
        }
      }

    case "writeChunksBatch":
      guard let args = call.arguments as? [String: Any],
            let peripheralId = args["peripheralId"] as? String,
            let rawList = args["chunks"] as? [FlutterStandardTypedData],
            !rawList.isEmpty
      else {
        result(FlutterError(code: "INVALID_ARGS", message: "Missing peripheralId or chunks", details: nil))
        return
      }
      let dataChunks = rawList.map { $0.data }
      writeChunksBatch(peripheralId: peripheralId, chunks: dataChunks) { err in
        DispatchQueue.main.async {
          if let err = err {
            result(FlutterError(code: "BATCH_WRITE_FAILED", message: err.localizedDescription, details: nil))
          } else {
            result(true)
          }
        }
      }

    // MARK: - Local Notifications

    case "requestNotificationPermission":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
        DispatchQueue.main.async {
          result(granted)
        }
      }

    case "showLocalNotification":
      guard let args = call.arguments as? [String: Any],
            let id = args["id"] as? String,
            let title = args["title"] as? String,
            let body = args["body"] as? String
      else {
        result(false)
        return
      }
      let convId = (args["conversationId"] as? String) ?? ""
      let isGroup = (args["isGroup"] as? Bool) ?? false
      let isSos = (args["isSos"] as? Bool) ?? false
      let senderName = (args["senderName"] as? String) ?? title
      let senderId = (args["senderId"] as? String) ?? convId
      let soundName = (args["soundName"] as? String) ?? "default"
      let avatarData = (args["avatarPng"] as? FlutterStandardTypedData)?.data

      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      if !isSos && soundName == "silent" {
        content.sound = nil
      } else if soundName != "default" && soundName != "silent",
                Bundle.main.path(forResource: soundName, ofType: "wav") != nil {
        content.sound = UNNotificationSound(named: UNNotificationSoundName("\(soundName).wav"))
      } else {
        content.sound = .default
      }
      if !convId.isEmpty {
        content.threadIdentifier = convId
      }
      if #available(iOS 15.0, *) {
        content.interruptionLevel = isSos ? .timeSensitive : .active
      }
      content.userInfo = [
        "conversationId": convId,
        "isGroup": isGroup,
        "isSos": isSos
      ]
      if isSos {
        AudioServicesPlayAlertSound(kSystemSoundID_Vibrate)
      }

      var finalContent: UNNotificationContent = content
      if let imgData = avatarData, !imgData.isEmpty {
        // Check if this signed bundle carries Apple's Communication Notifications entitlement
        // (available with paid Apple Developer profiles; absent on free Apple ID Sideloadly).
        var hasCommEntitlement = false
        if let provPath = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision"),
           let provBytes = try? Data(contentsOf: URL(fileURLWithPath: provPath)),
           let provText = String(data: provBytes, encoding: .isoLatin1),
           provText.contains("com.apple.developer.usernotifications.communication") {
          hasCommEntitlement = true
        }

        if !hasCommEntitlement {
          // On free Apple ID / Sideloadly, attach the framed avatar PNG directly so
          // the notification banner still displays the friend's circular photo + frame.
          let tmpUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl_notif_\(UUID().uuidString).png")
          if (try? imgData.write(to: tmpUrl, options: .atomic)) != nil,
             let attachment = try? UNNotificationAttachment(
               identifier: "avatar",
               url: tmpUrl,
               options: [UNNotificationAttachmentOptionsTypeHintKey: "public.png"]
             ) {
            content.attachments = [attachment]
          }
        }

        if #available(iOS 15.0, *) {
          let handle = INPersonHandle(value: senderId.isEmpty ? id : senderId, type: .unknown)
          let avatarImage = INImage(imageData: imgData)
          let sender = INPerson(
            personHandle: handle,
            nameComponents: nil,
            displayName: senderName,
            image: avatarImage,
            contactIdentifier: nil,
            customIdentifier: senderId.isEmpty ? id : senderId,
            isMe: false,
            suggestionType: .none
          )
          let intent = INSendMessageIntent(
            recipients: nil,
            outgoingMessageType: .outgoingMessageText,
            content: body,
            speakableGroupName: isGroup ? INSpeakableString(spokenPhrase: title) : nil,
            conversationIdentifier: convId.isEmpty ? id : convId,
            serviceName: "DrimLink",
            sender: sender,
            attachments: nil
          )
          if isGroup {
            intent.setImage(avatarImage, forParameterNamed: \.speakableGroupName)
          } else {
            intent.setImage(avatarImage, forParameterNamed: \.sender)
          }
          let interaction = INInteraction(intent: intent, response: nil)
          interaction.direction = .incoming
          interaction.donate(completion: nil)
          if let updated = try? content.updating(from: intent) {
            finalContent = updated
          }
        }
      }

      let req = UNNotificationRequest(identifier: "dl-\(id)", content: finalContent, trigger: nil)
      UNUserNotificationCenter.current().add(req) { error in
        DispatchQueue.main.async {
          result(error == nil)
        }
      }

    case "previewNotificationSound":
      let args = call.arguments as? [String: Any]
      let soundName = (args?["soundName"] as? String) ?? "default"
      if soundName == "silent" {
        soundPreviewPlayer?.stop()
        result(true)
        return
      }
      if soundName == "default" {
        AudioServicesPlaySystemSound(1007)
        result(true)
        return
      }
      let url = Bundle.main.url(forResource: soundName, withExtension: "wav")
        ?? Bundle.main.url(
          forResource: "Frameworks/App.framework/flutter_assets/assets/sounds/\(soundName)",
          withExtension: "wav"
        )
      if let soundUrl = url {
        do {
          let session = AVAudioSession.sharedInstance()
          try? session.setCategory(.ambient, options: [.mixWithOthers])
          try? session.setActive(true)
          let player = try AVAudioPlayer(contentsOf: soundUrl)
          soundPreviewPlayer = player
          player.prepareToPlay()
          player.play()
          result(true)
        } catch {
          AudioServicesPlaySystemSound(1007)
          result(false)
        }
      } else {
        AudioServicesPlaySystemSound(1007)
        result(false)
      }

    case "getBatteryLevel":
      UIDevice.current.isBatteryMonitoringEnabled = true
      let level = UIDevice.current.batteryLevel
      result(level < 0 ? nil : Int((level * 100).rounded()))

    case "isAppInForeground":
      let active = UIApplication.shared.applicationState == .active
      result(active)

    // MARK: - Custom Photo Library Picker & Media Utilities

    case "requestPhotoPermission":
      PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
        DispatchQueue.main.async {
          switch status {
          case .authorized:
            result("authorized")
          case .limited:
            result("limited")
          case .restricted:
            result("restricted")
          case .denied, .notDetermined:
            fallthrough
          @unknown default:
            result("denied")
          }
        }
      }

    case "listPhotos":
      let args = (call.arguments as? [String: Any]) ?? [:]
      let offset = max(0, (args["offset"] as? Int) ?? 0)
      let limit = max(1, min(120, (args["limit"] as? Int) ?? 60))
      DispatchQueue.global(qos: .userInitiated).async {
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let assets = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        var list: [[String: Any]] = []
        let total = assets.count
        if offset < total {
          let end = min(offset + limit, total)
          for idx in offset..<end {
            let asset = assets.object(at: idx)
            let tsMs = Int((asset.creationDate?.timeIntervalSince1970 ?? 0) * 1000)
            list.append([
              "id": asset.localIdentifier,
              "width": asset.pixelWidth,
              "height": asset.pixelHeight,
              "createdAtMs": tsMs
            ])
          }
        }
        DispatchQueue.main.async {
          result(list)
        }
      }

    case "getPhotoThumbnail":
      guard let args = call.arguments as? [String: Any],
            let id = args["id"] as? String
      else {
        result(nil)
        return
      }
      let width = max(64, (args["width"] as? Int) ?? 220)
      let height = max(64, (args["height"] as? Int) ?? 220)
      fetchPhotoData(id: id, targetSize: CGSize(width: width, height: height), maxDimension: max(width, height), quality: 0.72, result: result)

    case "getPhotoCompressed":
      guard let args = call.arguments as? [String: Any],
            let id = args["id"] as? String
      else {
        result(nil)
        return
      }
      let maxDim = max(120, (args["maxDimension"] as? Int) ?? 420)
      let qualityInt = max(15, min(95, (args["quality"] as? Int) ?? 48))
      let quality = CGFloat(qualityInt) / 100.0
      fetchPhotoData(id: id, targetSize: CGSize(width: maxDim, height: maxDim), maxDimension: maxDim, quality: quality, result: result)

    case "compressImageBytes":
      guard let args = call.arguments as? [String: Any],
            let typed = args["bytes"] as? FlutterStandardTypedData
      else {
        result(nil)
        return
      }
      let maxDim = max(64, (args["maxDimension"] as? Int) ?? 180)
      let qualityInt = max(15, min(95, (args["quality"] as? Int) ?? 68))
      let quality = CGFloat(qualityInt) / 100.0
      DispatchQueue.global(qos: .userInitiated).async {
        guard let image = UIImage(data: typed.data),
              let jpeg = self.resizeAndEncodeJpeg(image: image, maxDimension: CGFloat(maxDim), quality: quality)
        else {
          DispatchQueue.main.async { result(nil) }
          return
        }
        DispatchQueue.main.async {
          result(FlutterStandardTypedData(bytes: jpeg))
        }
      }

    case "saveImageToGallery":
      guard let args = call.arguments as? [String: Any],
            let typed = args["bytes"] as? FlutterStandardTypedData,
            let image = UIImage(data: typed.data)
      else {
        result(false)
        return
      }
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
        guard status == .authorized || status == .limited else {
          DispatchQueue.main.async { result(false) }
          return
        }
        PHPhotoLibrary.shared().performChanges({
          PHAssetChangeRequest.creationRequestForAsset(from: image)
        }) { success, _ in
          DispatchQueue.main.async {
            result(success)
          }
        }
      }

    case "shareImage":
      guard let args = call.arguments as? [String: Any],
            let typed = args["bytes"] as? FlutterStandardTypedData
      else {
        result(false)
        return
      }
      let fileName = (args["fileName"] as? String) ?? "drimlink_qr.png"
      let text = args["text"] as? String
      let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(fileName)
      do {
        try typed.data.write(to: tempURL, options: .atomic)
      } catch {
        result(false)
        return
      }
      DispatchQueue.main.async {
        guard let topVC = self.findTopViewController() else {
          result(false)
          return
        }
        var items: [Any] = [tempURL]
        if let text = text, !text.isEmpty {
          items.append(text)
        }
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
          pop.sourceView = topVC.view
          pop.sourceRect = CGRect(x: topVC.view.bounds.midX, y: topVC.view.bounds.midY, width: 1, height: 1)
          pop.permittedArrowDirections = []
        }
        topVC.present(activity, animated: true) {
          result(true)
        }
      }

    case "scanQrFromImageBytes":
      guard let args = call.arguments as? [String: Any],
            let typed = args["bytes"] as? FlutterStandardTypedData
      else {
        result(nil)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        var found: String?
        if let ciImage = CIImage(data: typed.data),
           let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        {
          let features = detector.features(in: ciImage)
          for f in features {
            if let qr = f as? CIQRCodeFeature, let msg = qr.messageString, !msg.isEmpty {
              found = msg
              break
            }
          }
        }
        DispatchQueue.main.async {
          result(found)
        }
      }

    case "getUiPreferences":
      result([
        "reduceTransparency": UIAccessibility.isReduceTransparencyEnabled,
        "reduceMotion": UIAccessibility.isReduceMotionEnabled,
      ])

    // MARK: - P2P Wi-Fi Burst (MultipeerConnectivity AWDL)

    case "startWifiBurst":
      guard let args = call.arguments as? [String: Any],
            let userId = (args["userId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            !userId.isEmpty
      else {
        result(false)
        return
      }
      wifiBurstDesired = true
      if UIApplication.shared.applicationState == .active {
        startWifiBurstInternal(userId: userId)
      }
      result(true)

    case "stopWifiBurst":
      wifiBurstDesired = false
      stopWifiBurstInternal(keepDesired: false)
      result(true)

    case "sendWifiBurst":
      guard let args = call.arguments as? [String: Any],
            let targetUserId = (args["targetUserId"] as? String)?.lowercased(),
            let typed = args["bytes"] as? FlutterStandardTypedData
      else {
        result(false)
        return
      }
      // Run MCSession.send off the main thread so AWDL never freezes UI or stalls BLE
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        let ok = self?.sendWifiBurstInternal(targetUserId: targetUserId, data: typed.data) ?? false
        DispatchQueue.main.async {
          result(ok)
        }
      }

    // MARK: - Offline Voice Messages (AVFoundation)

    case "startVoiceRecord":
      startVoiceRecordInternal(result: result)

    case "stopVoiceRecord":
      stopVoiceRecordInternal(result: result)

    case "cancelVoiceRecord":
      cancelVoiceRecordInternal()
      result(true)

    case "playVoiceBytes":
      guard let args = call.arguments as? [String: Any],
            let typed = args["bytes"] as? FlutterStandardTypedData
      else {
        result(false)
        return
      }
      let msgId = (args["msgId"] as? String)?.lowercased() ?? ""
      result(playVoiceBytesInternal(data: typed.data, msgId: msgId))

    case "stopVoicePlayback":
      stopVoicePlaybackInternal(emitEnded: true)
      result(true)

    // MARK: - Native Biometric App Lock (Face ID / Touch ID / Passcode) & Text File Share

    case "canAuthenticateBiometrics":
      let context = LAContext()
      var authErr: NSError?
      let ok = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authErr)
      result(ok)

    case "authenticateBiometrics":
      let args = (call.arguments as? [String: Any]) ?? [:]
      let reason = (args["reason"] as? String) ?? "Unlock DrimLink"
      let context = LAContext()
      var authErr: NSError?
      guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authErr) else {
        result(false)
        return
      }
      context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
        DispatchQueue.main.async {
          result(success)
        }
      }

    case "shareTextFile":
      guard let args = call.arguments as? [String: Any],
            let content = args["content"] as? String
      else {
        result(false)
        return
      }
      let fileName = (args["fileName"] as? String) ?? "drimlink_backup.drim"
      let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(fileName)
      do {
        try content.write(to: tempURL, atomically: true, encoding: .utf8)
      } catch {
        result(false)
        return
      }
      DispatchQueue.main.async {
        guard let topVC = self.findTopViewController() else {
          result(false)
          return
        }
        let activity = UIActivityViewController(activityItems: [tempURL], applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
          pop.sourceView = topVC.view
          pop.sourceRect = CGRect(x: topVC.view.bounds.midX, y: topVC.view.bounds.midY, width: 1, height: 1)
          pop.permittedArrowDirections = []
        }
        topVC.present(activity, animated: true) {
          result(true)
        }
      }

    // MARK: - First-Launch Permissions Status & Requests

    case "getPermissionsStatus":
      let btStatus: String = {
        switch CBManager.authorization {
        case .allowedAlways: return "granted"
        case .denied, .restricted: return "denied"
        case .notDetermined: return "notDetermined"
        @unknown default: return "notDetermined"
        }
      }()
      let photoStatus: String = {
        let s = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        switch s {
        case .authorized, .limited: return "granted"
        case .denied, .restricted: return "denied"
        case .notDetermined: return "notDetermined"
        @unknown default: return "notDetermined"
        }
      }()
      let camStatus: String = {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return "granted"
        case .denied, .restricted: return "denied"
        case .notDetermined: return "notDetermined"
        @unknown default: return "notDetermined"
        }
      }()
      let micStatus: String = {
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: return "granted"
        case .denied: return "denied"
        case .undetermined: return "notDetermined"
        @unknown default: return "notDetermined"
        }
      }()
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        let notifStatus: String
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: notifStatus = "granted"
        case .denied: notifStatus = "denied"
        case .notDetermined: notifStatus = "notDetermined"
        @unknown default: notifStatus = "notDetermined"
        }
        DispatchQueue.main.async {
          result([
            "bluetooth": btStatus,
            "notifications": notifStatus,
            "photos": photoStatus,
            "camera": camStatus,
            "microphone": micStatus
          ])
        }
      }

    case "requestBluetoothPermission":
      let auth = CBManager.authorization
      if auth == .allowedAlways {
        result("granted")
        return
      }
      if auth == .denied || auth == .restricted {
        result("denied")
        return
      }
      pendingBtPermissionResults.append(result)
      // Instantiate CBCentralManager WITH RestoreIdentifierKey so first-launch setup
      // preserves CoreBluetooth background state restoration when startDualRole runs later.
      if centralManager == nil {
        centralManager = CBCentralManager(
          delegate: self,
          queue: nil,
          options: [
            CBCentralManagerOptionRestoreIdentifierKey: Self.kCentralRestoreId,
            CBCentralManagerOptionShowPowerAlertKey: true
          ]
        )
      }
      if pendingBtPermTimer == nil {
        let fallback = DispatchWorkItem { [weak self] in
          self?.finishBtPermissionCallbacksIfResolved(force: true)
        }
        pendingBtPermTimer = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 15.0, execute: fallback)
      }

    case "requestCameraPermission":
      let current = AVCaptureDevice.authorizationStatus(for: .video)
      if current == .authorized {
        result("granted")
        return
      }
      if current == .denied || current == .restricted {
        result("denied")
        return
      }
      AVCaptureDevice.requestAccess(for: .video) { granted in
        DispatchQueue.main.async {
          result(granted ? "granted" : "denied")
        }
      }

    case "requestMicrophonePermission":
      let current = AVAudioSession.sharedInstance().recordPermission
      if current == .granted {
        result("granted")
        return
      }
      if current == .denied {
        result("denied")
        return
      }
      AVAudioSession.sharedInstance().requestRecordPermission { granted in
        DispatchQueue.main.async {
          result(granted ? "granted" : "denied")
        }
      }

    case "openAppSettings":
      DispatchQueue.main.async {
        guard let url = URL(string: UIApplication.openSettingsURLString),
              UIApplication.shared.canOpenURL(url)
        else {
          result(false)
          return
        }
        UIApplication.shared.open(url, options: [:]) { ok in
          result(ok)
        }
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - UNUserNotificationCenterDelegate

  public func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let isSos = (notification.request.content.userInfo["isSos"] as? Bool) ?? false
    if isSos || UIApplication.shared.applicationState != .active {
      completionHandler([.banner, .list, .sound, .badge])
    } else {
      completionHandler([])
    }
  }

  public func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    let convId = (info["conversationId"] as? String) ?? ""
    let isGroup = (info["isGroup"] as? Bool) ?? false
    if !convId.isEmpty {
      let payload: [String: Any] = [
        "type": "notificationTapped",
        "conversationId": convId,
        "isGroup": isGroup
      ]
      if eventSink != nil {
        emitEvent(payload)
      } else {
        pendingNotificationTap = payload
      }
    }
    completionHandler()
  }

  // MARK: - Photo Library Helpers

  private func fetchPhotoData(
    id: String,
    targetSize: CGSize,
    maxDimension: Int,
    quality: CGFloat,
    result: @escaping FlutterResult
  ) {
    let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
    guard let asset = fetched.firstObject else {
      result(nil)
      return
    }
    let options = PHImageRequestOptions()
    options.deliveryMode = .highQualityFormat
    options.resizeMode = .fast
    options.isNetworkAccessAllowed = true
    options.isSynchronous = false

    var didFinish = false
    let finishOnce: (FlutterStandardTypedData?) -> Void = { data in
      if didFinish { return }
      didFinish = true
      DispatchQueue.main.async {
        result(data)
      }
    }

    PHImageManager.default().requestImage(
      for: asset,
      targetSize: targetSize,
      contentMode: .aspectFill,
      options: options
    ) { [weak self] image, info in
      let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
      if isDegraded { return }
      guard let self = self, let img = image else {
        finishOnce(nil)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        if let jpeg = self.resizeAndEncodeJpeg(image: img, maxDimension: CGFloat(maxDimension), quality: quality) {
          finishOnce(FlutterStandardTypedData(bytes: jpeg))
        } else {
          finishOnce(nil)
        }
      }
    }
  }

  private func resizeAndEncodeJpeg(image: UIImage, maxDimension: CGFloat, quality: CGFloat) -> Data? {
    let w = image.size.width
    let h = image.size.height
    guard w > 0 && h > 0 else { return nil }
    let longest = max(w, h)
    let scale = longest > maxDimension ? (maxDimension / longest) : 1.0
    let targetSize = CGSize(width: max(1, round(w * scale)), height: max(1, round(h * scale)))

    let format = UIGraphicsImageRendererFormat()
    format.scale = 1.0
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
    let drawn = renderer.image { _ in
      image.draw(in: CGRect(origin: .zero, size: targetSize))
    }
    return drawn.jpegData(compressionQuality: quality)
  }

  private func findTopViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  // MARK: - Peripheral Role (Advertising + GATT Server + State Restoration)

  public func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
    restorePersistedConfig()
    extendBackgroundExecutionLease(reason: "peripheralRestore", duration: 14.0)
    if let services = dict[CBPeripheralManagerRestoredStateServicesKey] as? [CBMutableService] {
      for s in services where s.uuid == serviceUUID {
        gattServiceAdded = true
        for c in s.characteristics ?? [] {
          if let mc = c as? CBMutableCharacteristic {
            if mc.uuid == ingressCharUUID { ingressCharacteristic = mc }
            if mc.uuid == identityCharUUID { identityCharacteristic = mc }
          }
        }
      }
    }
    if shouldRunDualRole && peripheral.state == .poweredOn && !peripheral.isAdvertising {
      setupGattAndAdvertiseIfReady()
    }
    emitAdapterState()
  }

  public func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
    if peripheral.state == .poweredOn && shouldRunDualRole {
      setupGattAndAdvertiseIfReady()
      startHeartbeat()
    } else if peripheral.state != .poweredOn {
      gattServiceAdded = false
    }
    emitAdapterState()
  }

  private func setupGattAndAdvertiseIfReady() {
    guard let pm = peripheralManager,
          pm.state == .poweredOn,
          shouldRunDualRole,
          let sUUID = serviceUUID,
          let inUUID = ingressCharUUID,
          let idUUID = identityCharUUID
    else { return }

    if !gattServiceAdded {
      let ingress = CBMutableCharacteristic(
        type: inUUID,
        properties: [.write, .writeWithoutResponse],
        value: nil,
        permissions: [.writeable]
      )
      let identity = CBMutableCharacteristic(
        type: idUUID,
        properties: [.read],
        value: nil,
        permissions: [.readable]
      )
      let service = CBMutableService(type: sUUID, primary: true)
      service.characteristics = [ingress, identity]

      self.ingressCharacteristic = ingress
      self.identityCharacteristic = identity
      pm.removeAllServices()
      pm.add(service)
    } else {
      startAdvertisingService()
    }
  }

  public func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
    if let error = error {
      emitEvent([
        "type": "error",
        "source": "peripheralAddService",
        "message": error.localizedDescription
      ])
      return
    }
    gattServiceAdded = true
    startAdvertisingService()
  }

  private func startAdvertisingService() {
    guard let pm = peripheralManager,
          pm.state == .poweredOn,
          let sUUID = serviceUUID
    else { return }

    if pm.isAdvertising {
      pm.stopAdvertising()
    }
    let advName = "DL-\(localUserId)"
    pm.startAdvertising([
      CBAdvertisementDataServiceUUIDsKey: [sUUID],
      CBAdvertisementDataLocalNameKey: advName
    ])
  }

  public func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
    if let error = error {
      emitEvent([
        "type": "error",
        "source": "peripheralAdvertise",
        "message": error.localizedDescription
      ])
    }
    emitAdapterState()
  }

  public func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
    guard request.characteristic.uuid == identityCharUUID else {
      peripheral.respond(to: request, withResult: .attributeNotFound)
      return
    }
    let identityData = Data("DL:\(localUserId)".utf8)
    if request.offset > identityData.count {
      peripheral.respond(to: request, withResult: .invalidOffset)
      return
    }
    request.value = identityData.subdata(in: request.offset..<identityData.count)
    peripheral.respond(to: request, withResult: .success)
  }

  public func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
    guard let first = requests.first else { return }
    extendBackgroundExecutionLease(reason: "didReceiveWrite", duration: 15.0)
    for req in requests {
      if req.characteristic.uuid == ingressCharUUID, let payload = req.value, !payload.isEmpty {
        let centralId = req.central.identifier.uuidString
        if let knownUid = discoveredPeerUserIds[centralId] {
          emitEvent([
            "type": "peerDiscovered",
            "peripheralId": centralId,
            "userId": knownUid,
            "advName": "",
            "rssi": -55
          ])
        }
        emitEvent([
          "type": "chunkReceived",
          "peripheralId": centralId,
          "bytes": FlutterStandardTypedData(bytes: payload)
        ])
      }
    }
    peripheral.respond(to: first, withResult: .success)
  }

  // MARK: - Central Role (Scanning + High-Throughput GATT Client + State Restoration)

  public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
    restorePersistedConfig()
    extendBackgroundExecutionLease(reason: "centralRestore", duration: 14.0)
    if let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] {
      for p in restored {
        let pId = p.identifier.uuidString
        peripherals[pId] = p
        p.delegate = self
        if p.state == .connected {
          centralConnectedIds.insert(pId)
          if let sUUID = serviceUUID {
            p.discoverServices([sUUID])
          }
        }
      }
    }
    if shouldRunDualRole && central.state == .poweredOn && !central.isScanning {
      startScanningIfReady()
    }
    emitAdapterState()
  }

  public func centralManagerDidUpdateState(_ central: CBCentralManager) {
    finishBtPermissionCallbacksIfResolved(force: false)
    if central.state == .poweredOn && shouldRunDualRole {
      startScanningIfReady()
      startHeartbeat()
      syncConnectedPeersInternal()
    }
    emitAdapterState()
  }

  private func finishBtPermissionCallbacksIfResolved(force: Bool) {
    let auth = CBManager.authorization
    if !force && auth == .notDetermined { return }
    pendingBtPermTimer?.cancel()
    pendingBtPermTimer = nil
    guard !pendingBtPermissionResults.isEmpty else { return }
    let callbacks = pendingBtPermissionResults
    pendingBtPermissionResults.removeAll()
    let status: String
    switch auth {
    case .allowedAlways: status = "granted"
    case .denied, .restricted: status = "denied"
    default: status = "notDetermined"
    }
    DispatchQueue.main.async {
      for cb in callbacks {
        cb(status)
      }
    }
  }

  private func startScanningIfReady() {
    guard let cm = centralManager,
          cm.state == .poweredOn,
          shouldRunDualRole,
          let sUUID = serviceUUID
    else { return }

    let allowDupes = UIApplication.shared.applicationState == .active
    cm.scanForPeripherals(
      withServices: [sUUID],
      options: [CBCentralManagerScanOptionAllowDuplicatesKey: allowDupes]
    )
    emitAdapterState()
  }

  public func centralManager(
    _ central: CBCentralManager,
    didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any],
    rssi RSSI: NSNumber
  ) {
    let pId = peripheral.identifier.uuidString
    peripherals[pId] = peripheral
    peripheral.delegate = self
    extendBackgroundExecutionLease(reason: "didDiscover", duration: 12.0)

    let advName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
    if let parsedUserId = parseUserId(fromAdvName: advName) {
      discoveredPeerUserIds[pId] = parsedUserId
    } else if let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              let parsedFromMfg = parseUserId(fromManufacturerData: mfgData)
    {
      discoveredPeerUserIds[pId] = parsedFromMfg
    }

    let now = Date().timeIntervalSince1970
    let lastEmit = lastDiscoveryEmitAt[pId] ?? 0
    let knownUserId = discoveredPeerUserIds[pId]

    if now - lastEmit >= 0.6 || (knownUserId == nil) {
      lastDiscoveryEmitAt[pId] = now
      emitEvent([
        "type": "peerDiscovered",
        "peripheralId": pId,
        "userId": knownUserId as Any,
        "advName": advName,
        "rssi": RSSI.intValue
      ])
    }

    // When iOS strips LocalName during screen lock, probe Identity Characteristic (D71A0003) with a 4s cooldown
    let lastProbe = lastIdentityProbeAt[pId] ?? 0
    if knownUserId == nil && pendingPrepares[pId] == nil && (now - lastProbe >= 4.0) {
      lastIdentityProbeAt[pId] = now
      connectAndPreparePeripheral(peripheralId: pId) { _ in }
    }
  }

  private func parseUserId(fromAdvName name: String) -> String? {
    if (name.hasPrefix("DL-") || name.hasPrefix("DL:")) && name.count > 3 {
      return String(name.dropFirst(3)).lowercased()
    }
    return nil
  }

  private func parseUserId(fromManufacturerData data: Data) -> String? {
    guard data.count > 5 else { return nil }
    let bytes = [UInt8](data)
    if bytes[0] == Self.kManufacturerCompanyId[0] && bytes[1] == Self.kManufacturerCompanyId[1] {
      let payload = Data(bytes.dropFirst(2))
      if let text = String(data: payload, encoding: .utf8) {
        return parseUserId(fromAdvName: text)
      }
    }
    return nil
  }

  private func connectAndPreparePeripheral(
    peripheralId: String,
    completion: @escaping (Result<[String: Any], Error>) -> Void
  ) {
    guard let cm = centralManager, cm.state == .poweredOn else {
      completion(.failure(makeError("Bluetooth Central is not powered on")))
      return
    }

    var target = peripherals[peripheralId]
    if target == nil, let uuid = UUID(uuidString: peripheralId) {
      let retrieved = cm.retrievePeripherals(withIdentifiers: [uuid])
      if let first = retrieved.first {
        peripherals[peripheralId] = first
        first.delegate = self
        target = first
      }
    }

    guard let peripheral = target else {
      completion(.failure(makeError("Peripheral \(peripheralId) is not in range")))
      return
    }

    if peripheral.state == .connected,
       let cachedIngress = discoveredIngressChars[peripheralId],
       cachedIngress.service != nil
    {
      completion(.success(buildPreparedPayload(for: peripheral)))
      return
    }
    // Drop stale GATT cache (remote app relaunched & re-added its service)
    discoveredIngressChars.removeValue(forKey: peripheralId)

    var callbacks = pendingPrepares[peripheralId] ?? []
    let isFirst = callbacks.isEmpty
    callbacks.append(completion)
    pendingPrepares[peripheralId] = callbacks

    if isFirst {
      let timeoutWork = DispatchWorkItem { [weak self] in
        guard let self = self else { return }
        if let p = self.peripherals[peripheralId], p.state != .connected {
          self.centralManager?.cancelPeripheralConnection(p)
        }
        self.finishPrepare(peripheralId: peripheralId, result: .failure(self.makeError("BLE connection timed out")))
      }
      pendingPrepareTimers[peripheralId] = timeoutWork
      DispatchQueue.main.asyncAfter(deadline: .now() + 10.0, execute: timeoutWork)

      if peripheral.state == .connected {
        if let sUUID = serviceUUID {
          peripheral.discoverServices([sUUID])
        }
      } else if peripheral.state != .connecting {
        cm.connect(peripheral, options: nil)
      }
    }
  }

  private func finishPrepare(peripheralId: String, result: Result<[String: Any], Error>) {
    pendingPrepareTimers[peripheralId]?.cancel()
    pendingPrepareTimers.removeValue(forKey: peripheralId)
    let callbacks = pendingPrepares.removeValue(forKey: peripheralId) ?? []
    for cb in callbacks {
      cb(result)
    }
  }

  private func buildPreparedPayload(for peripheral: CBPeripheral) -> [String: Any] {
    let pId = peripheral.identifier.uuidString
    let maxWithResp = peripheral.maximumWriteValueLength(for: .withResponse)
    let maxWithoutResp = peripheral.maximumWriteValueLength(for: .withoutResponse)
    let rawMin: Int
    if maxWithResp > 0 && maxWithoutResp > 0 {
      rawMin = min(maxWithResp, maxWithoutResp)
    } else {
      rawMin = max(maxWithResp, maxWithoutResp)
    }
    let safeMax = max(20, min(248, rawMin))
    return [
      "peripheralId": pId,
      "userId": discoveredPeerUserIds[pId] as Any,
      "maxWriteLength": safeMax
    ]
  }

  public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    let pId = peripheral.identifier.uuidString
    centralConnectedIds.insert(pId)
    peripheral.delegate = self
    if let sUUID = serviceUUID {
      peripheral.discoverServices([sUUID])
    } else {
      peripheral.discoverServices(nil)
    }
  }

  public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
    let pId = peripheral.identifier.uuidString
    centralConnectedIds.remove(pId)
    discoveredIngressChars.removeValue(forKey: pId)
    discoveredIdentityChars.removeValue(forKey: pId)
    let knownUid = discoveredPeerUserIds[pId]
    emitEvent([
      "type": "peerLost",
      "peripheralId": pId,
      "userId": knownUid as Any
    ])
    finishPrepare(
      peripheralId: pId,
      result: .failure(error ?? makeError("Failed to connect to peripheral"))
    )
  }

  public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
    let pId = peripheral.identifier.uuidString
    centralConnectedIds.remove(pId)
    discoveredIngressChars.removeValue(forKey: pId)
    discoveredIdentityChars.removeValue(forKey: pId)
    let knownUid = discoveredPeerUserIds[pId]
    emitEvent([
      "type": "peerLost",
      "peripheralId": pId,
      "userId": knownUid as Any
    ])
    if let writeCb = pendingWrites.removeValue(forKey: pId) {
      writeCb(error ?? makeError("Disconnected during BLE write"))
    }
    if let batch = activeBatchJobs.removeValue(forKey: pId) {
      batch.completion(error ?? makeError("Disconnected during BLE batch transfer"))
    }
    if pendingPrepares[pId] != nil {
      finishPrepare(
        peripheralId: pId,
        result: .failure(error ?? makeError("Disconnected before GATT setup finished"))
      )
    }
  }

  /// Remote DrimLink was relaunched / swiped away: its GATT service changed, so invalidate
  /// cached characteristics and rediscover immediately instead of writing to dead handles.
  public func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
    let pId = peripheral.identifier.uuidString
    discoveredIngressChars.removeValue(forKey: pId)
    discoveredIdentityChars.removeValue(forKey: pId)
    if peripheral.state == .connected, let sUUID = serviceUUID {
      peripheral.discoverServices([sUUID])
    }
  }

  public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    let pId = peripheral.identifier.uuidString
    if let error = error {
      finishPrepare(peripheralId: pId, result: .failure(error))
      return
    }
    guard let services = peripheral.services,
          let targetService = services.first(where: { $0.uuid == serviceUUID })
    else {
      // Remote DrimLink app was closed/swiped away while iOS kept Continuity ACL alive
      let knownUid = discoveredPeerUserIds[pId]
      discoveredIngressChars.removeValue(forKey: pId)
      discoveredIdentityChars.removeValue(forKey: pId)
      emitEvent([
        "type": "peerLost",
        "peripheralId": pId,
        "userId": knownUid as Any
      ])
      centralManager?.cancelPeripheralConnection(peripheral)
      finishPrepare(peripheralId: pId, result: .failure(makeError("DrimLink BLE service not found on peer")))
      return
    }
    var charFilter: [CBUUID] = []
    if let inUUID = ingressCharUUID { charFilter.append(inUUID) }
    if let idUUID = identityCharUUID { charFilter.append(idUUID) }
    peripheral.discoverCharacteristics(charFilter.isEmpty ? nil : charFilter, for: targetService)
  }

  public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
    let pId = peripheral.identifier.uuidString
    if let error = error {
      finishPrepare(peripheralId: pId, result: .failure(error))
      return
    }
    guard let chars = service.characteristics else {
      finishPrepare(peripheralId: pId, result: .failure(makeError("No characteristics exposed by peer")))
      return
    }

    var foundIngress = false
    var identityChar: CBCharacteristic?

    for c in chars {
      if c.uuid == ingressCharUUID {
        discoveredIngressChars[pId] = c
        foundIngress = true
      } else if c.uuid == identityCharUUID {
        identityChar = c
        discoveredIdentityChars[pId] = c
      }
    }

    if !foundIngress {
      let knownUid = discoveredPeerUserIds[pId]
      discoveredIngressChars.removeValue(forKey: pId)
      discoveredIdentityChars.removeValue(forKey: pId)
      emitEvent([
        "type": "peerLost",
        "peripheralId": pId,
        "userId": knownUid as Any
      ])
      centralManager?.cancelPeripheralConnection(peripheral)
      finishPrepare(peripheralId: pId, result: .failure(makeError("DrimLink ingress characteristic missing")))
      return
    }

    if discoveredPeerUserIds[pId] == nil, let idChar = identityChar {
      peripheral.readValue(for: idChar)
    } else {
      finishPrepare(peripheralId: pId, result: .success(buildPreparedPayload(for: peripheral)))
    }
  }

  public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
    let pId = peripheral.identifier.uuidString
    if characteristic.uuid == identityCharUUID {
      if error != nil {
        let knownUid = discoveredPeerUserIds[pId]
        discoveredIngressChars.removeValue(forKey: pId)
        discoveredIdentityChars.removeValue(forKey: pId)
        emitEvent([
          "type": "peerLost",
          "peripheralId": pId,
          "userId": knownUid as Any
        ])
        centralManager?.cancelPeripheralConnection(peripheral)
        if pendingPrepares[pId] != nil {
          finishPrepare(peripheralId: pId, result: .failure(error ?? makeError("Peer liveness read failed")))
        }
        return
      }
      if let val = characteristic.value,
         let text = String(data: val, encoding: .utf8),
         let parsed = parseUserId(fromAdvName: text)
      {
        discoveredPeerUserIds[pId] = parsed
        emitEvent([
          "type": "peerDiscovered",
          "peripheralId": pId,
          "userId": parsed,
          "advName": text,
          "rssi": -55
        ])
      }
    }
    if pendingPrepares[pId] != nil {
      finishPrepare(peripheralId: pId, result: .success(buildPreparedPayload(for: peripheral)))
    }
  }

  // MARK: - Single & High-Throughput Batch Writes

  private func writeSingleChunk(
    peripheralId: String,
    data: Data,
    withResponse: Bool,
    completion: @escaping (Error?) -> Void
  ) {
    writeChunksBatch(peripheralId: peripheralId, chunks: [data], completion: completion)
  }

  private func writeChunksBatch(
    peripheralId: String,
    chunks: [Data],
    completion: @escaping (Error?) -> Void
  ) {
    connectAndPreparePeripheral(peripheralId: peripheralId) { [weak self] outcome in
      guard let self = self else { return }
      switch outcome {
      case .failure(let err):
        completion(err)
      case .success:
        guard let peripheral = self.peripherals[peripheralId],
              peripheral.state == .connected,
              self.discoveredIngressChars[peripheralId] != nil
        else {
          completion(self.makeError("Peripheral disconnected before write"))
          return
        }
        // Never orphan an active job — otherwise Dart's MethodChannel awaits forever & freezes _sendChain!
        if let prev = self.activeBatchJobs.removeValue(forKey: peripheralId) {
          prev.completion(self.makeError("Replaced by newer BLE batch transfer"))
        }
        let job = BatchWriteJob(
          peripheralId: peripheralId,
          chunks: chunks,
          completion: completion
        )
        self.activeBatchJobs[peripheralId] = job
        self.pumpBatchJob(peripheral: peripheral)
      }
    }
  }

  private func pumpBatchJob(peripheral: CBPeripheral) {
    let pId = peripheral.identifier.uuidString
    guard let job = activeBatchJobs[pId],
          let char = discoveredIngressChars[pId]
    else { return }

    if job.awaitingBarrierAck {
      return
    }

    if job.nextIndex >= job.chunks.count {
      activeBatchJobs.removeValue(forKey: pId)
      job.completion(nil)
      return
    }

    let canWithoutResp = char.properties.contains(.writeWithoutResponse)
    let canWithResp = char.properties.contains(.write)

    while job.nextIndex < job.chunks.count {
      let idx = job.nextIndex
      let isLast = (idx == job.chunks.count - 1)
      let isBarrier = isLast || ((idx + 1) % job.barrierInterval == 0) || !canWithoutResp

      if isBarrier && canWithResp {
        job.awaitingBarrierAck = true
        job.nextIndex += 1
        peripheral.writeValue(job.chunks[idx], for: char, type: .withResponse)
        emitProgressIfNeeded(pId: pId, sent: job.nextIndex, total: job.chunks.count)
        return
      } else if canWithoutResp {
        if !peripheral.canSendWriteWithoutResponse {
          return
        }
        job.nextIndex += 1
        peripheral.writeValue(job.chunks[idx], for: char, type: .withoutResponse)
        if job.nextIndex % 6 == 0 || isLast {
          emitProgressIfNeeded(pId: pId, sent: job.nextIndex, total: job.chunks.count)
        }
        if isLast {
          activeBatchJobs.removeValue(forKey: pId)
          job.completion(nil)
          return
        }
      }
    }
  }

  private func emitProgressIfNeeded(pId: String, sent: Int, total: Int) {
    guard total > 4 else { return }
    emitEvent([
      "type": "transferProgress",
      "peripheralId": pId,
      "sentChunks": sent,
      "totalChunks": total
    ])
  }

  public func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
    pumpBatchJob(peripheral: peripheral)
  }

  public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
    let pId = peripheral.identifier.uuidString
    if let singleCb = pendingWrites.removeValue(forKey: pId) {
      singleCb(error)
      return
    }
    if let job = activeBatchJobs[pId] {
      if let error = error {
        activeBatchJobs.removeValue(forKey: pId)
        job.completion(error)
        return
      }
      job.awaitingBarrierAck = false
      if job.nextIndex >= job.chunks.count {
        activeBatchJobs.removeValue(forKey: pId)
        job.completion(nil)
      } else {
        pumpBatchJob(peripheral: peripheral)
      }
    }
  }

  // MARK: - P2P Wi-Fi Burst (MultipeerConnectivity AWDL)

  private func startWifiBurstInternal(userId: String) {
    stopWifiBurstInternal(keepDesired: true)
    let peer = MCPeerID(displayName: userId)
    let session = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .none)
    session.delegate = self
    let advertiser = MCNearbyServiceAdvertiser(
      peer: peer,
      discoveryInfo: nil,
      serviceType: Self.kMcServiceType
    )
    advertiser.delegate = self
    let browser = MCNearbyServiceBrowser(
      peer: peer,
      serviceType: Self.kMcServiceType
    )
    browser.delegate = self

    mcPeerId = peer
    mcSession = session
    mcAdvertiser = advertiser
    mcBrowser = browser
    wifiBurstActive = true

    advertiser.startAdvertisingPeer()
    browser.startBrowsingForPeers()
  }

  private func stopWifiBurstInternal(keepDesired: Bool = false) {
    if !keepDesired {
      wifiBurstDesired = false
    }
    wifiBurstActive = false
    mcAdvertiser?.stopAdvertisingPeer()
    mcAdvertiser?.delegate = nil
    mcAdvertiser = nil
    mcBrowser?.stopBrowsingForPeers()
    mcBrowser?.delegate = nil
    mcBrowser = nil
    mcSession?.disconnect()
    mcSession?.delegate = nil
    mcSession = nil
    mcPeerId = nil
    emitEvent([
      "type": "wifiPeersChanged",
      "peerUserIds": [String](),
    ])
  }

  private func sendWifiBurstInternal(targetUserId: String, data: Data) -> Bool {
    guard let session = mcSession else { return false }
    guard let targetPeer = session.connectedPeers.first(where: {
      $0.displayName.lowercased() == targetUserId
    }) else {
      return false
    }
    do {
      try session.send(data, toPeers: [targetPeer], with: .reliable)
      return true
    } catch {
      return false
    }
  }

  private func emitWifiPeers() {
    let ids = (mcSession?.connectedPeers ?? []).map { $0.displayName.lowercased() }
    emitEvent([
      "type": "wifiPeersChanged",
      "peerUserIds": ids,
    ])
  }

  public func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
    emitWifiPeers()
  }

  public func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
    emitEvent([
      "type": "wifiPacketReceived",
      "userId": peerID.displayName.lowercased(),
      "bytes": FlutterStandardTypedData(bytes: data),
    ])
  }

  public func session(
    _ session: MCSession,
    didReceive stream: InputStream,
    withName streamName: String,
    fromPeer peerID: MCPeerID
  ) {}

  public func session(
    _ session: MCSession,
    didStartReceivingResourceWithName resourceName: String,
    fromPeer peerID: MCPeerID,
    with progress: Progress
  ) {}

  public func session(
    _ session: MCSession,
    didFinishReceivingResourceWithName resourceName: String,
    fromPeer peerID: MCPeerID,
    at localURL: URL?,
    withError error: Error?
  ) {}

  public func advertiser(
    _ advertiser: MCNearbyServiceAdvertiser,
    didReceiveInvitationFromPeer peerID: MCPeerID,
    withContext context: Data?,
    invitationHandler: @escaping (Bool, MCSession?) -> Void
  ) {
    if wifiBurstActive, let session = mcSession {
      invitationHandler(true, session)
    } else {
      invitationHandler(false, nil)
    }
  }

  public func advertiser(
    _ advertiser: MCNearbyServiceAdvertiser,
    didNotStartAdvertisingPeer error: Error
  ) {}

  public func browser(
    _ browser: MCNearbyServiceBrowser,
    foundPeer peerID: MCPeerID,
    withDiscoveryInfo info: [String: String]?
  ) {
    guard wifiBurstActive, let myPeer = mcPeerId, let session = mcSession else { return }
    // Deterministic tie-breaker avoids dual-invite collisions
    if myPeer.displayName.lowercased() < peerID.displayName.lowercased() {
      browser.invitePeer(peerID, to: session, withContext: nil, timeout: 10)
    }
  }

  public func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
    emitWifiPeers()
  }

  public func browser(
    _ browser: MCNearbyServiceBrowser,
    didNotStartBrowsingForPeers error: Error
  ) {}

  // MARK: - Offline Voice Messages (AVFoundation)

  private func startVoiceRecordInternal(result: @escaping FlutterResult) {
    stopVoicePlaybackInternal(emitEnded: true)
    cancelVoiceRecordInternal()

    let session = AVAudioSession.sharedInstance()
    session.requestRecordPermission { [weak self] granted in
      DispatchQueue.main.async {
        guard let self = self else {
          result(false)
          return
        }
        guard granted else {
          result(false)
          return
        }
        do {
          try session.setCategory(
            .playAndRecord,
            mode: .default,
            options: [.defaultToSpeaker, .allowBluetooth]
          )
          try session.setActive(true)

          let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("drim_voice_\(UUID().uuidString).m4a")
          let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 16000,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
          ]
          let recorder = try AVAudioRecorder(url: url, settings: settings)
          recorder.prepareToRecord()
          let started = recorder.record(forDuration: 20.0)
          if started {
            self.audioRecorder = recorder
            self.audioRecordUrl = url
            self.audioRecordStartedAt = Date()
            result(true)
          } else {
            try? FileManager.default.removeItem(at: url)
            result(false)
          }
        } catch {
          result(false)
        }
      }
    }
  }

  private func stopVoiceRecordInternal(result: @escaping FlutterResult) {
    guard let recorder = audioRecorder, let url = audioRecordUrl else {
      result(nil)
      return
    }
    let elapsedMs = Int((Date().timeIntervalSince(audioRecordStartedAt ?? Date())) * 1000)
    recorder.stop()
    audioRecorder = nil
    audioRecordUrl = nil
    audioRecordStartedAt = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])

    defer { try? FileManager.default.removeItem(at: url) }
    guard elapsedMs >= 350, let data = try? Data(contentsOf: url), !data.isEmpty else {
      result(nil)
      return
    }
    result([
      "bytes": FlutterStandardTypedData(bytes: data),
      "durationMs": min(elapsedMs, 20000),
    ])
  }

  private func cancelVoiceRecordInternal() {
    if let recorder = audioRecorder {
      recorder.stop()
      audioRecorder = nil
    }
    if let url = audioRecordUrl {
      try? FileManager.default.removeItem(at: url)
      audioRecordUrl = nil
    }
    audioRecordStartedAt = nil
  }

  private func playVoiceBytesInternal(data: Data, msgId: String) -> Bool {
    stopVoicePlaybackInternal(emitEnded: true)
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default)
      try session.setActive(true)
      let player = try AVAudioPlayer(data: data)
      player.delegate = self
      player.prepareToPlay()
      let ok = player.play()
      if ok {
        audioPlayer = player
        playingVoiceMsgId = msgId
      }
      return ok
    } catch {
      return false
    }
  }

  private func stopVoicePlaybackInternal(emitEnded: Bool) {
    let prevId = playingVoiceMsgId
    playingVoiceMsgId = nil
    if let player = audioPlayer {
      player.delegate = nil
      player.stop()
      audioPlayer = nil
    }
    if emitEnded, let id = prevId, !id.isEmpty {
      emitEvent([
        "type": "voicePlaybackEnded",
        "msgId": id,
      ])
    }
  }

  public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    let finishedId = playingVoiceMsgId ?? ""
    playingVoiceMsgId = nil
    audioPlayer = nil
    emitEvent([
      "type": "voicePlaybackEnded",
      "msgId": finishedId,
    ])
  }

  // MARK: - Helpers

  private func makeError(_ message: String) -> NSError {
    return NSError(domain: "com.drimlink.ble", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
  }

  private func stateString(_ state: CBManagerState?) -> String {
    guard let state = state else { return "idle" }
    switch state {
    case .poweredOn: return "poweredOn"
    case .poweredOff: return "poweredOff"
    case .unauthorized: return "unauthorized"
    case .unsupported: return "unsupported"
    case .resetting: return "resetting"
    case .unknown: fallthrough
    @unknown default: return "unknown"
    }
  }
}
