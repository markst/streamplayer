import Foundation

/// Spins the main run loop so `receive(on: DispatchQueue.main)` hops and throttles can deliver.
func settle(_ seconds: TimeInterval = 0.05) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
}
