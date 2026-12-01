/// Decides when a new song starts playing, so the island can announce it.
struct TrackChangeDetector {
    private(set) var lastPlayedTrackKey: String?

    /// True only when `state` is playing and its track differs from the last
    /// played one. Paused states and `nil` never fire and keep the key, so
    /// pause/resume of the same song stays quiet.
    mutating func observe(_ state: NowPlaying?) -> Bool {
        guard let state, state.isPlaying else { return false }
        defer { lastPlayedTrackKey = state.trackKey }
        guard let last = lastPlayedTrackKey else { return false }
        return last != state.trackKey
    }
}
