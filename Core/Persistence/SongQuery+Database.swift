import Foundation
import iMusicCore
import SwiftData

// A song list as a database request, so a page of a long list loads only its own rows.

extension SongQuery {
    /// Made part by part from the same expressions that `#Predicate` makes. So a request has only the
    /// tests it needs, and the compiler is not held up by one long expression.
    var predicate: Predicate<Track> {
        Predicate<Track> { track in
            var tests: [any StandardPredicateExpression<Bool>] = [
                PredicateExpressions.build_Equal(lhs: PredicateExpressions.build_KeyPath(root: track, keyPath: \.removalRequestedAt),
                                                 rhs: PredicateExpressions.build_NilLiteral()),
            ]
            func require(_ path: any KeyPath<Track, Bool> & Sendable) {
                tests.append(PredicateExpressions.build_KeyPath(root: track, keyPath: path))
            }
            func require<Value: Equatable & Codable & Sendable>(_ path: any KeyPath<Track, Value> & Sendable, equals value: Value) {
                tests.append(PredicateExpressions.build_Equal(lhs: PredicateExpressions.build_KeyPath(root: track, keyPath: path),
                                                              rhs: PredicateExpressions.build_Arg(value)))
            }
            func require(_ path: any KeyPath<Track, Int> & Sendable, atLeast value: Int) {
                tests.append(PredicateExpressions.build_Comparison(
                    lhs: PredicateExpressions.build_KeyPath(root: track, keyPath: path),
                    rhs: PredicateExpressions.build_Arg(value), op: .greaterThanOrEqual))
            }

            if mergesDuplicates { require(\.isPreferredCopy) }
            if filter.isFavorite { require(\.isFavorite) }
            if filter.isAvailable { require(\.availabilityRaw, equals: Availability.ready.rawValue) }
            if filter.isNeverPlayed { require(\.playCount, equals: 0) }
            if order == .recentlyPlayed || order == .mostPlayed { require(\.playCount, atLeast: 1) }
            if filter.isHiRes { require(\.quality, equals: 2) } else if filter.isLossless { require(\.quality, atLeast: 1) }
            if let source = filter.sourceID { require(\.sourceID, equals: source) }
            if let codec = filter.codec { require(\.codecRaw, equals: codec.rawValue) }
            return tests.dropFirst().reduce(tests[0], Self.both)
        }
    }

    private static func both(
        _ a: any StandardPredicateExpression<Bool>, _ b: any StandardPredicateExpression<Bool>
    ) -> any StandardPredicateExpression<Bool> {
        func join(_ a: some StandardPredicateExpression<Bool>, _ b: some StandardPredicateExpression<Bool>)
            -> any StandardPredicateExpression<Bool> { PredicateExpressions.build_Conjunction(lhs: a, rhs: b) }
        return join(a, b)
    }

    var descriptor: FetchDescriptor<Track> {
        // The sort columns are ready for a plain comparison, and only that can use their index.
        func text(_ path: any KeyPath<Track, String> & Sendable) -> SortDescriptor<Track> { SortDescriptor(path, comparator: .lexical) }
        let end = [text(\.sortTitle), text(\.locationKey)]
        let inAlbum = [SortDescriptor<Track>(\.discNumber), SortDescriptor<Track>(\.trackNumber)]
        let sort: [SortDescriptor<Track>] = switch order {
        case .title: end
        case .artist: [text(\.sortArtist), text(\.sortAlbum)] + inAlbum + end
        case .album: [text(\.sortAlbum), text(\.sortArtist)] + inAlbum + end
        case .recentlyAdded: [SortDescriptor(\.addedAt, order: .reverse)] + end
        case .recentlyPlayed: [SortDescriptor(\.lastPlayedAt, order: .reverse)] + end
        case .mostPlayed: [SortDescriptor(\.playCount, order: .reverse)] + end
        }
        var fetch = FetchDescriptor<Track>(predicate: predicate, sortBy: sort)
        fetch.fetchLimit = limit
        fetch.fetchOffset = offset
        return fetch
    }
}
