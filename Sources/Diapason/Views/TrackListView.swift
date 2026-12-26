import SwiftUI

struct TrackListView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Navigation.self) private var navigation
    let collection: MusicCollection
    @State private var tracks: [Track] = []
    @State private var selection: Set<Track.ID> = []
    @State private var errorMessage: String?
    @State private var isLoading = false

    /// The Favorites list drops a song as soon as its heart is removed.
    private var shownTracks: [Track] {
        collection.kind == .favorites ? tracks.filter(library.isFavorite) : tracks
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Table(shownTracks, selection: $selection) {
                TableColumn("#") { track in
                    if player.current?.id == track.id {
                        Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                            .foregroundStyle(Color.accentColor)
                            .accessibilityLabel("Now playing")
                    } else {
                        Text(track.trackNumber.map(String.init) ?? "")
                            .foregroundStyle(.secondary)
                    }
                }
                .width(28)
                TableColumn("Title") { track in
                    Text(track.title)
                        .fontWeight(player.current?.id == track.id ? .semibold : .regular)
                }
                TableColumn("Artist", value: \.artist)
                TableColumn("Album", value: \.album)
                TableColumn("Format") { track in
                    Text(track.media?.format ?? "")
                        .foregroundStyle(.secondary)
                }
                .width(min: 80, ideal: 110)
                TableColumn("kbps") { track in
                    Text(track.media?.kbps.map(String.init) ?? "")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(48)
                TableColumn("Time") { track in
                    Text(track.duration.trackFormatted)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(56)
                TableColumn("") { track in
                    FavoriteButton(track: track)
                }
                .width(24)
            }
            .contextMenu(forSelectionType: Track.ID.self) { ids in
                Button("Play") { play(from: ids.first) }
                TrackMenuItems(tracks: selected(ids))
            } primaryAction: { ids in
                play(from: ids.first)
            }
        }
        .navigationTitle(collection.name)
        .overlay {
            if let errorMessage {
                ContentUnavailableView(
                    "Could not load tracks",
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorMessage)
                )
            }
        }
        .overlay {
            // A long list shows its first page while the other pages load.
            if isLoading, tracks.isEmpty {
                ProgressView()
            }
        }
        .task(id: collection.id) {
            tracks = []
            isLoading = true
            defer { isLoading = false }
            do {
                tracks = try await library.tracks(in: collection) { tracks = $0 }
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 20) {
            Group {
                if let symbol = collection.kind.symbol {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                        Image(systemName: symbol)
                            .font(.system(size: 64))
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                    }
                } else {
                    Artwork(
                        url: library.artworkURL(for: collection.hasArtwork ? collection.id : nil, size: 400),
                        cornerRadius: 8
                    )
                }
            }
            .frame(width: 160, height: 160)
            .shadow(radius: 4, y: 2)
            VStack(alignment: .leading, spacing: 6) {
                Text(collection.name)
                    .font(.title.bold())
                    .lineLimit(2)
                if let artist = library.artist(for: collection) {
                    Button(collection.subtitle) { navigation.show(artist: artist) }
                        .buttonStyle(.plain)
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .pointerStyle(.link)
                        .help("Go to Artist")
                        .accessibilityIdentifier("albumArtistLink")
                } else {
                    Text(collection.subtitle)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                Text("\(shownTracks.count) songs, \(shownTracks.reduce(0) { $0 + $1.duration }.trackFormatted)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Play", systemImage: "play.fill") { player.play(shownTracks) }
                        .accessibilityIdentifier("collectionPlayButton")
                        .buttonStyle(.borderedProminent)
                    Button("Shuffle", systemImage: "shuffle") {
                        player.isShuffled = true
                        player.play(shownTracks)
                    }
                    .buttonStyle(.bordered)
                    Menu {
                        Button("Play Next") { player.playNext(shownTracks) }
                        Button("Add to Queue") { player.addToQueue(shownTracks) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("More")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                // Play starts only after the full list loads, so it plays all the songs.
                .disabled(shownTracks.isEmpty || isLoading)
                .padding(.top, 8)
            }
            Spacer()
        }
        .padding(20)
    }

    /// The selected tracks in table order.
    private func selected(_ ids: Set<Track.ID>) -> [Track] {
        shownTracks.filter { ids.contains($0.id) }
    }

    private func play(from id: Track.ID?) {
        guard let index = shownTracks.firstIndex(where: { $0.id == id }) else {
            return
        }
        player.play(shownTracks, from: index)
    }
}
