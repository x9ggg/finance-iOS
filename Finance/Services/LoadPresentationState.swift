import Foundation

/// Unified user-facing load state for every market-data surface.
/// Views and loaders map domain observations/errors into this closed set so
/// loading, cache, freshness, delay, offline, unsupported, and failure are never ambiguous.
enum LoadPresentationState: String, Equatable, CaseIterable {
    case loading
    case cached
    case fresh
    case delayed
    case stale
    case offline
    case unsupported
    case failed

    /// Resolve presentation state from the current value, in-flight flag, observation, and error.
    /// When a previous value remains on screen after a failed refresh, provenance from the value wins.
    static func resolve(
        hasValue: Bool,
        isLoading: Bool,
        observation: SourceObservation?,
        error: Error?
    ) -> LoadPresentationState {
        if hasValue, let observation {
            return from(observation: observation)
        }
        if let error {
            if case DataSourceError.unsupported = error {
                return .unsupported
            }
            return .failed
        }
        if isLoading || !hasValue {
            return .loading
        }
        // Value present without observation (e.g. synthetic local state) is treated as cached.
        return .cached
    }

    static func from(observation: SourceObservation) -> LoadPresentationState {
        switch observation.connectivity {
        case .offlineCache:
            return .offline
        case .staleCache:
            return .cached
        case .online:
            break
        }

        switch observation.delay {
        case .delayed:
            return .delayed
        case .bestEffort, .unknown:
            break
        }

        switch observation.freshness {
        case .fresh:
            return .fresh
        case .stale:
            return .stale
        case .closed:
            // Closed-session last print is still a trustworthy observation, not stale-by-age.
            return .fresh
        case .unknown:
            return .cached
        }
    }
}
