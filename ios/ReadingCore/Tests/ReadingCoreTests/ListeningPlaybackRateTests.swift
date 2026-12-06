import XCTest
@testable import ReadingCore

final class ListeningPlaybackRateTests: XCTestCase {
    func testRetainsSupportedPlaybackRates() {
        for value in [0.5, 0.8, 1, 1.25, 1.5, 1.8, 2, 2.5, 3] as [Double] {
            XCTAssertEqual(ListeningPlaybackRate(value).value, value)
        }
    }

    func testClampsOutOfRangeAndMapsNonFiniteToUnity() {
        XCTAssertEqual(ListeningPlaybackRate(0.25).value, 0.5)
        XCTAssertEqual(ListeningPlaybackRate(4).value, 3)
        XCTAssertEqual(ListeningPlaybackRate(.nan).value, 1)
        XCTAssertEqual(ListeningPlaybackRate(.infinity).value, 1)
    }

    func testSpeechRequestIdentityDoesNotIncludePlaybackSpeed() {
        let voice = SpeechVoice(id: "a", name: "A", language: "en", descriptor: SpeechDescriptor(provider: "google", model: "chirp", voice: "a", normalization: "server-owned-v1", synthesisRate: 1))
        let slow = SpeechRequest(text: "Hello.", voice: voice, configurationID: "account-listening-pcm24-v1", segment: SpeechSegmentIdentity(articleId: "id", revision: "r", segment: 0))
        let fast = SpeechRequest(text: "Hello.", voice: voice, configurationID: "account-listening-pcm24-v1", segment: SpeechSegmentIdentity(articleId: "id", revision: "r", segment: 0))
        XCTAssertEqual(slow, fast)
        XCTAssertEqual(SpeechDiskCache.key(slow), SpeechDiskCache.key(fast))
        XCTAssertEqual(voice.descriptor?.synthesisRate, 1)
    }
}
