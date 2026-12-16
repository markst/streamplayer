import CoreMedia

extension CMTime {
    /// Nanosecond timescale, enough for exact seeks.
    init(seconds: TimeInterval) {
        self.init(seconds: seconds, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
    }

    var isValidCMTime: Bool {
        isValid == true &&
        isNegativeInfinity == false &&
        isPositiveInfinity == false &&
        isIndefinite == false &&
        isNumeric == true
    }

    /// `seconds`, or 0 when the time is invalid or indefinite (e.g. the player has no item).
    var finiteSeconds: TimeInterval {
        isValidCMTime ? seconds : 0
    }
}
