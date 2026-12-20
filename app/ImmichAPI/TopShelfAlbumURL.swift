import Foundation

/// `bigimmich://album/details?albumID=…&albumName=…`. In this module because both the
/// Top Shelf extension (builds it) and the app (parses it) import it.
public enum TopShelfAlbumURL {
    public static let scheme = "bigimmich"
    public static let host = "album"
    public static let pathComponent = "details"
    public static let albumIDParameter = "albumID"
    public static let albumNameParameter = "albumName"

    public static func make(albumID: AlbumID, albumName: AlbumName) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = "/" + pathComponent
        components.queryItems = [
            URLQueryItem(name: albumIDParameter, value: albumID.string),
            URLQueryItem(name: albumNameParameter, value: albumName.string)
        ]
        return components.url
    }
}
