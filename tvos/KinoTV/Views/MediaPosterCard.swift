import SwiftUI

/// Poster card matching the Kino web app's obsidian rim tile + giant sculptural Top 10 rank numeral.
struct MediaPosterCard: View {
    @Environment(LibraryStore.self) private var library
    let item: MediaItem
    var rank: Int? = nil
    var posterWidth: CGFloat = 248

    private var posterHeight: CGFloat { posterWidth * 1.5 }
    private var progress: WatchProgressEntry? { library.latestProgress(for: item) }
    private var isSaved: Bool { library.isSaved(item) }

    var body: some View {
        if let rank {
            rankedCard(rank: rank)
        } else {
            standardCard
        }
    }

    private var standardCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                posterImage
                    .frame(width: posterWidth, height: posterHeight)
                    .clipped()
                    .overlay(
                        LinearGradient(
                            colors: [.clear, .clear, Color.black.opacity(0.68)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.24), Color.white.opacity(0.08), Color.white.opacity(0.03)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.1
                            )
                    )

                // Top row: Kind badge (left) + Saved/Watched badges (right)
                VStack {
                    HStack(alignment: .top) {
                        Text(item.kind.label.uppercased())
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .tracking(0.9)
                            .foregroundStyle(Color.white.opacity(0.92))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))

                        Spacer()

                        HStack(spacing: 6) {
                            if isSaved {
                                Image(systemName: "bookmark.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(KinoTheme.accentSoft)
                                    .padding(7)
                                    .background(Color.black.opacity(0.74), in: Circle())
                                    .overlay(Circle().strokeBorder(KinoTheme.accentSoft.opacity(0.35), lineWidth: 1))
                            }
                            if progress?.completed == true {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .black))
                                    .foregroundStyle(KinoTheme.emerald)
                                    .padding(7)
                                    .background(Color.black.opacity(0.76), in: Circle())
                                    .overlay(Circle().strokeBorder(KinoTheme.emerald.opacity(0.35), lineWidth: 1))
                            }
                        }
                    }
                    .padding(12)
                    Spacer()
                }
                .frame(width: posterWidth, height: posterHeight)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if let rating = item.rating, rating > 0 {
                            HStack(spacing: 4) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(KinoTheme.gold)
                                Text(String(format: "%.1f", rating))
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundStyle(KinoTheme.textPrimary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                        }

                        if !item.displayYear.isEmpty {
                            Text(item.displayYear)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.86))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.black.opacity(0.64), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }

                    if let prog = progress, !prog.completed, prog.progressRatio > 0.04 {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.24))
                                Capsule()
                                    .fill(LinearGradient(colors: [KinoTheme.gold, .white], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(8, geo.size.width * prog.progressRatio))
                            }
                        }
                        .frame(height: 4)
                    }
                }
                .padding(12)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(KinoTheme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if let firstGenre = item.displayGenres.first {
                        Text(firstGenre)
                    } else {
                        Text(item.kind.label)
                    }
                    if let runtime = item.runtime, runtime > 0 {
                        Text("·").foregroundStyle(Color.white.opacity(0.28))
                        Text("\(runtime)m")
                    }
                }
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(KinoTheme.textMuted)
                .lineLimit(1)
            }
            .frame(width: posterWidth, alignment: .leading)
        }
    }

    private func rankedCard(rank: Int) -> some View {
        ZStack(alignment: .bottomLeading) {
            // Giant sculptural outline numeral tucked behind the left edge of the poster
            ZStack {
                Text("\(rank)")
                    .font(.system(size: rank == 10 ? 186 : 228, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.42))
                    .offset(x: -2, y: -2)
                Text("\(rank)")
                    .font(.system(size: rank == 10 ? 186 : 228, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.42))
                    .offset(x: 2, y: 2)
                Text("\(rank)")
                    .font(.system(size: rank == 10 ? 186 : 228, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.42))
                    .offset(x: -2, y: 2)
                Text("\(rank)")
                    .font(.system(size: rank == 10 ? 186 : 228, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.42))
                    .offset(x: 2, y: -2)
                Text("\(rank)")
                    .font(.system(size: rank == 10 ? 186 : 228, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(hex: "#080A12"))
            }
            .tracking(rank == 10 ? -12 : -4)
            .shadow(color: .black.opacity(0.92), radius: 18, y: 8)
            .offset(x: rank == 10 ? -14 : 0, y: 18)

            ZStack(alignment: .top) {
                posterImage
                    .frame(width: posterWidth, height: posterHeight)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.2), KinoTheme.border, Color.white.opacity(0.04)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1
                            )
                    )

                // Top crimson-to-indigo accent line on #1–#3 just like web TopTenRow
                if rank <= 3 {
                    LinearGradient(
                        colors: [Color(hex: "#EF4444"), Color(hex: "#F87171"), KinoTheme.accent],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(height: 4)
                    .clipShape(Capsule())
                    .padding(.horizontal, 10)
                }
            }
            .padding(.leading, rank == 10 ? 104 : 84)
        }
        .frame(width: posterWidth + (rank == 10 ? 104 : 84), height: posterHeight + 10, alignment: .bottomLeading)
    }

    private var posterImage: some View {
        AsyncImage(url: item.resolvedPosterURL) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            case .failure:
                placeholder
            case .empty:
                placeholder
                    .overlay(ProgressView().tint(.white.opacity(0.35)))
            @unknown default:
                placeholder
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [KinoTheme.surfaceElevated, KinoTheme.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 12) {
                Image(systemName: item.kind == .movie ? "film" : "tv")
                    .font(.system(size: 38))
                    .foregroundStyle(KinoTheme.textMuted)
                Text(item.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KinoTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .lineLimit(3)
            }
        }
    }
}

/// Widescreen 16:9 Continue Watching card showing the ACTUAL episode still when available.
struct ContinueWatchingCard: View {
    let entry: WatchProgressEntry
    var width: CGFloat = 398

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                AsyncImage(url: entry.resolvedThumbnailURL) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        LinearGradient(
                            colors: [KinoTheme.surfaceElevated, KinoTheme.surface],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
                .frame(width: width, height: width * 9 / 16)
                .clipped()

                LinearGradient(
                    colors: [Color.black.opacity(0.18), Color.black.opacity(0.32), Color.black.opacity(0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(entry.episodeLabel)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                        Spacer()
                        Text(entry.formattedPosition)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(KinoTheme.gold)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }

                    Spacer()

                    if let epTitle = entry.episodeTitle, !epTitle.isEmpty {
                        Text(epTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.94))
                            .lineLimit(1)
                    }

                    // Progress track with warm metallic highlight
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.24))
                            Capsule()
                                .fill(LinearGradient(colors: [KinoTheme.gold, .white], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, geo.size.width * entry.progressRatio))
                        }
                    }
                    .frame(height: 5)
                }
                .padding(16)

                // Subtle centered play indicator
                ZStack {
                    Circle()
                        .fill(Color.black.opacity(0.42))
                        .frame(width: 50, height: 50)
                    Circle()
                        .strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
                        .frame(width: 50, height: 50)
                    Image(systemName: "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: 2)
                }
            }
            .frame(width: width, height: width * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), KinoTheme.border, Color.white.opacity(0.04)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.1
                    )
            )

            Text(entry.title)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(KinoTheme.textPrimary)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
    }
}

/// Editorial horizontal shelf matching `ShelfRow` / `TopTenRow` on the web app.
struct MediaShelfRow: View {
    @Environment(LibraryStore.self) private var library
    let title: String
    var badge: String? = nil
    var subtitle: String? = nil
    let items: [MediaItem]
    var showRanks: Bool = false

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                KinoSectionHeader(title: title, badge: badge, subtitle: subtitle)
                    .padding(.horizontal, 68)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: showRanks ? 28 : 34) {
                        ForEach(Array(items.prefix(showRanks ? 10 : 20).enumerated()), id: \.element.uniqueKey) { index, item in
                            NavigationLink(value: item) {
                                MediaPosterCard(item: item, rank: showRanks ? index + 1 : nil)
                            }
                            .buttonStyle(KinoFocusCardStyle(cornerRadius: 20, scale: 1.05))
                            .contextMenu {
                                Button(library.isSaved(item) ? "Remove from My List" : "Add to My List") {
                                    library.toggleWatchlist(item)
                                }
                                Button(library.feedback(for: item) == "like" ? "Remove Like" : "Like") {
                                    library.toggleLike(item)
                                }
                                Button(library.feedback(for: item) == "dislike" ? "Undo Not Interested" : "Not Interested") {
                                    library.toggleDislike(item)
                                }
                                Button(library.latestProgress(for: item)?.completed == true ? "Mark Unwatched" : "Mark Watched") {
                                    library.markWatchedToggle(item)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 68)
                    .padding(.vertical, 28)
                }
            }
        }
    }
}

/// Reusable async team crest renderer for Sports cards & scoreboards.
struct KinoTeamLogo: View {
    let urlString: String?
    var size: CGFloat = 34

    var body: some View {
        if let url = sanitizeURL(urlString) {
            AsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size, height: size)
                        .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
                }
            }
        }
    }
}
