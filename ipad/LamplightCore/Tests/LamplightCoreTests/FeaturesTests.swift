import XCTest
@testable import LamplightCore

final class FeaturesTests: XCTestCase {
    func testPlaylistsAreInWhenTheBuildSaysYes() {
        XCTAssertTrue(Features(info: ["LamplightPlaylists": "YES"]).playlists)
        XCTAssertTrue(Features(info: ["LamplightPlaylists": "yes"]).playlists)
    }

    func testPlaylistsAreOutWhenTheBuildSaysNo() {
        XCTAssertFalse(Features(info: ["LamplightPlaylists": "NO"]).playlists)
    }

    func testPlaylistsAreOutWhenTheBuildSaysNothing() {
        XCTAssertFalse(Features(info: [:]).playlists)
        XCTAssertFalse(Features(info: ["LamplightPlaylists": ""]).playlists)
        XCTAssertFalse(Features(info: ["LamplightPlaylists": true]).playlists)
    }

    func testTheSwitchIsKeptAsGiven() {
        XCTAssertEqual(Features(playlists: true), Features(info: ["LamplightPlaylists": "YES"]))
        XCTAssertNotEqual(Features(playlists: true), Features(playlists: false))
    }
}
