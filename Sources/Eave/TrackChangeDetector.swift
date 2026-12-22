import Foundation

/// Decides when a new song starts playing, so the island can announce it.
struct TrackChangeDetector {
    private var lastPlayed: NowPlaying?
    /// Tracks announced in the last few seconds.
    private var announced: [(track: NowPlaying, date: Date)] = []

    var lastPlayedTrackKey: String? { lastPlayed?.trackKey }

    /// True only when `state` is playing and its track differs from the last
    /// played one. Paused states and `nil` never fire and keep it, so
    /// pause/resume of the same song stays quiet. Browsers can flip between
    /// titles, so a track is not announced twice within 10 s.
    mutating func observe(_ state: NowPlaying?, at date: Date = Date()) -> Bool {
        guard let state, state.isPlaying else { return false }
        defer { lastPlayed = state }
        guard let last = lastPlayed, !state.isSameTrack(as: last) else { return false }
        announced.removeAll { date.timeIntervalSince($0.date) >= 10 }
        guard !announced.contains(where: { $0.track.isSameTrack(as: state) }) else { return false }
        announced.append((state, date))
        return true
    }
}
