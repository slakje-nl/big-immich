import Foundation
import ImmichAPI

struct TopShelfAlbumLink: Equatable {
    let albumID: AlbumID
    let albumName: AlbumName
    var action: TopShelfAlbumURL.Action = .details
}

func parseTopShelfAlbumLink(_ url: URL) -> TopShelfAlbumLink? {
    guard url.scheme == TopShelfAlbumURL.scheme, url.host == TopShelfAlbumURL.host else { return nil }

    let pathComponents = url.pathComponents.filter { $0 != "/" }
    guard let action = pathComponents.first.flatMap(TopShelfAlbumURL.Action.init(rawValue:)) else { return nil }

    let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    guard let id = queryItems.first(where: { $0.name == TopShelfAlbumURL.albumIDParameter })?.value,
          let name = queryItems.first(where: { $0.name == TopShelfAlbumURL.albumNameParameter })?.value
    else { return nil }

    return TopShelfAlbumLink(
        albumID: AlbumID(rawValue: id),
        albumName: AlbumName(rawValue: name),
        action: action
    )
}
