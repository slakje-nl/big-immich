import Foundation

/// The deep link a Top Shelf item opens: `bigimmich://album/details?albumID=…&albumName=…`.
///
/// Lives here because both the Top Shelf extension (which builds the link) and the app (which
/// parses it, see `parseTopShelfAlbumLink`) import this module.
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
