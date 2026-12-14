import XCTest
@testable import LamplightCore

final class TimeTests: XCTestCase {
    func testPositionsReadLikeAPlayer() {
        XCTAssertEqual(formatTicks(0), "0:00:00")
        XCTAssertEqual(formatTicks(38_490_000_000), "1:04:09")
        XCTAssertEqual(formatTicks(599_990_000_000), "16:39:59")
        XCTAssertEqual(formatTicks(100_000_000), "0:00:10")
        XCTAssertEqual(formatTicks(6_000_000_000), "0:10:00")
    }

    func testTwoDigitsPadsOnlyBelowTen() {
        XCTAssertEqual(twoDigits(9), "09")
        XCTAssertEqual(twoDigits(10), "10")
        XCTAssertEqual(twoDigits(0), "00")
    }

    func testLengthsReadAsPeopleSayThem() {
        XCTAssertEqual(formatRuntime(31_200_000_000), "52 min")
        XCTAssertEqual(formatRuntime(67_200_000_000), "1 h 52 min")
        XCTAssertEqual(formatRuntime(36_000_000_000), "1 h 0 min")
        XCTAssertEqual(formatRuntime(35_400_000_000), "59 min")
        XCTAssertEqual(formatRuntime(10), "1 min")
    }
}

final class JSONTests: XCTestCase {
    private let sample = JSON.parse("""
    {"name": "Den", "count": 3, "ratio": 1.5, "on": true, "off": false, "textNumber": "12", "textTruth": "1",
     "textFalse": "false", "nothing": null, "list": [1, "two"], "inner": {"id": 7}}
    """)

    func testFieldsReadAsTheirOwnKind() {
        XCTAssertEqual(sample["name"].string, "Den")
        XCTAssertEqual(sample["count"].int, 3)
        XCTAssertEqual(sample["ratio"].double, 1.5)
        XCTAssertEqual(sample["on"].bool, true)
        XCTAssertEqual(sample["off"].bool, false)
        XCTAssertEqual(sample["inner"]["id"].int, 7)
    }

    func testNumbersAndTruthSentAsTextStillRead() {
        XCTAssertEqual(sample["textNumber"].int, 12)
        XCTAssertEqual(sample["textNumber"].double, 12)
        XCTAssertEqual(sample["textTruth"].bool, true)
        XCTAssertEqual(sample["textFalse"].bool, false)
        XCTAssertEqual(JSON("TRUE").bool, true)
        XCTAssertEqual(JSON("0").bool, false)
        XCTAssertNil(sample["name"].int)
        XCTAssertNil(sample["name"].bool)
        XCTAssertNil(sample["name"].double)
    }

    func testTextTakesIdsEitherWay() {
        XCTAssertEqual(sample["count"].text, "3")
        XCTAssertEqual(sample["name"].text, "Den")
        XCTAssertNil(sample["count"].string)
        XCTAssertNil(sample["missing"].text)
    }

    func testMissingFieldsAreNilAndNeverAnError() {
        XCTAssertNil(sample["missing"].string)
        XCTAssertNil(sample["missing"]["deeper"].int)
        XCTAssertTrue(sample["missing"].array.isEmpty)
        XCTAssertNil(sample["nothing"].string)
        XCTAssertNil(sample["name"]["deeper"].string)
    }

    func testExistsIsFalseForMissingAndForNull() {
        XCTAssertTrue(sample["name"].exists)
        XCTAssertTrue(sample["inner"].exists)
        XCTAssertFalse(sample["missing"].exists)
        XCTAssertFalse(sample["nothing"].exists)
    }

    func testListsKeepTheirOrder() {
        XCTAssertEqual(sample["list"].array.count, 2)
        XCTAssertEqual(sample["list"].array[0].int, 1)
        XCTAssertEqual(sample["list"].array[1].string, "two")
    }

    func testTextThatIsNotJSONGivesAnEmptyValue() {
        XCTAssertFalse(JSON.parse("not json").exists)
        XCTAssertEqual(JSON.parse("[1,2]").array.count, 2)
        XCTAssertEqual(JSON.parse("5").int, 5)
    }

    func testBodiesAreWrittenFromMaps() {
        let written = JSON.parse(jsonData(["Username": "ada", "Count": 2]))
        XCTAssertEqual(written["Username"].string, "ada")
        XCTAssertEqual(written["Count"].int, 2)
    }
}

final class HTTPTests: XCTestCase {
    func testTheQueryIsAttachedInNameOrder() {
        let request = HTTPRequest(url: "https://a.example/Items", query: ["b": "2", "a": "1"])
        XCTAssertEqual(request.address, "https://a.example/Items?a=1&b=2")
    }

    func testAnAddressWithNoQueryIsLeftAlone() {
        XCTAssertEqual(HTTPRequest(url: "https://a.example/Items").address, "https://a.example/Items")
    }

    func testAnAddressThatAlreadyHasAQueryIsExtended() {
        let request = HTTPRequest(url: "https://a.example/Items?x=1", query: ["y": "2"])
        XCTAssertEqual(request.address, "https://a.example/Items?x=1&y=2")
    }

    func testValuesAreEncoded() {
        XCTAssertEqual(queryString(["url": "/library/a b?c=d&e"]), "url=%2Flibrary%2Fa%20b%3Fc%3Dd%26e")
        XCTAssertEqual(percentEncoded("A-z_0.9~"), "A-z_0.9~")
        XCTAssertEqual(queryString([:]), "")
    }

    func testOnlyTheTwoHundredsAreSuccess() {
        XCTAssertFalse(isSuccess(199))
        XCTAssertTrue(isSuccess(200))
        XCTAssertTrue(isSuccess(204))
        XCTAssertTrue(isSuccess(299))
        XCTAssertFalse(isSuccess(300))
        XCTAssertFalse(isSuccess(0))
        XCTAssertFalse(isSuccess(404))
    }

    func testAnAnswerReadsAsJSON() {
        XCTAssertEqual(HTTPResponse(body: Data("{\"a\": 1}".utf8)).json["a"].int, 1)
        XCTAssertEqual(HTTPResponse().status, 200)
    }
}

final class ErrorsTests: XCTestCase {
    func testARefusedSignInSaysToCheckTheNameAndPassword() {
        XCTAssertEqual(
            friendlyMessage(HTTPStatusError(status: 401)),
            "The server did not accept that sign-in. Check the username and password."
        )
    }

    func testAnyOtherStatusIsNamed() {
        XCTAssertEqual(friendlyMessage(HTTPStatusError(status: 500)), "The server answered with error 500.")
        XCTAssertEqual(friendlyMessage(HTTPStatusError(status: 400)), "The server answered with error 400.")
    }

    func testTheAppsOwnFailuresSpeakForThemselves() {
        XCTAssertEqual(friendlyMessage(Failure("Plex signs in with a link code.")), "Plex signs in with a link code.")
    }

    func testANetworkFailureSaysToCheckTheAddress() {
        XCTAssertEqual(friendlyMessage(URLError(.cannotFindHost)), "Can't reach the server. Check the address and your network.")
    }

    func testAnythingElseIsSaidPlainly() {
        struct Odd: Error {}
        XCTAssertEqual(friendlyMessage(Odd()), "Something went wrong.")
    }

    func testQuietlyGivesTheAnswerOrNil() async {
        let answer = await quietly { 5 }
        XCTAssertEqual(answer, 5)
        let missing: Int? = await quietly { throw Failure("no") }
        XCTAssertNil(missing)
    }
}

final class CacheTests: XCTestCase {
    func testAValueIsMadeOnceAndThenKept() {
        let cache = RecentCache<String, Int>(limit: 2)
        XCTAssertEqual(cache.get("a") { 1 }, 1)
        XCTAssertEqual(cache.get("a") { 2 }, 1)
        XCTAssertEqual(cache.count, 1)
    }

    func testTheOldestIsDroppedPastTheLimit() {
        let cache = RecentCache<String, Int>(limit: 2)
        _ = cache.get("a") { 1 }
        _ = cache.get("b") { 2 }
        XCTAssertEqual(cache.count, 2)
        _ = cache.get("c") { 3 }
        XCTAssertEqual(cache.count, 2)
        XCTAssertEqual(cache.all, [2, 3])
        XCTAssertEqual(cache.get("a") { 9 }, 9)
    }

    func testUsingAValueMakesItTheMostRecent() {
        let cache = RecentCache<String, Int>(limit: 2)
        _ = cache.get("a") { 1 }
        _ = cache.get("b") { 2 }
        _ = cache.get("a") { 0 }
        _ = cache.get("c") { 3 }
        XCTAssertEqual(cache.all, [1, 3])
    }

    func testClearingForgetsEverything() {
        let cache = RecentCache<String, Int>(limit: 2)
        _ = cache.get("a") { 1 }
        cache.clear()
        XCTAssertEqual(cache.count, 0)
        XCTAssertEqual(cache.get("a") { 5 }, 5)
    }

    func testScreensKeepWhatTheyLastShowed() {
        let cache = ScreenCache()
        cache.put("home", [1, 2])
        let found: [Int]? = cache.get("home")
        XCTAssertEqual(found, [1, 2])
        let wrongKind: String? = cache.get("home")
        XCTAssertNil(wrongKind)
        let noKey: [Int]? = cache.get(nil)
        XCTAssertNil(noKey)
        cache.put(nil, 5)
        cache.put("gone", nil)
        let gone: Int? = cache.get("gone")
        XCTAssertNil(gone)
        cache.clear()
        let cleared: [Int]? = cache.get("home")
        XCTAssertNil(cleared)
    }
}
