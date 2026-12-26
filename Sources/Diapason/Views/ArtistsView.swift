import SwiftUI

struct ArtistsView: View {
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var navigation

    var body: some View {
        @Bindable var navigation = navigation
        NavigationStack(path: $navigation.artistsPath) {
            List(library.artists) { artist in
                NavigationLink(value: artist) {
                    HStack(spacing: 12) {
                        Artwork(
                            url: library.artworkURL(for: artist.hasArtwork ? artist.id : nil, size: 120),
                            cornerRadius: 20
                        )
                        .frame(width: 40, height: 40)
                        Text(artist.name)
                    }
                    .padding(.vertical, 2)
                }
            }
            .navigationTitle("Artists")
            .navigationDestination(for: Artist.self) { artist in
                ArtistView(artist: artist)
            }
            .navigationDestination(for: MusicCollection.self) { album in
                TrackListView(collection: album)
            }
        }
    }
}

struct ArtistView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    let artist: Artist
    @State private var albums: [MusicCollection] = []
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            AlbumGrid(albums: albums)
        }
        .navigationTitle(artist.name)
        .overlay {
            if let errorMessage {
                ContentUnavailableView(
                    "Could not load albums",
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorMessage)
                )
            }
        }
        .task(id: artist.id) {
            do {
                albums = try await library.albums(by: artist)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Artwork(url: library.artworkURL(for: artist.hasArtwork ? artist.id : nil, size: 240), cornerRadius: 48)
                .frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 8) {
                Text(artist.name)
                    .font(.title.bold())
                    .lineLimit(2)
                Button("Play", systemImage: "play.fill", action: playShuffled)
                    .buttonStyle(.borderedProminent)
                    .help("Play the songs of this artist in random order")
                    .accessibilityIdentifier("artistPlayButton")
            }
            Spacer()
        }
        .padding(20)
    }

    /// Turns shuffle on and plays every song of the artist. The songs load only on request.
    private func playShuffled() {
        Task {
            do {
                let tracks = try await library.tracks(by: artist)
                player.isShuffled = true
                player.play(tracks)
            } catch {
                library.errorMessage = error.localizedDescription
            }
        }
    }
}
