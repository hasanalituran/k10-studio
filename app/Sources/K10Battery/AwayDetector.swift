import CoreGraphics

enum AwayDetector {
    /// True when the screen is locked, the display is asleep, or the user session is no
    /// longer on the console (fast user switching). macOS denies HID output reports while
    /// the screen is locked, so automatic refresh is suppressed whenever this is true.
    static func isAwayFromMac() -> Bool {
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return true }
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any] {
            if let locked = session["CGSSessionScreenIsLocked"] as? Bool, locked { return true }
            if let onConsole = session["kCGSSessionOnConsoleKey"] as? Bool, !onConsole { return true }
        }
        return false
    }
}
