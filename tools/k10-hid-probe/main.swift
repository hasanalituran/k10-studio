// Diagnostic probe for the legacy Keychron K10 (VID 0x05AC, PID 0x024F, Bluetooth).
// Read-only unless an output command is explicitly requested on the command line.
import Foundation
import IOKit.hid

setbuf(stdout, nil)
setbuf(stderr, nil)

func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
}

func parseHex(_ text: String) -> [UInt8]? {
    let cleaned = text.lowercased().replacingOccurrences(of: "0x", with: "")
        .replacingOccurrences(of: " ", with: "")
    guard cleaned.count % 2 == 0, !cleaned.isEmpty else { return nil }
    var out: [UInt8] = []
    var idx = cleaned.startIndex
    while idx < cleaned.endIndex {
        let next = cleaned.index(idx, offsetBy: 2)
        guard let byte = UInt8(cleaned[idx..<next], radix: 16) else { return nil }
        out.append(byte)
        idx = next
    }
    return out
}

func prop(_ device: IOHIDDevice, _ key: String) -> Any? {
    IOHIDDeviceGetProperty(device, key as CFString)
}

final class Probe {
    let manager: IOHIDManager
    var device: IOHIDDevice?
    var reportBuffer: UnsafeMutablePointer<UInt8>?
    let reportBufferSize = 256
    let lock = NSLock()
    var seenReports: [(reportID: UInt32, bytes: [UInt8])] = []

    init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    }

    deinit {
        if let reportBuffer { reportBuffer.deallocate() }
        if let manager = Optional(manager) {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, 0)
        }
    }

    func open(transport: String) -> Bool {
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey as String: 0x05AC,
            kIOHIDProductIDKey as String: 0x024F,
            kIOHIDTransportKey as String: transport,
        ] as CFDictionary)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let kr = IOHIDManagerOpen(manager, 0)
        print("manager open: 0x\(String(UInt32(bitPattern: kr), radix: 16))")
        guard kr == kIOReturnSuccess, let set = IOHIDManagerCopyDevices(manager) else { return false }
        var ptrs = [UnsafeRawPointer?](repeating: nil, count: CFSetGetCount(set))
        CFSetGetValues(set, &ptrs)
        for raw in ptrs {
            guard let raw else { continue }
            let candidate = Unmanaged<IOHIDDevice>.fromOpaque(raw).takeUnretainedValue()
            let product = prop(candidate, kIOHIDProductKey) as? String ?? ""
            guard product == "Keychron K10" else { continue }
            device = candidate
            let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: reportBufferSize)
            buf.initialize(repeating: 0, count: reportBufferSize)
            reportBuffer = buf
            let ctx = Unmanaged.passUnretained(self).toOpaque()
            IOHIDDeviceRegisterInputReportCallback(candidate, buf, reportBufferSize, { ctx, result, _, _, reportID, report, length in
                guard let ctx else { return }
                let probe = Unmanaged<Probe>.fromOpaque(ctx).takeUnretainedValue()
                let bytes = Array(UnsafeBufferPointer(start: report, count: length))
                probe.lock.lock()
                probe.seenReports.append((reportID, bytes))
                probe.lock.unlock()
            }, ctx)
            break
        }
        return device != nil
    }

    func run(seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            CFRunLoopRunInMode(.defaultMode, min(0.1, max(0, end.timeIntervalSinceNow)), false)
        }
    }

    func takeReports() -> [(reportID: UInt32, bytes: [UInt8])] {
        lock.lock()
        defer { lock.unlock() }
        let copy = seenReports
        seenReports.removeAll()
        return copy
    }

    func summary() {
        guard let device else { return }
        print("product=\(prop(device, kIOHIDProductKey) ?? "nil") vendor=\(prop(device, kIOHIDVendorIDKey) ?? "nil") pid=\(prop(device, kIOHIDProductIDKey) ?? "nil") transport=\(prop(device, kIOHIDTransportKey) ?? "nil") serial=\(prop(device, kIOHIDSerialNumberKey) ?? "nil")")
        if let d = prop(device, kIOHIDReportDescriptorKey) as? Data {
            print("descriptor=\(hex(Array(d)))")
            let bytes = Array(d)
            // Compact report summary: report kind + id -> byte totals from descriptor.
            var totals: [String: Int] = [:]
            var i = 0
            var reportID = 0
            var size = 0
            var count = 0
            while i < bytes.count {
                let b = bytes[i]
                if b == 0xFE { i += 3 + Int(bytes[min(i + 1, bytes.count - 1)]); continue }
                let n = Int(b & 3) == 3 ? 4 : Int(b & 3)
                let type = (b >> 2) & 3
                let tag = b >> 4
                var val = 0
                if n > 0, i + 1 + n <= bytes.count {
                    for k in 0..<n { val |= Int(bytes[i + 1 + k]) << (8 * k) }
                }
                i += 1 + n
                if type == 1 {
                    if tag == 7 { size = val }
                    else if tag == 8 { reportID = val }
                    else if tag == 9 { count = val }
                } else if type == 0, tag == 8 || tag == 9 || tag == 11 {
                    let name = tag == 8 ? "in" : (tag == 9 ? "out" : "feat")
                    let bits = size * count
                    totals["\(name)-0x\(String(format: "%02x", reportID))", default: 0] += (bits + 7) / 8
                }
            }
            print("report-bytes: " + totals.keys.sorted().map { "\($0)=\(totals[$0]!)" }.joined(separator: " "))
        }
    }

    func readBattery() {
        guard let device else { return }
        var buffer = [UInt8](repeating: 0, count: 64)
        var length = buffer.count
        let kr = IOHIDDeviceGetReport(device, kIOHIDReportTypeInput, 3, &buffer, &length)
        print("GetReport(input,3): kr=0x\(String(UInt32(bitPattern: kr), radix: 16)) len=\(length) bytes=[\(hex(Array(buffer.prefix(max(0, length)))))]")
        guard kr == kIOReturnSuccess, length >= 2 else { return }
        print("battery-report3-byte1=\(buffer[1])")
    }

    func sendOutput(reportID: UInt32, data: [UInt8]) -> IOReturn {
        guard let device else { return kIOReturnNotOpen }
        var buffer = data
        return IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(reportID), &buffer, buffer.count)
    }

    @discardableResult
    func exchange(commandBytes: [UInt8], timeout: TimeInterval) -> [(reportID: UInt32, bytes: [UInt8])] {
        // commandBytes excludes the 0xB2 report ID; appended into a 42-byte output report.
        var out = [UInt8](repeating: 0, count: 42)
        out[0] = 0xB2
        for (i, b) in commandBytes.prefix(41).enumerated() { out[i + 1] = b }
        let kr = sendOutput(reportID: 0xB2, data: out)
        print("SetReport(output,0xB2) -> 0x\(String(UInt32(bitPattern: kr), radix: 16)) data=[\(hex(out))]")
        guard kr == kIOReturnSuccess else { return [] }
        _ = takeReports()
        let end = Date().addingTimeInterval(timeout)
        var matches: [(reportID: UInt32, bytes: [UInt8])] = []
        while Date() < end {
            CFRunLoopRunInMode(.defaultMode, 0.05, false)
            for r in takeReports() {
                if r.reportID >= 0x80 || r.reportID == 3 {
                    print("input report 0x\(String(r.reportID, radix: 16)) len=\(r.bytes.count): [\(hex(r.bytes))]")
                }
                if r.reportID == 0xB1, r.bytes.count >= 2, r.bytes[1] == commandBytes.first {
                    matches.append(r)
                }
            }
            if !matches.isEmpty { break }
        }
        return matches
    }
}

let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "info"
let transport = ProcessInfo.processInfo.environment["K10_TRANSPORT"] ?? "Bluetooth"
let probe = Probe()
guard probe.open(transport: transport) else {
    print("could not open a matching Keychron K10")
    exit(1)
}

switch mode {
case "info":
    probe.summary()
    probe.readBattery()
case "read":
    probe.readBattery()
case "observe":
    let seconds = args.count > 2 ? Double(args[2]) ?? 3 : 3
    _ = probe.takeReports()
    print("observing input reports for \(seconds)s...")
    probe.run(seconds: seconds)
    for r in probe.takeReports() {
        print("input report 0x\(String(r.reportID, radix: 16)) len=\(r.bytes.count): [\(hex(r.bytes))]")
    }
case "b2":
    guard args.count > 2, let cmd = parseHex(args[2]), !cmd.isEmpty else {
        print("usage: probe b2 <hex-command-bytes> [timeoutSeconds]")
        exit(2)
    }
    let timeout = args.count > 3 ? Double(args[3]) ?? 3 : 3
    probe.exchange(commandBytes: cmd, timeout: timeout)
    // keep listening briefly for late input reports
    probe.run(seconds: 0.5)
    for r in probe.takeReports() {
        print("late input report 0x\(String(r.reportID, radix: 16)) len=\(r.bytes.count): [\(hex(r.bytes))]")
    }
case "get":
    guard args.count > 4, let reportID = UInt32(args[3]), let lenArg = Int(args[4]) else {
        print("usage: probe get <input|output|feature> <reportID> <len>")
        exit(2)
    }
    let kind: IOHIDReportType
    switch args[2] {
    case "input", "0": kind = kIOHIDReportTypeInput
    case "output", "1": kind = kIOHIDReportTypeOutput
    case "feature", "2": kind = kIOHIDReportTypeFeature
    default:
        print("usage: probe get <input|output|feature> <reportID> <len>")
        exit(2)
    }
    guard let device = probe.device else { exit(1) }
    var buffer = [UInt8](repeating: 0, count: max(1, lenArg))
    var length = buffer.count
    let kr = IOHIDDeviceGetReport(device, kind, CFIndex(reportID), &buffer, &length)
    print("GetReport(type=\(kind), id=\(reportID)): kr=0x\(String(UInt32(bitPattern: kr), radix: 16)) len=\(length) bytes=[\(hex(Array(buffer.prefix(max(0, length)))))]")
case "feature-set":
    guard args.count > 3, let reportID = UInt32(args[2]), let payload = parseHex(args[3]) else {
        print("usage: probe feature-set <reportID> <hex-payload>")
        exit(2)
    }
    guard let device = probe.device else { exit(1) }
    var buffer = payload
    let kr = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(reportID), &buffer, buffer.count)
    print("SetReport(feature, \(reportID)): kr=0x\(String(UInt32(bitPattern: kr), radix: 16)) len=\(buffer.count) bytes=[\(hex(buffer))]")
default:
    print("unknown mode \(mode)")
}
