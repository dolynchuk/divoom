import Foundation
import IOBluetooth

/// Frames a Timebox Evo payload: 0x01, length (LE16), payload, checksum (LE16), 0x02.
func divoomFrame(_ payload: [UInt8]) -> [UInt8] {
  let len = payload.count + 2
  var body: [UInt8] = [UInt8(len & 0xff), UInt8(len >> 8)] + payload
  let sum = body.reduce(0) { $0 + Int($1) }
  body += [UInt8(sum & 0xff), UInt8((sum >> 8) & 0xff)]
  return [0x01] + body + [0x02]
}

final class DivoomLink: NSObject, IOBluetoothRFCOMMChannelDelegate {
  let address: String
  private(set) var channel: IOBluetoothRFCOMMChannel?
  var onLog: (String) -> Void = { print($0) }
  /// Raw bytes the speaker sends, as they arrive.
  var onReceive: ([UInt8]) -> Void = { _ in }
  var onState: (Bool) -> Void = { _ in }
  private var openWaiters: [(Bool) -> Void] = []

  init(address: String) { self.address = address }

  var isOpen: Bool { channel?.isOpen() ?? false }

  static func findEvo(timeout: TimeInterval = 15, completion: @escaping (String?) -> Void) {
    EvoFinder(completion: completion).start(timeout: timeout)
  }

  func connect(_ done: @escaping (Bool) -> Void) {
    if isOpen { done(true); return }
    openWaiters.append(done)
    if openWaiters.count > 1 { return }
    guard let device = IOBluetoothDevice(addressString: address) else { finishOpen(false); return }
    let rfcommID = Self.serialChannelID(device) ?? 1
    onLog("opening RFCOMM channel \(rfcommID) on \(address)")
    var ch: IOBluetoothRFCOMMChannel?
    let r = device.openRFCOMMChannelAsync(&ch, withChannelID: rfcommID, delegate: self)
    if r != kIOReturnSuccess { onLog("open failed: \(r)"); finishOpen(false) }
    channel = ch
  }

  private static func serialChannelID(_ device: IOBluetoothDevice) -> BluetoothRFCOMMChannelID? {
    guard let services = device.services as? [IOBluetoothSDPServiceRecord] else { return nil }
    let spp = IOBluetoothSDPUUID(uuid16: 0x1101)
    for s in services where s.hasService(from: [spp as Any]) {
      var id: BluetoothRFCOMMChannelID = 0
      if s.getRFCOMMChannelID(&id) == kIOReturnSuccess { return id }
    }
    return nil
  }

  private func finishOpen(_ ok: Bool) {
    let w = openWaiters; openWaiters = []
    w.forEach { $0(ok) }
    onState(ok)
  }

  private var commands: [[UInt8]] = []
  private var pendingFrame: [UInt8]?
  private var lastFrame: [UInt8]?
  private var writing: UnsafeMutableRawPointer?
  private var chunks: [(offset: Int, length: Int)] = []
  private var chunkIndex = 0
  private var writeToken = 0

  /// Queues a command. Image frames are lossy: a newer frame replaces one still waiting, and repeats are skipped,
  /// so animations stay on time when the Bluetooth link is busy. Other commands always go out, in order.
  func send(_ payload: [UInt8]) {
    guard let ch = channel, ch.isOpen() else { onLog("not connected"); return }
    if payload.first == 0x44 {
      if writing == nil, payload == lastFrame { return }
      pendingFrame = payload
    } else {
      commands.append(payload)
    }
    pump()
  }

  private func pump() {
    guard writing == nil, let ch = channel, ch.isOpen() else { return }
    let payload: [UInt8]
    if !commands.isEmpty {
      payload = commands.removeFirst()
    } else if let frame = pendingFrame {
      pendingFrame = nil
      if frame == lastFrame { return }
      lastFrame = frame
      payload = frame
    } else {
      return
    }
    let bytes = divoomFrame(payload)
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: bytes.count, alignment: 1)
    bytes.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress!, byteCount: bytes.count) }
    writing = buffer
    writeToken += 1
    let token = writeToken
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
      guard let self, self.writing != nil, self.writeToken == token else { return }
      self.onLog("write timed out, skipping frame")
      self.finishWrite()
    }
    let mtu = max(Int(ch.getMTU()), 1)
    chunks = stride(from: 0, to: bytes.count, by: mtu).map { ($0, min(mtu, bytes.count - $0)) }
    chunkIndex = 0
    writeChunk()
  }

  private func writeChunk() {
    guard let ch = channel, let buffer = writing else { return }
    let chunk = chunks[chunkIndex]
    let r = ch.writeAsync(buffer.advanced(by: chunk.offset), length: UInt16(chunk.length), refcon: nil)
    if r != kIOReturnSuccess { onLog("write failed: \(r)"); finishWrite() }
  }

  private func finishWrite() {
    writing?.deallocate()
    writing = nil
    pump()
  }

  func rfcommChannelWriteComplete(_ ch: IOBluetoothRFCOMMChannel!, refcon: UnsafeMutableRawPointer!, status error: IOReturn) {
    guard writing != nil else { return }
    chunkIndex += 1
    if error != kIOReturnSuccess || chunkIndex >= chunks.count { finishWrite() } else { writeChunk() }
  }

  func close() {
    channel?.close()
    channel = nil
    resetQueue()
    onState(false)
  }

  private func resetQueue() {
    writing?.deallocate()
    writing = nil
    commands = []
    pendingFrame = nil
    lastFrame = nil
  }

  func rfcommChannelOpenComplete(_ ch: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
    onLog("open complete: \(error == kIOReturnSuccess ? "ok" : String(error))")
    if error != kIOReturnSuccess { channel = nil }
    finishOpen(error == kIOReturnSuccess)
  }

  func rfcommChannelData(_ ch: IOBluetoothRFCOMMChannel!, data ptr: UnsafeMutableRawPointer!, length: Int) {
    let bytes = Array(UnsafeBufferPointer(start: ptr.assumingMemoryBound(to: UInt8.self), count: length))
    onReceive(bytes)
  }

  func rfcommChannelClosed(_ ch: IOBluetoothRFCOMMChannel!) {
    resetQueue()
    onLog("channel closed"); channel = nil; onState(false)
  }
}

private final class EvoFinder: NSObject, IOBluetoothDeviceInquiryDelegate {
  static var live: [EvoFinder] = []
  let completion: (String?) -> Void
  var inquiry: IOBluetoothDeviceInquiry?
  var done = false
  init(completion: @escaping (String?) -> Void) { self.completion = completion }
  func start(timeout: TimeInterval) {
    Self.live.append(self)
    inquiry = IOBluetoothDeviceInquiry(delegate: self)
    inquiry?.inquiryLength = UInt8(timeout)
    inquiry?.updateNewDeviceNames = true
    inquiry?.start()
  }
  func finish(_ addr: String?) {
    if done { return }
    done = true
    inquiry?.stop()
    completion(addr)
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
      self.inquiry?.delegate = nil
      Self.live.removeAll { $0 === self }
    }
  }
  func deviceInquiryDeviceFound(_ s: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!) {
    if (device.name ?? "").lowercased().contains("timebox") { finish(device.addressString) }
  }
  func deviceInquiryDeviceNameUpdated(_ s: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!, devicesRemaining: UInt32) {
    if (device.name ?? "").lowercased().contains("timebox") { finish(device.addressString) }
  }
  func deviceInquiryComplete(_ s: IOBluetoothDeviceInquiry!, error: IOReturn, aborted: Bool) { finish(nil) }
}
