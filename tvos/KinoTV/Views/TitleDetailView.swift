import SwiftUI

struct TitleDetailView: View {
    @Environment(LibraryStore.self) private var library
    let item: MediaItem
    let onPlayStream: (PlayableStream) -> Void
    var onOpenInBrowser: ((String) -> Void)? = nil

    @State private var details: TitleDetails?
    @State private var similarItems: [MediaItem] = []
    @State private var selectedSeason = 1
    @State private var isLoading = true
    @State private var showDirectStreamPrompt = false
    @State private var pendingEpisode: EpisodeItem? = nil
    @State private var directStreamURL = ""
    @State private var directStreamError: String?
    @State private var detailsRequestId = 0

    private var latestProgress: WatchProgressEntry? {
        library.latestProgress(for: item)
    }

    private var seasonProgress: WatchProgressEntry? {
        library.latestProgress(for: item, season: selectedSeason)
    }

    private var canResume: Bool {
        guard let prog = seasonProgress else { return false }
        return !prog.completed && prog.position >= 10
    }

    private var nextUpEpisode: (season: Int, episode: Int, title: String?)? {
        guard item.kind == .tv || item.kind == .anime,
              let prog = seasonProgress,
              prog.completed,
              let episodes = details?.episodes else { return nil }
        let nextNum = prog.episode + 1
        if let nextEp = episodes.first(where: { $0.number == nextNum }) {
            return (selectedSeason, nextEp.number, nextEp.title)
        }
        return nil
    }

    private var currentFeedback: String? {
        library.feedback(for: item)
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 44) {
                heroHeader

                // Cast & Directors with real TMDB headshots + character names
                if (details?.castProfiles?.isEmpty == false) || (details?.cast?.isEmpty == false) {
                    let castBadge: String? = {
                        guard let count = details?.castProfiles?.count, count > 0 else { return nil }
                        return "\(count) billed"
                    }()
                    VStack(alignment: .leading, spacing: 18) {
                        KinoSectionHeader(
                            title: "Cast & Crew",
                            badge: castBadge
                        )
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 16) {
                                if let directors = details?.directors {
                                    ForEach(directors.prefix(3), id: \.self) { name in
                                        castPortraitCard(name: name, role: "Director", photoUrl: nil, isDirector: true)
                                    }
                                }
                                if let profiles = details?.castProfiles, !profiles.isEmpty {
                                    ForEach(profiles.prefix(16)) { member in
                                        castPortraitCard(
                                            name: member.name,
                                            role: member.character?.isEmpty == false ? member.character! : "Cast",
                                            photoUrl: member.photoUrl,
                                            isDirector: false
                                        )
                                    }
                                } else if let cast = details?.cast {
                                    ForEach(cast.prefix(12), id: \.self) { name in
                                        castPortraitCard(name: name, role: "Cast", photoUrl: nil, isDirector: false)
                                    }
                                }
                            }
                            .padding(.vertical, 8)
                        }
                    }
                    .padding(.horizontal, 68)
                }

                // Seasons & Episodes with stills, progress bars, and Watched toggles
                if (item.kind == .tv || item.kind == .anime),
                   let seasons = details?.seasons,
                   !seasons.isEmpty {
                    episodesSection(seasons: seasons)
                } else if isLoading {
                    KinoSkeletonShelf(count: 4, width: 320, height: 180)
                }

                // More Like This recommendations
                if !similarItems.isEmpty {
                    MediaShelfRow(
                        title: "More Like This",
                        badge: "Recommended",
                        subtitle: "Similar titles you might enjoy next",
                        items: similarItems
                    )
                    .focusSection()
                }

                Spacer(minLength: 72)
            }
        }
        .background(KinoBackdropCanvas())
        .sheet(isPresented: $showDirectStreamPrompt) {
            directStreamSheet
        }
        .task {
            if let prog = latestProgress { selectedSeason = prog.season }
            await loadDetails(season: selectedSeason)
        }
    }

    private var heroHeader: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: sanitizeURL(details?.backdropUrl) ?? item.resolvedBackdropURL) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(
                        colors: [KinoTheme.surfaceElevated, KinoTheme.background],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 600)
            .clipped()
            .layoutPriority(-1)

            LinearGradient(
                colors: [
                    KinoTheme.background.opacity(0.20),
                    KinoTheme.background.opacity(0.76),
                    KinoTheme.background
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            LinearGradient(
                colors: [KinoTheme.background.opacity(0.94), KinoTheme.background.opacity(0.32), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )

            HStack(alignment: .bottom, spacing: 46) {
                AsyncImage(url: sanitizeURL(details?.posterUrl) ?? item.resolvedPosterURL) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        KinoTheme.surfaceElevated
                    }
                }
                .frame(width: 268, height: 402)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.75), radius: 28, y: 14)

                VStack(alignment: .leading, spacing: 16) {
                    Text(details?.title ?? item.title)
                        .font(.system(size: 56, weight: .bold))
                        .tracking(-0.8)
                        .foregroundStyle(KinoTheme.textPrimary)
                        .shadow(color: .black.opacity(0.65), radius: 18, y: 6)
                        .lineLimit(2)

                    HStack(spacing: 12) {
                        Text(item.kind.label.uppercased())
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .tracking(1.1)
                            .foregroundStyle(KinoTheme.accentSoft)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(KinoTheme.accent.opacity(0.22), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(KinoTheme.accentSoft.opacity(0.4), lineWidth: 1))

                        if let status = details?.status, !status.isEmpty {
                            Text(status.uppercased())
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .tracking(1.0)
                                .foregroundStyle(status.lowercased().contains("returning") ? KinoTheme.emerald : KinoTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                        }

                        if let year = details?.year ?? item.year, !year.isEmpty {
                            Text(year)
                        }
                        if let runtime = details?.runtime ?? item.runtime, runtime > 0 {
                            Text("·").foregroundStyle(Color.white.opacity(0.3))
                            Text("\(runtime) min")
                        }
                        if let rating = details?.rating ?? item.rating, rating > 0 {
                            Text("·").foregroundStyle(Color.white.opacity(0.3))
                            HStack(spacing: 5) {
                                Image(systemName: "star.fill").foregroundStyle(KinoTheme.gold)
                                Text(String(format: "%.1f", rating)).foregroundStyle(KinoTheme.textPrimary)
                                if let votes = details?.voteCount, votes >= 20 {
                                    Text("(\(votes >= 1000 ? String(format: "%.1fk", Double(votes) / 1000.0) : "\(votes)"))")
                                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                                        .foregroundStyle(KinoTheme.textMuted)
                                }
                            }
                        }
                    }
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .foregroundStyle(KinoTheme.textSecondary)

                    let genres = details?.genres ?? item.displayGenres
                    if !genres.isEmpty {
                        Text(genres.joined(separator: "  ·  "))
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(KinoTheme.accentSoft)
                    }

                    if let tagline = details?.tagline, !tagline.isEmpty {
                        Text("“\(tagline)”")
                            .font(.system(size: 19, weight: .medium))
                            .italic()
                            .foregroundStyle(Color(hex: "#E6E9F2").opacity(0.88))
                            .lineLimit(1)
                    }

                    Text(details?.overview ?? item.displaySynopsis)
                        .font(.system(size: 19))
                        .foregroundStyle(Color(hex: "#D1D6E0").opacity(0.92))
                        .lineLimit(4)
                        .frame(maxWidth: 940, alignment: .leading)

                    HStack(spacing: 14) {
                        Button {
                            if let nextUp = nextUpEpisode {
                                let still = details?.episodes?.first(where: { $0.number == nextUp.episode })?.stillUrl
                                playTitle(
                                    season: nextUp.season,
                                    episode: nextUp.episode,
                                    episodeTitle: nextUp.title,
                                    episodeStillUrl: still,
                                    startTime: 0,
                                    forceBackup: false
                                )
                            } else {
                                let epNum = seasonProgress?.episode ?? 1
                                let epObj = details?.episodes?.first(where: { $0.number == epNum })
                                playTitle(
                                    season: selectedSeason,
                                    episode: epNum,
                                    episodeTitle: epObj?.title ?? seasonProgress?.episodeTitle,
                                    episodeStillUrl: epObj?.stillUrl ?? seasonProgress?.episodeStillUrl,
                                    startTime: canResume ? (seasonProgress?.position ?? 0) : 0,
                                    forceBackup: false
                                )
                            }
                        } label: {
                            let ctaTitle: String = {
                                if let nextUp = nextUpEpisode {
                                    return "Next Up · S\(nextUp.season)E\(nextUp.episode)"
                                }
                                if let prog = seasonProgress, canResume {
                                    return item.kind == .movie
                                        ? "Resume \(prog.formattedPosition)"
                                        : "Resume S\(prog.season)E\(prog.episode)"
                                }
                                return item.kind == .movie ? "Watch Now" : "Play S\(selectedSeason)E1"
                            }()
                            Label(ctaTitle, systemImage: "play.fill")
                                .font(.system(size: 19, weight: .bold))
                        }
                        .buttonStyle(KinoPrimaryPillButtonStyle())

                        if item.kind != .anime {
                            Button {
                                let epNum = nextUpEpisode?.episode ?? seasonProgress?.episode ?? 1
                                let epObj = details?.episodes?.first(where: { $0.number == epNum })
                                playTitle(
                                    season: selectedSeason,
                                    episode: epNum,
                                    episodeTitle: nextUpEpisode?.title ?? epObj?.title,
                                    episodeStillUrl: epObj?.stillUrl,
                                    startTime: canResume ? (seasonProgress?.position ?? 0) : 0,
                                    forceBackup: true
                                )
                            } label: {
                                Label("Alternate Server", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 17, weight: .semibold))
                            }
                            .buttonStyle(KinoAccentPillButtonStyle())
                        }

                        Button {
                            library.toggleWatchlist(item)
                        } label: {
                            Label(
                                library.isSaved(item) ? "In My List" : "My List",
                                systemImage: library.isSaved(item) ? "checkmark" : "plus"
                            )
                            .font(.system(size: 18, weight: .semibold))
                        }
                        .buttonStyle(KinoGlassPillButtonStyle())

                        Button {
                            library.toggleLike(item)
                        } label: {
                            Image(systemName: currentFeedback == "like" ? "hand.thumbsup.fill" : "hand.thumbsup")
                                .foregroundStyle(currentFeedback == "like" ? KinoTheme.emerald : KinoTheme.textPrimary)
                        }
                        .buttonStyle(KinoGlassPillButtonStyle())

                        Button {
                            library.toggleDislike(item)
                        } label: {
                            Image(systemName: currentFeedback == "dislike" ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                .foregroundStyle(currentFeedback == "dislike" ? KinoTheme.live : KinoTheme.textPrimary)
                        }
                        .buttonStyle(KinoGlassPillButtonStyle())

                        Button {
                            pendingEpisode = nil
                            showDirectStreamPrompt = true
                        } label: {
                            Image(systemName: "link")
                        }
                        .buttonStyle(KinoGlassPillButtonStyle())
                    }
                    .padding(.top, 8)
                    .focusSection()

                    // Server & Subtitle selector matching TheaterPlayer.tsx
                    if item.kind != .anime {
                        VStack(alignment: .leading, spacing: 10) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    Text("SOURCE")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(KinoTheme.textMuted)
                                        .frame(width: 82, alignment: .leading)
                                    ForEach(KinoPlayerURL.vidfastServers, id: \.self) { srv in
                                        Button(srv) {
                                            library.preferredServer = (library.preferredServer == srv) ? "" : srv
                                        }
                                        .buttonStyle(KinoSegmentButtonStyle(isActive: library.preferredServer == srv))
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                            .focusSection()

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    Text("SUBTITLE")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(KinoTheme.textMuted)
                                        .frame(width: 82, alignment: .leading)
                                    ForEach(KinoPlayerURL.subtitleOptions, id: \.code) { opt in
                                        Button(opt.label) {
                                            library.preferredSubtitle = opt.code
                                        }
                                        .buttonStyle(KinoSegmentButtonStyle(isActive: library.preferredSubtitle == opt.code))
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                            .focusSection()
                        }
                        .padding(.top, 6)
                    }
                }
            }
            .padding(.horizontal, 68)
            .padding(.bottom, 36)
        }
    }

    private func castPortraitCard(name: String, role: String, photoUrl: String?, isDirector: Bool) -> some View {
        let initials = name
            .split(separator: " ")
            .prefix(2)
            .compactMap { $0.first }
            .map(String.init)
            .joined()
            .uppercased()

        return HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: isDirector
                                ? [KinoTheme.accent.opacity(0.65), KinoTheme.accentDeep.opacity(0.8)]
                                : [Color(hex: "#252B3F"), Color(hex: "#141826")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                if let url = sanitizeURL(photoUrl) {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            Text(initials.isEmpty ? "•" : initials)
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.85))
                        }
                    }
                } else if isDirector {
                    Image(systemName: "megaphone.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(KinoTheme.gold)
                } else {
                    Text(initials.isEmpty ? "•" : initials)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.85))
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(Circle())
            .overlay(
                Circle().strokeBorder(
                    isDirector ? KinoTheme.gold.opacity(0.55) : Color.white.opacity(0.20),
                    lineWidth: 1.5
                )
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(KinoTheme.textPrimary)
                    .lineLimit(1)
                Text(role)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isDirector ? KinoTheme.gold : KinoTheme.textMuted)
                    .lineLimit(1)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 18)
        .padding(.vertical, 8)
        .kinoPanel(cornerRadius: 18)
    }

    private func episodesSection(seasons: [SeasonSummary]) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                KinoSectionHeader(
                    title: "Episodes",
                    badge: "\(seasons.count) \(seasons.count == 1 ? "season" : "seasons")",
                    subtitle: "Select any episode to launch with Ad Shield"
                )
                Spacer()
                if let episodes = details?.episodes, !episodes.isEmpty {
                    Button {
                        library.markSeasonWatched(item: item, season: selectedSeason, episodes: episodes)
                    } label: {
                        Label("Mark Season Watched", systemImage: "checkmark.circle")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .buttonStyle(KinoGlassPillButtonStyle())
                }
            }
            .padding(.horizontal, 68)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(seasons) { season in
                        Button {
                            selectedSeason = season.season
                            Task { await loadDetails(season: season.season) }
                        } label: {
                            HStack(spacing: 8) {
                                Text("Season \(season.season)")
                                if season.episodes > 0 {
                                    Text("\(season.episodes) ep")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .opacity(0.75)
                                }
                            }
                        }
                        .buttonStyle(KinoSegmentButtonStyle(isActive: selectedSeason == season.season))
                    }
                }
                .padding(7)
                .kinoPanel(cornerRadius: 16)
                .padding(.horizontal, 68)
                .padding(.vertical, 6)
            }

            if let episodes = details?.episodes, !episodes.isEmpty {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(episodes) { ep in
                        episodeRow(ep)
                    }
                }
                .padding(.horizontal, 68)
            }
        }
    }

    private func episodeRow(_ ep: EpisodeItem) -> some View {
        let epProg = library.episodeProgress(for: item, season: selectedSeason, episode: ep.number)
        let watched = epProg?.completed == true

        return HStack(spacing: 22) {
            Button {
                playTitle(
                    season: selectedSeason,
                    episode: ep.number,
                    episodeTitle: ep.title,
                    episodeStillUrl: ep.stillUrl,
                    startTime: watched ? 0 : (epProg?.position ?? 0),
                    forceBackup: false
                )
            } label: {
                HStack(alignment: .center, spacing: 26) {
                    // Rich 16:9 actual episode still artwork
                    ZStack {
                        AsyncImage(url: sanitizeURL(ep.stillUrl) ?? item.resolvedBackdropURL) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            default:
                                LinearGradient(
                                    colors: [KinoTheme.surfaceElevated, KinoTheme.surface],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                .overlay(
                                    Image(systemName: "film")
                                        .font(.system(size: 28))
                                        .foregroundStyle(KinoTheme.textMuted.opacity(0.6))
                                )
                            }
                        }
                        .frame(width: 296, height: 166)
                        .clipped()

                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.25), Color.black.opacity(0.76)],
                            startPoint: .top,
                            endPoint: .bottom
                        )

                        // Corner episode number & subtle play badge
                        VStack {
                            HStack {
                                Text("S\(selectedSeason) · E\(ep.number)")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .tracking(0.8)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                                Spacer()
                                if watched {
                                    HStack(spacing: 4) {
                                        Image(systemName: "checkmark.circle.fill")
                                        Text("WATCHED")
                                    }
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(KinoTheme.emerald)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }
                            }
                            Spacer()
                            if let epProg {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.white.opacity(0.24))
                                        Capsule()
                                            .fill(watched ? KinoTheme.emerald : KinoTheme.gold)
                                            .frame(width: max(8, geo.size.width * epProg.progressRatio))
                                    }
                                }
                                .frame(height: 4)
                            }
                        }
                        .padding(12)

                        // Centered subtle play glass ring
                        ZStack {
                            Circle()
                                .fill(Color.black.opacity(0.45))
                                .frame(width: 48, height: 48)
                            Circle()
                                .strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
                                .frame(width: 48, height: 48)
                            Image(systemName: "play.fill")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                                .offset(x: 2)
                        }
                    }
                    .frame(width: 296, height: 166)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 12, y: 6)

                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 12) {
                            Text(ep.title)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(KinoTheme.textPrimary)
                                .lineLimit(1)
                        }

                        // Rich episode metadata line: Air date · Rating · Runtime
                        HStack(spacing: 12) {
                            if let air = ep.formattedAirDate {
                                Text(air)
                            }
                            if let rating = ep.rating, rating > 0 {
                                HStack(spacing: 4) {
                                    Image(systemName: "star.fill")
                                        .foregroundStyle(KinoTheme.gold)
                                        .font(.system(size: 12))
                                    Text(String(format: "%.1f", rating))
                                        .foregroundStyle(KinoTheme.textPrimary)
                                }
                            }
                            if let runtime = ep.runtime, runtime > 0 {
                                HStack(spacing: 4) {
                                    Image(systemName: "clock")
                                        .font(.system(size: 12))
                                    Text("\(runtime) min")
                                }
                            }
                        }
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(KinoTheme.textMuted)

                        if let overview = ep.overview, !overview.isEmpty {
                            Text(overview)
                                .font(.system(size: 16))
                                .foregroundStyle(KinoTheme.textSecondary)
                                .lineLimit(3)
                        }
                    }

                    Spacer(minLength: 10)
                }
                .padding(16)
                .kinoPanel(cornerRadius: 20)
            }
            .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.02))

            Button {
                library.upsertProgress(
                    item: item,
                    season: selectedSeason,
                    episode: ep.number,
                    episodeTitle: ep.title,
                    position: watched ? 0 : Double((ep.runtime ?? 42) * 60),
                    duration: Double((ep.runtime ?? 42) * 60),
                    completed: !watched,
                    episodeStillUrl: ep.stillUrl
                )
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: watched ? "eye.slash" : "eye")
                        .font(.system(size: 20, weight: .semibold))
                    Text(watched ? "Unwatch" : "Watched")
                        .font(.system(size: 11, weight: .semibold))
                }
                .frame(width: 72)
            }
            .buttonStyle(KinoGlassPillButtonStyle())
        }
    }

    private var directStreamSheet: some View {
        let epTitle = pendingEpisode?.title
        let epNum = pendingEpisode?.number ?? latestProgress?.episode ?? 1

        return VStack(spacing: 28) {
            Text(pendingEpisode != nil ? "\(item.title) · S\(selectedSeason)E\(epNum)" : "Play \(item.title)")
                .font(.title2.bold())
                .foregroundStyle(KinoTheme.textPrimary)

            Text("Enter a direct streaming link to play inside the built-in HD player:")
                .font(.callout)
                .foregroundStyle(KinoTheme.textSecondary)
                .multilineTextAlignment(.center)

            TextField("https://example.com/stream", text: $directStreamURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .frame(maxWidth: 900)

            if let directStreamError {
                Text(directStreamError)
                    .font(.caption)
                    .foregroundStyle(KinoTheme.live)
            }

            HStack(spacing: 20) {
                Button("Play Now") {
                    guard let stream = PlayableStream(
                        title: item.title,
                        subtitle: epTitle ?? item.kind.label,
                        urlString: directStreamURL,
                        isLive: false,
                        mediaItem: item,
                        season: selectedSeason,
                        episode: epNum,
                        episodeTitle: epTitle
                    ) else {
                        directStreamError = "Enter a valid https:// or http:// stream URL."
                        return
                    }
                    library.upsertProgress(
                        item: item,
                        season: selectedSeason,
                        episode: epNum,
                        episodeTitle: epTitle,
                        position: 10,
                        duration: Double((details?.runtime ?? item.runtime ?? 100) * 60),
                        streamUrl: directStreamURL
                    )
                    directStreamError = nil
                    showDirectStreamPrompt = false
                    onPlayStream(stream)
                }
                .buttonStyle(KinoPrimaryPillButtonStyle())

                Button("Save & Play") {
                    guard library.addCustomStream(name: item.title, category: item.kind.label, urlString: directStreamURL),
                          let stream = PlayableStream(
                            title: item.title,
                            subtitle: epTitle ?? item.kind.label,
                            urlString: directStreamURL,
                            isLive: false,
                            mediaItem: item,
                            season: selectedSeason,
                            episode: epNum,
                            episodeTitle: epTitle
                          ) else {
                        directStreamError = "Enter a valid https:// or http:// stream URL."
                        return
                    }
                    directStreamError = nil
                    showDirectStreamPrompt = false
                    onPlayStream(stream)
                }
                .buttonStyle(KinoGlassPillButtonStyle())

                Button("Cancel") {
                    showDirectStreamPrompt = false
                }
                .buttonStyle(KinoGlassPillButtonStyle())
            }
        }
        .padding(60)
        .background(KinoBackdropCanvas())
    }

    private func playTitle(
        season: Int,
        episode: Int,
        episodeTitle: String? = nil,
        episodeStillUrl: String? = nil,
        startTime: Double = 0,
        forceBackup: Bool = false
    ) {
        let savedStream = library.episodeProgress(for: item, season: season, episode: episode)?.streamUrl
        let resolvedStill = episodeStillUrl ?? details?.episodes?.first(where: { $0.number == episode })?.stillUrl
        let durationSeconds = Double((details?.runtime ?? item.runtime ?? 105) * 60)
        let subLabel = item.kind == .movie ? nil : "S\(season) · E\(episode)\(episodeTitle.map { " · \($0)" } ?? "")"

        let candidates = StreamAnalyser.candidates(
            for: item,
            season: season,
            episode: episode,
            startTime: startTime,
            preferredServer: library.preferredServer,
            subtitleLang: library.preferredSubtitle,
            savedDirectURL: savedStream,
            forceBackupFirst: forceBackup
        )

        library.streamAnalyser.launchFastest(
            title: item.title,
            subtitle: "Checking \(candidates.count) servers for fastest start…",
            candidates: candidates,
            cacheKey: "media:\(item.uniqueKey):s\(season)e\(episode)"
        ) { winner, ordered in
            library.upsertProgress(
                item: item,
                season: season,
                episode: episode,
                episodeTitle: episodeTitle,
                position: max(startTime, 10),
                duration: durationSeconds,
                streamUrl: winner.isDirectVideo ? winner.urlString : nil,
                episodeStillUrl: resolvedStill
            )

            if winner.isDirectVideo,
               let stream = PlayableStream(
                id: "\(item.uniqueKey):s\(season)e\(episode)",
                title: item.title,
                subtitle: episodeTitle ?? item.kind.label,
                urlString: winner.urlString,
                isLive: false,
                resumeSeconds: startTime,
                mediaItem: item,
                season: season,
                episode: episode,
                episodeTitle: episodeTitle,
                fallbackURLs: ordered.filter { $0.isDirectVideo && $0.urlString != winner.urlString }.map(\.urlString)
               ) {
                onPlayStream(stream)
                return
            }

            let alt = ordered.dropFirst().first?.urlString
            library.activeTheaterSession = TheaterSession(
                primaryURL: winner.urlString,
                alternateURL: alt,
                title: item.title,
                subtitle: subLabel,
                mediaItem: item,
                season: season,
                episode: episode,
                episodeTitle: episodeTitle,
                durationSeconds: durationSeconds,
                isBackupActive: winner.isBackup,
                candidates: ordered,
                activeCandidateIndex: 0,
                episodeStillUrl: resolvedStill
            )

            if let onOpenInBrowser {
                onOpenInBrowser(winner.urlString)
            } else {
                pendingEpisode = episodeTitle.map { EpisodeItem(number: episode, title: $0, overview: nil, stillUrl: resolvedStill, runtime: nil) }
                showDirectStreamPrompt = true
            }
        }
    }

    @MainActor
    private func loadDetails(season: Int) async {
        detailsRequestId += 1
        let reqId = detailsRequestId
        isLoading = true
        do {
            let loaded = try await library.api.fetchTitleDetails(
                base: library.serverURL,
                kind: item.kind,
                id: item.id,
                season: season
            )
            guard reqId == detailsRequestId else { return }
            details = loaded
        } catch {
            // Keep basic card metadata visible
        }
        if reqId == detailsRequestId && similarItems.isEmpty && (item.kind == .movie || item.kind == .tv) {
            if let recs = try? await library.api.fetchRecommendations(base: library.serverURL, kind: item.kind, id: item.id),
               reqId == detailsRequestId {
                similarItems = recs.results.filter { $0.uniqueKey != item.uniqueKey && !library.dislikedKeys.contains($0.uniqueKey) }
            }
        }
        if reqId == detailsRequestId {
            isLoading = false
        }
    }
}
