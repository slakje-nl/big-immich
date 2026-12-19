import AVFoundation
@testable import BigImmich
import Foundation
import ImmichAPI
import UIKit

/// The server as the slideshow sees it: it records what gets requested and lets a test hold
/// back, or fail, each kind of request.
final class SlideshowFakeClient: FakeImmichClient {
    struct ThumbnailRequest: Equatable {
        let assetID: AssetID
        let retries: Int
    }

    private(set) var thumbnailRequests: [ThumbnailRequest] = []
    private(set) var albumAssetsRequests: [AlbumID] = []
    private(set) var detailRequests: [AssetID] = []
    private(set) var videoURLRequests: [AssetID] = []
    private(set) var hlsRequests: [AssetID] = []
    private(set) var endedHLSSessions: [String] = []

    /// While `false`, the album list request waits, which keeps the slideshow loading.
    var albumsReleased = true
    var albumsError: Error?
    /// Albums whose asset list cannot be fetched.
    var failingAlbums: Set<AlbumID> = []
    /// Assets whose image cannot be fetched.
    var failingThumbnails: Set<AssetID> = []
    /// Where each video plays from; a video without an entry has no playback URL.
    var videoURLs: [AssetID: URL] = [:]
    /// The adaptive stream of each video; a video without an entry has none.
    var hlsStreams: [AssetID: HLSStream] = [:]
    /// What `getAsset` returns; defaults to the base fake's bare asset.
    var detailedAssets: [AssetID: AlbumAsset] = [:]

    override func findAlbums(order: AlbumsOrder) async throws -> [AlbumSummary] {
        while !albumsReleased {
            try await Task.sleep(for: .milliseconds(10))
        }
        if let albumsError {
            throw albumsError
        }
        return try await super.findAlbums(order: order)
    }

    override func getAlbumAssets(albumID: AlbumID) async throws -> [AlbumAsset] {
        albumAssetsRequests.append(albumID)
        if failingAlbums.contains(albumID) {
            throw TestError()
        }
        return try await super.getAlbumAssets(albumID: albumID)
    }

    override func getAsset(assetID: AssetID) async throws -> AlbumAsset {
        detailRequests.append(assetID)
        if let detailed = detailedAssets[assetID] {
            return detailed
        }
        return try await super.getAsset(assetID: assetID)
    }

    override func loadThumbnail(
        assetID: AssetID,
        size _: ThumbnailSize,
        retries: Int
    ) async throws -> Data {
        thumbnailRequests.append(ThumbnailRequest(assetID: assetID, retries: retries))
        if failingThumbnails.contains(assetID) {
            throw TestError()
        }
        return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).pngData { context in
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }

    override func videoPlaybackURL(assetID: AssetID) async throws -> URL {
        videoURLRequests.append(assetID)
        guard let url = videoURLs[assetID] else {
            throw TestError()
        }
        return url
    }

    override func hlsStream(assetID: AssetID) async throws -> HLSStream {
        hlsRequests.append(assetID)
        guard let stream = hlsStreams[assetID] else {
            throw TestError()
        }
        return stream
    }

    override func endHLSSession(assetID _: AssetID, sessionID: String) async {
        endedHLSSessions.append(sessionID)
    }

    func thumbnailRequestCount(for assetID: AssetID) -> Int {
        thumbnailRequests.count { $0.assetID == assetID }
    }
}

/// Local media for the player, so video tests need neither a network nor a video encoder.
enum TestMedia {
    /// A silent WAV file of the given length. `AVPlayer` loads, plays, seeks and finishes it
    /// like any video, it just has no picture.
    static func silentClip(seconds: Double) throws -> URL {
        let sampleRate: UInt32 = 8000
        let sampleCount = UInt32(Double(sampleRate) * seconds)

        var data = Data()
        func append(_ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        func append(_ value: UInt16) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(36 + sampleCount)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16)) // format chunk size
        append(UInt16(1)) // PCM
        append(UInt16(1)) // mono
        append(sampleRate)
        append(sampleRate) // bytes per second: 8-bit mono
        append(UInt16(1)) // block align
        append(UInt16(8)) // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append(sampleCount)
        data.append(Data(repeating: 0x80, count: Int(sampleCount)))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("silent-\(UUID().uuidString).wav")
        try data.write(to: url)
        return url
    }

    /// A one-second, 64×64 H.264 movie at 10 frames a second, tagged as BT.709.
    static func tinyMovie() async throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("movie-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: 64,
                AVVideoHeightKey: 64,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
                ]
            ]
        )
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 64,
                kCVPixelBufferHeightKey as String: 64
            ]
        )
        writer.add(input)
        guard writer.startWriting() else {
            throw writer.error ?? TestError()
        }
        writer.startSession(atSourceTime: .zero)

        for frame in 0 ..< 10 {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
            guard let buffer,
                  adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
            else {
                throw writer.error ?? TestError()
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw writer.error ?? TestError()
        }
        return url
    }

    /// A playback URL the player cannot open.
    static func unplayableURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("missing-\(UUID().uuidString).wav")
    }
}

extension AlbumAsset {
    /// An asset with an id unique to this test run (the slideshow goes through shared caches).
    static func photo(_ name: String = "photo", exifInfo: ExifInfo? = nil) -> AlbumAsset {
        AlbumAsset(
            id: AssetID(rawValue: uniqueID(name)),
            type: "IMAGE",
            durationMilliseconds: nil,
            exifInfo: exifInfo
        )
    }

    static func video(_ name: String = "video") -> AlbumAsset {
        AlbumAsset(
            id: AssetID(rawValue: uniqueID(name)),
            type: "VIDEO",
            durationMilliseconds: nil,
            // Present, so showing the video does not also fetch its details.
            exifInfo: ExifInfo(dateTimeOriginal: nil, city: nil, state: nil, country: nil)
        )
    }

    static func photos(_ count: Int) -> [AlbumAsset] {
        (1 ... count).map { photo("photo-\($0)", exifInfo: .empty) }
    }
}

extension ExifInfo {
    static var empty: ExifInfo {
        ExifInfo(dateTimeOriginal: nil, city: nil, state: nil, country: nil)
    }
}

extension FakeSettings {
    /// Settings for a slideshow that plays its assets in the order the album lists them and
    /// never advances on its own (the interval is far longer than any test).
    static func slideshow(
        onceEnded: SlideshowOnceEndedAction = .stopAndNotify,
        anotherAlbum: SlideshowOnceEndedAnotherAlbumSelection = .older,
        direction: SlideshowDirection = .newestToOldest,
        interval: Int = 60
    ) -> FakeSettings {
        var settings = FakeSettings(
            slideshowOnceEndedAction: onceEnded,
            slideshowOnceEndedAnotherAlbumSelection: anotherAlbum,
            slideshowDirection: direction
        )
        settings.slideshowInterval = interval
        return settings
    }
}

/// A slideshow view model wired to a fake server.
@MainActor
struct SlideshowHarness {
    let viewModel: SlideshowViewModel
    let client: SlideshowFakeClient
    let albums: [AlbumSummary]
    private let idleTimer: IdleTimerRecorder

    /// - Parameters:
    ///   - albums: the albums on the server, in the order the server lists them; the slideshow
    ///     starts in the first one.
    ///   - startAt: the asset the slideshow is opened on, or `nil` for the album's first.
    init(
        albums albumContents: [[AlbumAsset]],
        startAt: AssetID? = nil,
        settings: FakeSettings = .slideshow()
    ) {
        let summaries = albumContents.indices.map { index in
            AlbumSummary.named("album \(index + 1)", id: uniqueID("slideshow-album-\(index + 1)"))
        }
        let assets = Dictionary(uniqueKeysWithValues: zip(summaries.map(\.id), albumContents))
        let client = SlideshowFakeClient(albumSummaries: summaries, albumAssets: assets)
        let idleTimer = IdleTimerRecorder()

        albums = summaries
        self.client = client
        self.idleTimer = idleTimer
        viewModel = SlideshowViewModel(
            initialAlbumID: summaries[0].id,
            initialAlbumName: summaries[0].albumName,
            initialAssetID: startAt,
            immichClient: client,
            settings: settings,
            setIdleTimerDisabled: { idleTimer.values.append($0) }
        )
    }

    init(assets: [AlbumAsset], startAt: AssetID? = nil, settings: FakeSettings = .slideshow()) {
        self.init(albums: [assets], startAt: startAt, settings: settings)
    }

    /// Every value written to the system idle-timer switch, in order.
    var idleTimerDisabledValues: [Bool] {
        idleTimer.values
    }

    var currentAssetID: AssetID? {
        viewModel.slideshowAsset?.asset.id
    }

    var currentAlbumID: AlbumID? {
        viewModel.slideshowAsset?.album.id
    }
}

extension SlideshowHarness {
    /// A slideshow whose videos all play the same local clip on the classic engine.
    static func playingClips(
        _ assets: [AlbumAsset],
        clipSeconds: Double = 30,
        settings: FakeSettings = .slideshow()
    ) throws -> SlideshowHarness {
        let slideshow = SlideshowHarness(assets: assets, settings: settings)
        let clip = try TestMedia.silentClip(seconds: clipSeconds)
        for asset in assets where asset.assetType == .video {
            slideshow.client.videoURLs[asset.id] = clip
        }
        return slideshow
    }

    /// What the player on screen is playing from.
    var playingURL: URL? {
        (viewModel.currentPlayer?.currentItem?.asset as? AVURLAsset)?.url
    }
}

@MainActor
private final class IdleTimerRecorder {
    var values: [Bool] = []
}
