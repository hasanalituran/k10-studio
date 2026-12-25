import Foundation
import K10BatteryCore

/// Writes a lighting theme to the keyboard over the USB HFD interface. One write at a time;
/// the packet list is snapshotted from the value-type theme before the async write starts.
final class LightingWriter {
    private(set) var isBusy = false
    private let queue = DispatchQueue(label: "dev.hasanalituran.k10battery.lighting-write", qos: .userInitiated)

    /// Completion is called on the main thread.
    func apply(_ theme: LightingTheme, completion: @escaping (Result<Void, HFDWriteError>) -> Void) {
        guard !isBusy else {
            completion(.failure(.busy))
            return
        }
        isBusy = true
        let packets = HFDProtocol.packets(for: theme)
        guard let opened = HFDSession.openKeyboard() else {
            isBusy = false
            completion(.failure(.deviceUnavailable))
            return
        }
        queue.async { [weak self] in
            let result = HFDSession.send(packets: packets, to: opened.device)
            _ = opened.manager
            DispatchQueue.main.async {
                self?.isBusy = false
                completion(result)
            }
        }
    }
}
