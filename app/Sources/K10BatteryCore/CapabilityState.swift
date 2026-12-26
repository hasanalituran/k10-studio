import Foundation

/// Why a live (zero-drop) battery read could not be completed.
public enum LiveReadFailureKind: Equatable {
    /// The keyboard/firmware does not match the analyzed build or device shape.
    case unsupported
    /// A transient read/device/timeout failure that may recover.
    case temporary
}

/// Capability/freshness of the zero-drop live battery path for the current connection.
public enum LiveRefreshStatus: Equatable {
    case unknown
    case live
    case unsupported(String)
    case failed(String)
}
