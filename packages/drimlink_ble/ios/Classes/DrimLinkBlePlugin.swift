import Flutter
import UIKit
import CoreBluetooth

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
  CBPeripheralDelegate
{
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
  private var discoveredPeerUserIds: [String: String] = [:]
  private var lastDiscoveryEmitAt: [String: TimeInterval] = [:]

  // Pending async callbacks keyed by peripheral UUID string
  private var pendingPrepares: [String: [(Result<[String: Any], Error>) -> Void]] = [:]
  private var pendingPrepareTimers: [String: DispatchWorkItem] = [:]
  private var pendingWrites: [String: (Error?) -> Void] = [:]
  private var activeBatchJobs: [String: BatchWriteJob] = [:]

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
  }

  // MARK: - FlutterStreamHandler

  public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    emitAdapterState()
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
      self.localUserId = userId
      self.serviceUUID = CBUUID(string: serviceStr)
      self.ingressCharUUID = CBUUID(string: ingressStr)
      self.identityCharUUID = CBUUID(string: identityStr)
      self.shouldRunDualRole = true

      if centralManager == nil {
        centralManager = CBCentralManager(delegate: self, queue: nil)
      } else if centralManager?.state == .poweredOn {
        startScanningIfReady()
      }

      if peripheralManager == nil {
        peripheralManager = CBPeripheralManager(delegate: self, queue: nil)
      } else if peripheralManager?.state == .poweredOn {
        setupGattAndAdvertiseIfReady()
      }

      emitAdapterState()
      result(true)

    case "stopDualRole":
      shouldRunDualRole = false
      centralManager?.stopScan()
      peripheralManager?.stopAdvertising()
      for (_, p) in peripherals where p.state == .connected || p.state == .connecting {
        centralManager?.cancelPeripheralConnection(p)
      }
      discoveredIngressChars.removeAll()
      activeBatchJobs.removeAll()
      emitAdapterState()
      result(true)

    case "refreshScan":
      if shouldRunDualRole, centralManager?.state == .poweredOn {
        centralManager?.stopScan()
        startScanningIfReady()
      }
      if shouldRunDualRole, peripheralManager?.state == .poweredOn, !(peripheralManager?.isAdvertising ?? false) {
        setupGattAndAdvertiseIfReady()
      }
      emitAdapterState()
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

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Peripheral Role (Advertising + GATT Server)

  public func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
    if peripheral.state == .poweredOn && shouldRunDualRole {
      setupGattAndAdvertiseIfReady()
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
    for req in requests {
      if req.characteristic.uuid == ingressCharUUID, let payload = req.value, !payload.isEmpty {
        emitEvent([
          "type": "chunkReceived",
          "peripheralId": req.central.identifier.uuidString,
          "bytes": FlutterStandardTypedData(bytes: payload)
        ])
      }
    }
    peripheral.respond(to: first, withResult: .success)
  }

  // MARK: - Central Role (Scanning + High-Throughput GATT Client)

  public func centralManagerDidUpdateState(_ central: CBCentralManager) {
    if central.state == .poweredOn && shouldRunDualRole {
      startScanningIfReady()
    }
    emitAdapterState()
  }

  private func startScanningIfReady() {
    guard let cm = centralManager,
          cm.state == .poweredOn,
          shouldRunDualRole,
          let sUUID = serviceUUID
    else { return }

    cm.scanForPeripherals(
      withServices: [sUUID],
      options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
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

    let advName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
    if let parsedUserId = parseUserId(fromAdvName: advName) {
      discoveredPeerUserIds[pId] = parsedUserId
    }

    let now = Date().timeIntervalSince1970
    let lastEmit = lastDiscoveryEmitAt[pId] ?? 0
    let knownUserId = discoveredPeerUserIds[pId]

    if now - lastEmit >= 1.2 || (knownUserId == nil) {
      lastDiscoveryEmitAt[pId] = now
      emitEvent([
        "type": "peerDiscovered",
        "peripheralId": pId,
        "userId": knownUserId as Any,
        "advName": advName,
        "rssi": RSSI.intValue
      ])
    }

    if knownUserId == nil && peripheral.state == .disconnected && pendingPrepares[pId] == nil {
      connectAndPreparePeripheral(peripheralId: pId) { _ in }
    }
  }

  private func parseUserId(fromAdvName name: String) -> String? {
    if (name.hasPrefix("DL-") || name.hasPrefix("DL:")) && name.count > 3 {
      return String(name.dropFirst(3)).lowercased()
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
       discoveredIngressChars[peripheralId] != nil
    {
      completion(.success(buildPreparedPayload(for: peripheral)))
      return
    }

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
    // Use the conservative minimum of both modes so hybrid burst + barrier writes always fit MTU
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
    peripheral.delegate = self
    if let sUUID = serviceUUID {
      peripheral.discoverServices([sUUID])
    } else {
      peripheral.discoverServices(nil)
    }
  }

  public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
    let pId = peripheral.identifier.uuidString
    discoveredIngressChars.removeValue(forKey: pId)
    finishPrepare(
      peripheralId: pId,
      result: .failure(error ?? makeError("Failed to connect to peripheral"))
    )
  }

  public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
    let pId = peripheral.identifier.uuidString
    discoveredIngressChars.removeValue(forKey: pId)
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

  public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    let pId = peripheral.identifier.uuidString
    if let error = error {
      finishPrepare(peripheralId: pId, result: .failure(error))
      return
    }
    guard let services = peripheral.services,
          let targetService = services.first(where: { $0.uuid == serviceUUID })
    else {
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
      }
    }

    if !foundIngress {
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
    if characteristic.uuid == identityCharUUID,
       error == nil,
       let val = characteristic.value,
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
          // Wait for CoreBluetooth hardware TX buffer callback peripheralIsReady(toSendWriteWithoutResponse:)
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
