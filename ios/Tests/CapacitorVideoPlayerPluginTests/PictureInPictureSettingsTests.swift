import AVKit
import XCTest
@testable import CapacitorVideoPlayerPlugin

final class PictureInPictureSettingsTests: XCTestCase {

    override func tearDown() {
        isPIPModeAvailable = false
        super.tearDown()
    }

    func test_pipEnabledAppliesAllowsAndAutoStartFromInline() {
        isPIPModeAvailable = true
        let view = makeView(pipEnabled: true)
        XCTAssertTrue(view.videoPlayer.allowsPictureInPicturePlayback)
        XCTAssertTrue(view.videoPlayer.canStartPictureInPictureAutomaticallyFromInline)
        view.cleanup()
    }

    func test_pipDisabledClearsAllowsAndAutoStartFromInline() {
        isPIPModeAvailable = true
        let view = makeView(pipEnabled: false)
        XCTAssertFalse(view.videoPlayer.allowsPictureInPicturePlayback)
        XCTAssertFalse(view.videoPlayer.canStartPictureInPictureAutomaticallyFromInline)
        view.cleanup()
    }

    func test_unsupportedDeviceDoesNotEnablePipEvenWhenRequested() {
        isPIPModeAvailable = false
        let view = makeView(pipEnabled: true)
        XCTAssertFalse(view.videoPlayer.allowsPictureInPicturePlayback)
        XCTAssertFalse(view.videoPlayer.canStartPictureInPictureAutomaticallyFromInline)
        view.cleanup()
    }

    private func makeView(pipEnabled: Bool) -> FullScreenVideoPlayerView {
        FullScreenVideoPlayerView(
            url: URL(string: "https://example.com/video.mp4")!,
            rate: 1.0, playerId: "test-player", exitOnEnd: true,
            loopOnEnd: false, pipEnabled: pipEnabled, showControls: true,
            displayMode: "all", stUrl: nil, stLanguage: nil,
            stHeaders: nil, stOptions: nil,
            title: nil, smallTitle: nil, artwork: nil,
            subtitleTracks: nil, selectedSubtitleId: nil,
            drmSession: nil)
    }
}
