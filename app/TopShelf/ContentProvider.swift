//
//  ContentProvider.swift
//  TopShelf
//
//  Created by Maciej Płoński on 06/01/2026.
//

import ImmichAPI
import KeychainHelper
import TVServices

class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        guard
            let albums = try? await ImmichClient.shared.findAlbums(
                order: .fromNewest
            )
        else {
            return nil
        }

        let style = KeychainHelper.loadTopShelfStyle()
        let picked: [AlbumSummary]
        switch KeychainHelper.loadTopShelfAlbumSelection() {
        case .newest:
            // The row scrolls sideways through every album; a full-screen page costs tvOS a
            // large image each.
            picked = TopShelfAlbumPicker.newest(
                of: albums,
                limit: style == .fullScreen ? TopShelfAlbumPicker.fullScreenNewestCount : nil
            )
        case .random:
            var generator = SystemRandomNumberGenerator()
            picked = TopShelfAlbumPicker.random(of: albums, using: &generator)
        }

        switch style {
        case .albumRow:
            return await albumRow(picked)
        case .fullScreen:
            return await fullScreen(picked)
        }
    }

    // MARK: - A row of album covers

    private func albumRow(_ albums: [AlbumSummary]) async -> any TVTopShelfContent {
        var items: [TVTopShelfSectionedItem] = []
        for album in albums {
            if let item = await albumRowItem(album: album) {
                items.append(item)
            }
        }

        let section = TVTopShelfItemCollection(items: items)
        return TVTopShelfSectionedContent(sections: [section])
    }

    private func albumRowItem(album: AlbumSummary) async
        -> TVTopShelfSectionedItem?
    {
        guard let thumbnailUrl = await coverURL(album: album) else {
            return nil
        }

        let item = TVTopShelfSectionedItem(identifier: album.id.string)
        item.title = album.albumName.string
        item.imageShape = .hdtv

        if let url = TopShelfAlbumURL.make(albumID: album.id, albumName: album.albumName) {
            item.displayAction = TVTopShelfAction(url: url)
        }

        item.setImageURL(
            thumbnailUrl,
            for: TVTopShelfItem.ImageTraits.screenScale1x
        )

        return item
    }

    // MARK: - One album at a time, full screen

    /// "Play" starts the slideshow; "More Info" and a plain select open the album.
    private func fullScreen(_ albums: [AlbumSummary]) async -> any TVTopShelfContent {
        let durations = await slideshowDurations(of: albums)

        var items: [TVTopShelfCarouselItem] = []
        for album in albums {
            if let item = await fullScreenItem(album: album, duration: durations[album.id]) {
                items.append(item)
            }
        }

        return TVTopShelfCarouselContent(style: .details, items: items)
    }

    /// How long each album's slideshow runs. An album whose assets cannot be fetched is left
    /// out, and its page shows no duration.
    private func slideshowDurations(of albums: [AlbumSummary]) async -> [AlbumID: TimeInterval] {
        let imageInterval = KeychainHelper.loadSlideshowInterval()

        return await withTaskGroup(of: (AlbumID, TimeInterval?).self) { group in
            for album in albums {
                group.addTask {
                    guard let assets = try? await ImmichClient.shared.getAlbumAssets(albumID: album.id) else {
                        return (album.id, nil)
                    }
                    let minutes = slideshowDurationMinutes(
                        imageCount: assets.count(where: { $0.assetType == .image }),
                        videoDurationMilliseconds: assets
                            .filter { $0.assetType == .video }
                            .reduce(0) { $0 + ($1.durationMilliseconds ?? 0) },
                        imageInterval: imageInterval
                    )
                    return (album.id, minutes > 0 ? TimeInterval(minutes * 60) : nil)
                }
            }

            var durations: [AlbumID: TimeInterval] = [:]
            for await (albumID, duration) in group {
                durations[albumID] = duration
            }
            return durations
        }
    }

    private func fullScreenItem(album: AlbumSummary, duration: TimeInterval?) async -> TVTopShelfCarouselItem? {
        guard let coverURL = await coverURL(album: album) else {
            return nil
        }

        let item = TVTopShelfCarouselItem(identifier: album.id.string)
        item.title = album.albumName.string
        // Of a page's texts tvOS draws the summary most prominently, so the name goes there.
        item.summary = album.albumName.string
        if let duration {
            item.duration = duration
        }

        if let url = TopShelfAlbumURL.make(albumID: album.id, albumName: album.albumName, action: .slideshow) {
            item.playAction = TVTopShelfAction(url: url)
        }
        if let url = TopShelfAlbumURL.make(albumID: album.id, albumName: album.albumName, action: .details) {
            item.displayAction = TVTopShelfAction(url: url)
        }

        item.setImageURL(coverURL, for: [.screenScale1x, .screenScale2x])

        return item
    }

    private func coverURL(album: AlbumSummary) async -> URL? {
        guard let thumbnailAssetId = album.albumThumbnailAssetId else { return nil }
        return try? await ImmichClient.shared.thumbnailURL(
            assetID: thumbnailAssetId,
            size: .preview
        )
    }
}
