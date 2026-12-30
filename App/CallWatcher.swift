// SPDX-License-Identifier: GPL-3.0-or-later
import CallKit

/// Knows whether a call is ringing or in progress. iOS shares neither the number nor the name.
final class CallWatcher: NSObject, CXCallObserverDelegate {
    private let observer = CXCallObserver()
    private(set) var ringing = false
    private(set) var talking = false

    override init() {
        super.init()
        observer.setDelegate(self, queue: .main)
        refresh()
    }

    func callObserver(_ o: CXCallObserver, callChanged call: CXCall) { refresh() }

    private func refresh() {
        let calls = observer.calls.filter { !$0.hasEnded }
        ringing = calls.contains { !$0.hasConnected && !$0.isOutgoing }
        talking = calls.contains { $0.hasConnected }
    }
}
