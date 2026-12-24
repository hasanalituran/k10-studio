import Foundation
import CoreFoundation

public enum PowerSourceDetails {
    /// Accessory power-source details so macOS lists the keyboard in Control Center → Batteries,
    /// the system Batteries widget and `pmset -g accps`.
    public static func make(percent: Int, serial: String) -> [String: Any] {
        [
            "Type": "Accessory Source",
            "Accessory Category": "Keyboard",
            "Accessory Identifier": serial,
            "Name": "Keychron K10",
            "Current Capacity": min(100, max(0, percent)),
            "Max Capacity": 100,
            "Power Source State": "Battery Power",
            "Is Charging": kCFBooleanFalse as Any,
            "Is Present": kCFBooleanTrue as Any,
            "Transport Type": "Bluetooth",
            "Vendor ID": 1452,
            "Product ID": 591,
            "Vendor ID Source": 2,
            "Low Warn Level": 15,
        ]
    }
}
