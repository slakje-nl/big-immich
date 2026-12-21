import Foundation

/// `bigimmich://album/details?albumID=…&albumName=…` opens the album's details,
/// `bigimmich://album/slideshow?…` starts its slideshow. In this module because both the
/// Top Shelf extension (builds it) and the app (parses it) import it.
public enum TopShelfAlbumURL {
    public enum Action: String, CaseIterable, Sendable {
        case details
        case slideshow
    }

    public static let scheme = "bigimmich"
    public static let host = "album"
    public static let albumIDParameter = "albumID"
    public static let albumNameParameter = "albumName"

    public static func make(albumID: AlbumID, albumName: AlbumName, action: Action = .details) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = "/" + action.rawValue
        components.queryItems = [
            URLQueryItem(name: albumIDParameter, value: albumID.string),
            URLQueryItem(name: albumNameParameter, value: albumName.string)
        ]
        return components.url
    }
}
