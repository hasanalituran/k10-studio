import Foundation
import IOKit.hid

func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
}

func prop(_ device: IOHIDDevice, _ key: String) -> Any? {
    IOHIDDeviceGetProperty(device, key as CFString)
}

func dumpDescriptor(_ bytes: [UInt8]) {
    // Minimal HID report descriptor walker (item size/type/tag).
    var i = 0
    var indent = 0
    var currentReport: (type: String, id: UInt32) = ("", 0)
    func pad() -> String { String(repeating: "  ", count: indent) }
    while i < bytes.count {
        let b = bytes[i]
        if b == 0xFE { // long item
            guard i + 2 < bytes.count else { break }
            let size = Int(bytes[i+1])
            print("\(pad())LONG")
            i += 3 + size
            continue
        }
        let sizeCode = Int(b & 0x03)
        let size = sizeCode == 3 ? 4 : sizeCode
        let type = (b >> 2) & 0x03
        let tag = (b >> 4) & 0x0F
        let data = i + 1 + size <= bytes.count ? Array(bytes[(i+1)..<(i+1+size)]) : []
        var val: UInt32 = 0
        for (n, x) in data.enumerated() { val |= UInt32(x) << (8 * UInt32(n)) }
        if type == 0 { // Main
            switch tag {
            case 8: print("\(pad())INPUT flags=0x\(String(val, radix: 16))"); indent = max(0, indent - 1)
            case 9: print("\(pad())OUTPUT flags=0x\(String(val, radix: 16))"); indent = max(0, indent - 1)
            case 11: print("\(pad())FEATURE flags=0x\(String(val, radix: 16))"); indent = max(0, indent - 1)
            case 10: print("\(pad())COLLECTION 0x\(String(val, radix: 16))"); indent += 1
            case 12: print("\(pad())END_COLLECTION"); indent = max(0, indent - 1)
            default: print("\(pad())MAIN_\(tag) = \(val)")
            }
        } else if type == 1 { // Global
            switch tag {
            case 0: print("\(pad())USAGE_PAGE 0x\(String(val, radix: 16))")
            case 1: print("\(pad())LOGICAL_MIN \(Int32(bitPattern: val))")
            case 2: print("\(pad())LOGICAL_MAX \(Int32(bitPattern: val))")
            case 3: print("\(pad())PHYSICAL_MIN \(Int32(bitPattern: val))")
            case 4: print("\(pad())PHYSICAL_MAX \(Int32(bitPattern: val))")
            case 7: print("\(pad())REPORT_SIZE \(val)")
            case 8: print("\(pad())REPORT_ID \(val)"); currentReport.id = val
            case 9: print("\(pad())REPORT_COUNT \(val)")
            case 10: print("\(pad())PUSH")
            case 11: print("\(pad())POP")
            default: print("\(pad())GLOBAL_\(tag) = \(val)")
            }
        } else if type == 2 { // Local
            switch tag {
            case 0: print("\(pad())USAGE 0x\(String(val, radix: 16))")
            case 1: print("\(pad())USAGE_MIN 0x\(String(val, radix: 16))")
            case 2: print("\(pad())USAGE_MAX 0x\(String(val, radix: 16))")
            default: print("\(pad())LOCAL_\(tag) = \(val)")
            }
        }
        i += 1 + size
    }
}

let args = CommandLine.arguments
let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
IOHIDManagerSetDeviceMatching(manager, [
    kIOHIDVendorIDKey as String: 0x05AC,
    kIOHIDProductIDKey as String: 0x024F,
    kIOHIDTransportKey as String: "Bluetooth",
] as CFDictionary)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
let kr = IOHIDManagerOpen(manager, 0)
print("manager open: 0x\(String(UInt32(bitPattern: kr), radix: 16))")
guard kr == kIOReturnSuccess, let set = IOHIDManagerCopyDevices(manager) else {
    print("open failed or no devices")
    exit(1)
}
print("devices: \(CFSetGetCount(set))")
var ptrs = [UnsafeRawPointer?](repeating: nil, count: CFSetGetCount(set))
CFSetGetValues(set, &ptrs)
for raw in ptrs {
    guard let raw else { continue }
    let device = Unmanaged<IOHIDDevice>.fromOpaque(raw).takeUnretainedValue()
    print("--- device ---")
    print("product=\(prop(device, kIOHIDProductKey) ?? "nil") vendor=\(prop(device, kIOHIDVendorIDKey) ?? "nil") pid=\(prop(device, kIOHIDProductIDKey) ?? "nil") transport=\(prop(device, kIOHIDTransportKey) ?? "nil") serial=\(prop(device, kIOHIDSerialNumberKey) ?? "nil")")
    print("primaryUsagePage=\(prop(device, kIOHIDPrimaryUsagePageKey) ?? "nil") primaryUsage=\(prop(device, kIOHIDPrimaryUsageKey) ?? "nil")")
    if let d = prop(device, kIOHIDReportDescriptorKey) as? Data {
        print("descriptor (\(d.count) bytes): \(hex(Array(d)))")
        dumpDescriptor(Array(d))
    } else { print("no descriptor") }
    if let arr = IOHIDDeviceCopyMatchingElements(device, nil, 0) {
        print("elements: \(CFArrayGetCount(arr))")
        for idx in 0..<CFArrayGetCount(arr) {
            guard let p = CFArrayGetValueAtIndex(arr, idx) else { continue }
            let e = Unmanaged<IOHIDElement>.fromOpaque(p).takeUnretainedValue()
            let type = IOHIDElementGetType(e)
            let typeName: String
            switch type {
            case kIOHIDElementTypeInput_Misc: typeName = "input-misc"
            case kIOHIDElementTypeInput_Button: typeName = "input-button"
            case kIOHIDElementTypeInput_Axis: typeName = "input-axis"
            case kIOHIDElementTypeInput_ScanCodes: typeName = "input-scan"
            case kIOHIDElementTypeOutput: typeName = "output"
            case kIOHIDElementTypeFeature: typeName = "feature"
            case kIOHIDElementTypeCollection: typeName = "collection"
            default: typeName = "type\(type)"
            }
            print("  \(typeName) reportID=\(IOHIDElementGetReportID(e)) page=0x\(String(IOHIDElementGetUsagePage(e), radix: 16)) usage=0x\(String(IOHIDElementGetUsage(e), radix: 16)) size=\(IOHIDElementGetReportSize(e)) count=\(IOHIDElementGetReportCount(e)) min=\(IOHIDElementGetLogicalMin(e)) max=\(IOHIDElementGetLogicalMax(e))")
        }
    }
    // battery element cached value
    if let arr = IOHIDDeviceCopyMatchingElements(device, nil, 0) {
        for idx in 0..<CFArrayGetCount(arr) {
            guard let p = CFArrayGetValueAtIndex(arr, idx) else { continue }
            let e = Unmanaged<IOHIDElement>.fromOpaque(p).takeUnretainedValue()
            if IOHIDElementGetType(e) == kIOHIDElementTypeInput_Misc, IOHIDElementGetReportID(e) == 3 {
                let pointer = UnsafeMutablePointer<Unmanaged<IOHIDValue>>.allocate(capacity: 1)
                defer { pointer.deallocate() }
                let r = IOHIDDeviceGetValue(device, e, pointer)
                let v = pointer.pointee.takeRetainedValue()
                print("cached report3: value=\(IOHIDValueGetIntegerValue(v)) ts=\(IOHIDValueGetTimeStamp(v)) result=0x\(String(UInt32(bitPattern: r), radix: 16))")
            }
        }
    }
    // direct get report 3
    var buf = [UInt8](repeating: 0, count: 64)
    var len = buf.count
    let r3 = IOHIDDeviceGetReport(device, kIOHIDReportTypeInput, 3, &buf, &len)
    print("GetReport(input,3): kr=0x\(String(UInt32(bitPattern: r3), radix: 16)) len=\(len) bytes=[\(hex(Array(buf.prefix(max(0,len)))))]")
}
IOHIDManagerClose(manager, 0)
