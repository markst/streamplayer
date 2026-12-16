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
}
