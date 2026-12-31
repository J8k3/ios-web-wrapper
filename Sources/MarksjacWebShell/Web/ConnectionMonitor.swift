import Foundation
import Network

/// Reports each time the device goes from no connection to having one.
@MainActor
final class ConnectionMonitor {
    private let monitor = NWPathMonitor()
    private var wasOnline: Bool?
    private let onReconnect: () -> Void

    init(onReconnect: @escaping () -> Void) {
        self.onReconnect = onReconnect
        monitor.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            Task { @MainActor in self?.update(isOnline: isOnline) }
        }
        monitor.start(queue: DispatchQueue(label: "MarksjacWebShell.connection"))
    }

    deinit { monitor.cancel() }

    func update(isOnline: Bool) {
        defer { wasOnline = isOnline }
        if isOnline, wasOnline == false { onReconnect() }
    }
}
