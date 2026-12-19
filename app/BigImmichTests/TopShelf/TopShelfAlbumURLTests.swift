@testable import BigImmich
import Foundation
import ImmichAPI
import Testing

/// The Top Shelf extension builds its links with `TopShelfAlbumURL.make`; the app reads them with
/// `parseTopShelfAlbumLink`. These tests keep the two in step.
@MainActor
struct TopShelfAlbumURLTests {
    private func url(id: String, name: String) throws -> URL {
        try #require(TopShelfAlbumURL.make(albumID: AlbumID(rawValue: id), albumName: AlbumName(rawValue: name)))
    }

    @Test func buildsTheAlbumDetailsLink() throws {
        let url = try url(id: "abc", name: "Trip")

        #expect(url.absoluteString == "bigimmich://album/details?albumID=abc&albumName=Trip")
    }

    @Test(arguments: [
        "Trip",
        "Summer in Italy",
        "Tom & Jerry",
        "a=b",
        "50% off",
        "C++ / C#",
        "What now?",
        "Zażółć gęślą jaźń",
        "Góry 🏔️",
        "albumID=other&albumName=other",
        "https://example.test/?a=b&c=d",
        ""
    ])
    func theAppReadsBackTheNameTheExtensionWrote(name: String) throws {
        let id = "0b6a1c2e-5d1f-4a7b-9c3d-2e8f7a6b5c4d"

        let link = try #require(parseTopShelfAlbumLink(url(id: id, name: name)))

        #expect(link.albumID.string == id)
        #expect(link.albumName.string == name)
    }

    @Test func theAppReadsBackAnUnusualAlbumID() throws {
        let id = "id with & and = and /"

        let link = try #require(parseTopShelfAlbumLink(url(id: id, name: "Trip")))

        #expect(link.albumID.string == id)
    }

    /// tvOS hands the link over as a string, so it has to survive being re-parsed.
    @Test func theLinkSurvivesBeingPassedAsAString() throws {
        let built = try url(id: "abc", name: "Tom & Jerry: 50% off?")
        let reparsed = try #require(URL(string: built.absoluteString))

        let link = try #require(parseTopShelfAlbumLink(reparsed))

        #expect(link.albumName.string == "Tom & Jerry: 50% off?")
    }
}
