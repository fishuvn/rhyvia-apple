import Foundation
import RhyviaCore

enum CachedSongQueryEngine {
    static func toDomainGame(_ row: CachedGame) -> Game {
        Game(
            id: row.id,
            slug: row.slug,
            name: row.name,
            shortName: row.shortName,
            publisher: row.publisher,
            accentColor: row.accentColor,
            isActive: row.isActive,
            sortOrder: row.sortOrder,
            createdAt: row.createdAt
        )
    }

    static func toDomainSong(_ row: CachedSong) -> Song {
        let sortedCharts = row.charts.sorted { lhs, rhs in
            let leftVal = lhs.levelValue ?? .greatestFiniteMagnitude
            let rightVal = rhs.levelValue ?? .greatestFiniteMagnitude
            if leftVal != rightVal { return leftVal < rightVal }
            return lhs.id < rhs.id
        }
        return Song(
            id: row.id,
            gameID: row.gameID,
            gameSlug: row.gameSlug,
            gameName: row.gameName,
            externalID: row.externalID,
            title: row.title,
            artist: row.artist,
            genre: row.genre,
            bpmText: row.bpmText,
            versionAdded: row.versionAdded,
            releaseDate: row.releaseDate,
            jacketURL: row.jacketURL,
            youtubeURL: row.youtubeURL,
            isLocked: row.isLocked,
            charts: sortedCharts.map { chart in
                SongChart(
                    id: chart.id,
                    chartType: chart.chartType,
                    difficulty: chart.difficulty,
                    levelDisplay: chart.levelDisplay,
                    levelValue: chart.levelValue,
                    noteDesigner: chart.noteDesigner,
                    totalNotes: chart.totalNotes,
                    youtubeURL: chart.youtubeURL
                )
            },
            maxLevel: row.maxLevel,
            minLevel: row.minLevel
        )
    }

    static func filterAndPaginateSongs(
        _ allSongs: [Song],
        query: SongSearchQuery
    ) -> SongSearchResponse {
        let gameFiltered: [Song]
        if let slug = query.gameSlug {
            gameFiltered = allSongs.filter { $0.gameSlug.caseInsensitiveCompare(slug) == .orderedSame }
        } else {
            gameFiltered = allSongs
        }

        let facets: SongFacets? = query.includeFacets ? SongFacets(
            genres: Array(Set(gameFiltered.map(\.genre).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty })).sorted(),
            versions: Array(Set(gameFiltered.compactMap {
                $0.versionAdded?.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty })).sorted()
        ) : nil

        let matched = gameFiltered.filter { matchesFilters($0, query: query) }
        let sorted = sortSongs(matched, sort: query.sort)
        let totalCount = sorted.count
        let totalPages = totalCount == 0 ? 0 : Int(ceil(Double(totalCount) / Double(query.limit)))
        let offset = max(0, (query.page - 1) * query.limit)
        let pageItems: [Song]
        if offset >= totalCount {
            pageItems = []
        } else {
            pageItems = Array(sorted[offset..<min(offset + query.limit, totalCount)])
        }

        return SongSearchResponse(
            songs: pageItems,
            totalCount: totalCount,
            page: query.page,
            limit: query.limit,
            totalPages: totalPages,
            configured: true,
            facets: facets
        )
    }

    private static func matchesFilters(_ song: Song, query: SongSearchQuery) -> Bool {
        matchesMetadata(song, query: query) && matchesCharts(song, query: query)
    }

    private static func matchesMetadata(_ song: Song, query: SongSearchQuery) -> Bool {
        if let text = query.query {
            let hit = song.title.localizedCaseInsensitiveContains(text)
                || song.artist.localizedCaseInsensitiveContains(text)
                || song.genre.localizedCaseInsensitiveContains(text)
            if !hit { return false }
        }
        if let genre = query.genre, song.genre.caseInsensitiveCompare(genre) != .orderedSame {
            return false
        }
        if let version = query.version {
            guard let songVersion = song.versionAdded,
                  songVersion.caseInsensitiveCompare(version) == .orderedSame else {
                return false
            }
        }
        return true
    }

    private static func matchesCharts(_ song: Song, query: SongSearchQuery) -> Bool {
        guard query.difficulty != nil || query.minLevel != nil || query.maxLevel != nil else {
            return true
        }
        return song.charts.contains { chart in
            let diffOK = query.difficulty.map {
                chart.difficulty.caseInsensitiveCompare($0) == .orderedSame
            } ?? true
            let minOK = query.minLevel.map { minVal in
                guard let level = chart.levelValue else { return false }
                return level >= minVal
            } ?? true
            let maxOK = query.maxLevel.map { maxVal in
                guard let level = chart.levelValue else { return false }
                return level <= maxVal
            } ?? true
            return diffOK && minOK && maxOK
        }
    }

    private static func sortSongs(_ songs: [Song], sort: SongSortOption) -> [Song] {
        switch sort {
        case .releaseDateDesc:
            songs.sorted(by: compareByReleaseDateDesc)
        case .levelDesc:
            songs.sorted(by: compareByLevelDesc)
        case .levelAsc:
            songs.sorted(by: compareByLevelAsc)
        case .titleAsc:
            songs.sorted(by: compareByTitleAsc)
        }
    }

    private static func compareByReleaseDateDesc(_ lhs: Song, _ rhs: Song) -> Bool {
        let leftDate = lhs.releaseDate ?? ""
        let rightDate = rhs.releaseDate ?? ""
        if leftDate != rightDate { return leftDate > rightDate }
        return compareByTitleAsc(lhs, rhs)
    }

    private static func compareByLevelDesc(_ lhs: Song, _ rhs: Song) -> Bool {
        let leftVal = lhs.maxLevel ?? -.infinity
        let rightVal = rhs.maxLevel ?? -.infinity
        if leftVal != rightVal { return leftVal > rightVal }
        return compareByTitleAsc(lhs, rhs)
    }

    private static func compareByLevelAsc(_ lhs: Song, _ rhs: Song) -> Bool {
        let leftVal = lhs.minLevel ?? .infinity
        let rightVal = rhs.minLevel ?? .infinity
        if leftVal != rightVal { return leftVal < rightVal }
        return compareByTitleAsc(lhs, rhs)
    }

    private static func compareByTitleAsc(_ lhs: Song, _ rhs: Song) -> Bool {
        let leftTitle = lhs.title.lowercased()
        let rightTitle = rhs.title.lowercased()
        if leftTitle != rightTitle { return leftTitle < rightTitle }
        return lhs.id < rhs.id
    }
}
