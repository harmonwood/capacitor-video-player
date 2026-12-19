import Foundation
import Capacitor
import AVKit
import UIKit
import os

/**
 * Please read the Capacitor iOS Plugin Development Guide
 * here: https://capacitorjs.com/docs/plugins/ios
 */
@objc(CapacitorVideoPlayerPlugin)
// swiftlint:disable file_length
// swiftlint:disable type_body_length
public class CapacitorVideoPlayerPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CapacitorVideoPlayerPlugin"
    public let jsName = "CapacitorVideoPlayer"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "echo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "initPlayer", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "isPlaying", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "play", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pause", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getDuration", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getCurrentTime", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getLastKnownPosition", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setCurrentTime", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getVolume", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setVolume", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getMuted", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setMuted", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "stopAllPlayers", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getRate", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setRate", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "exitFullScreen", returnType: CAPPluginReturnPromise),
    ]
    // Logger for this class
    static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "org.dwbn.awareness",
        category: String(describing: CapacitorVideoPlayerPlugin.self)
    )
    public var call: CAPPluginCall?
    public var videoPlayer: AVPlayerViewController?
    public var bgPlayer: AVPlayer?
    public let implementation = CapacitorVideoPlayer()
    var videoPlayerFullScreenView: FullScreenVideoPlayerView?
    var audioSession: AVAudioSession?
    var mode: String?
    var exitOnEnd: Bool = true
    var loopOnEnd: Bool = false
    var pipEnabled: Bool = true
    var backModeEnabled: Bool = true
    var showControls: Bool = true
    var displayMode: String = "all"
    var headers: [String: String]?
    /// `initPlayer` `drm` option, held until the fullscreen view is created and a
    /// `VideoDrmSession` is opened from the registered provider.
    var drmOptions: JSObject?
    var title: String?
    var smallTitle: String?
    var artwork: String?
    var fsPlayerId: String = "fullscreen"
    var videoRate: Float = 1.0
    var playObserver: Any?
    var pauseObserver: Any?
    var endObserver: Any?
    var readyObserver: Any?
    var failedObserver: Any?
    var positionUpdateObserver: Any?
    var seekCompletedObserver: Any?
    var subtitleChangeObserver: Any?
    var fsDismissObserver: Any?
    var backgroundObserver: Any?
    var foregroundObserver: Any?
    var vpInternalObserver: Any?
    var isPlayerDismissed: Bool = false
    /// True while a fullscreen dismiss transition is still running. Next `initPlayer` waits.
    var isFullscreenDismissalInFlight: Bool = false
    var fullscreenDismissalWaiters: [() -> Void] = []
    /// Fresh window per session so every open is a first modal (Close/X, not nested Back).
    var fullscreenPlayerWindow: UIWindow?
    var fullscreenPlayerHost: UIViewController?
    let rateList: [Float] = [0.25, 0.5, 0.75, 1.0, 2.0, 4.0]
    /// One-shot start position (seconds) from `initPlayer` `seektime` — applied before first play.
    var initialSeekSeconds: Double = 0
    /// `AVPlayerViewController` present animation finished and audio session is active.
    var isFullscreenPresentCompleted: Bool = false
    /// `playerItemReady` fired; initial play/seek waits until present completes (v8.2.11+).
    var isPlayerItemReadyForInitialPlayback: Bool = false
    /// Prevents duplicate seek-then-play when present completion and ready race.
    var initialFullscreenPlaybackStarted: Bool = false

    /// Capacitor may bridge JS numbers as `NSNumber`; accept common numeric types.
    static func parseSeekTimeSeconds(from value: Any?) -> Double? {
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let seek = value as? Double {
            return seek
        }
        if let seek = value as? Int {
            return Double(seek)
        }
        if let seek = value as? Float {
            return Double(seek)
        }
        if let seek = value as? String, let parsed = Double(seek) {
            return parsed
        }
        return nil
    }
    /// Persisted per `playerId` when `jeepCapVideoPlayerPositionUpdate` fires.
    static let lastKnownPositionKeyPrefix = "CapacitorVideoPlayer.lastKnownPosition."

    override public func load() {
        self.addObserversToNotificationCenter()
        isPIPModeAvailable = AVPictureInPictureController.isPictureInPictureSupported()
    }
    deinit {
        Self.logger.debug("CapacitorVideoPlayerPlugin deinit called")
        
        // Clean up video player references
        self.videoPlayerFullScreenView = nil
        self.videoPlayer = nil
        self.bgPlayer = nil
        self.audioSession = nil
        
        // Clean up notification observers
        NotificationCenter.default.removeObserver(playObserver as Any)
        NotificationCenter.default.removeObserver(pauseObserver as Any)
        NotificationCenter.default.removeObserver(endObserver as Any)
        NotificationCenter.default.removeObserver(readyObserver as Any)
        NotificationCenter.default.removeObserver(failedObserver as Any)
        NotificationCenter.default.removeObserver(positionUpdateObserver as Any)
        NotificationCenter.default.removeObserver(seekCompletedObserver as Any)
        NotificationCenter.default.removeObserver(subtitleChangeObserver as Any)
        NotificationCenter.default.removeObserver(fsDismissObserver as Any)
        NotificationCenter.default.removeObserver(backgroundObserver as Any)
        NotificationCenter.default.removeObserver(foregroundObserver as Any)
        NotificationCenter.default.removeObserver(vpInternalObserver as Any)
        
        // Clear observer references
        self.playObserver = nil
        self.pauseObserver = nil
        self.endObserver = nil
        self.readyObserver = nil
        self.failedObserver = nil
        self.positionUpdateObserver = nil
        self.seekCompletedObserver = nil
        self.subtitleChangeObserver = nil
        self.fsDismissObserver = nil
        self.backgroundObserver = nil
        self.foregroundObserver = nil
        self.vpInternalObserver = nil
        
        Self.logger.debug("Plugin cleanup completed")
    }

    @objc func echo(_ call: CAPPluginCall) {
        let value = call.getString("value") ?? ""
        call.resolve([
            "value": implementation.echo(value)
        ])
    }

    // MARK: - Init player(s)

    // swiftlint:disable function_body_length
    // swiftlint:disable cyclomatic_complexity
    @objc func initPlayer(_ call: CAPPluginCall) {
        self.call = call

        if let drm = call.getObject("drm") {
            if VideoDrm.getProvider() == nil {
                call.resolve([
                    "result": false,
                    "method": "initPlayer",
                    "code": VideoDrm.codeNoProvider
                ])
                return
            }
            self.drmOptions = drm
        } else {
            self.drmOptions = nil
        }

        isVideoEnded = false
        isOpeningNativeFullscreen = false
        isInPIPMode = false
        
        guard let mode = call.options["mode"] as? String else {
            let error: String = "Must provide a Mode " +
                "(fullscreen/embedded)"
            call.resolve([ "result": false, "method": "initPlayer",
                           "message": error])

            return
        }
        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a PlayerId"
            call.resolve([ "result": false, "method": "initPlayer",
                           "message": error])
            return
        }
        var mRate: Float = 1.0
        if let sRate = call.options["rate"] as? Float {
            if rateList.contains(sRate) {
                mRate = sRate
            }
        }
        var exitOnEnd: Bool = true
        if let sexitOnEnd = call.options["exitOnEnd"] as? Bool {
            exitOnEnd = sexitOnEnd
        }
        var loopOnEnd: Bool = false
        if let sloopOnEnd = call.options["loopOnEnd"] as? Bool {
            if !exitOnEnd {
                loopOnEnd = sloopOnEnd
            }
        }
        var headers: [String: String]?
        if let sheaders = call.options["headers"] as? [String: String] {
            headers = sheaders
        }
        var pipEnabled: Bool = true
        if let spipEnabled = call.options["pipEnabled"] as? Bool {
            pipEnabled = spipEnabled
        }
        var bkModeEnabled: Bool = true
        if let sbkModeEnabled = call.options["bkmodeEnabled"] as? Bool {
            bkModeEnabled = sbkModeEnabled
        }
        var shControls: Bool = true
        if let shoControls = call.options["showControls"] as? Bool {
            shControls = shoControls
        }
        var disMode: String = "all"
        if let dispMode = call.options["displayMode"] as? String {
            disMode = dispMode
        }
        var title: String?
        if let stitle = call.options["title"] as? String {
            title = stitle
        }
        var smallTitle: String?
        if let ssmallTitle = call.options["smallTitle"] as? String {
            smallTitle = ssmallTitle
        }
        var artwork: String?
        if let sartwork = call.options["artwork"] as? String {
            artwork = sartwork
        }
        var positionUpdateInterval: Double = 5.0
        if let sPositionUpdateInterval = call.options["positionUpdateInterval"] as? Double {
            positionUpdateInterval = sPositionUpdateInterval > 0 ? sPositionUpdateInterval : 5.0
        } else if let sPositionUpdateInterval = call.options["positionUpdateInterval"] as? Int {
            positionUpdateInterval = Double(sPositionUpdateInterval > 0 ? sPositionUpdateInterval : 5)
        }
        let seekSeconds = call.getDouble("seektime")
            ?? Self.parseSeekTimeSeconds(from: call.options["seektime"])
        if let seek = seekSeconds, seek > 0 {
            self.initialSeekSeconds = seek
            print("[CapacitorVideoPlayer] initPlayer initialSeekSeconds=\(seek)")
        } else {
            self.initialSeekSeconds = 0
        }
        self.fsPlayerId = playerId
        self.mode = mode
        self.videoRate = mRate
        self.exitOnEnd = exitOnEnd
        self.loopOnEnd = loopOnEnd
        self.pipEnabled = pipEnabled
        self.headers = headers
        isPIPModeAvailable = pipEnabled && AVPictureInPictureController.isPictureInPictureSupported()
        self.backModeEnabled = bkModeEnabled
        self.showControls = shControls
        self.displayMode = disMode
        self.title = title
        self.smallTitle = smallTitle
        self.artwork = artwork
        if mode == "fullscreen" {
            guard let videoPath = call.options["url"] as? String else {
                let error: String = "Must provide a video url"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "initPlayer", "message": error])
                return
            }
            // Handle subtitle tracks (new API with backward compatibility)
            var subtitleTracks: [[String: Any]] = []
            var selectedSubtitleId: String? = nil
            
            if let subtitlesArray = call.options["subtitles"] as? [[String: Any]] {
                // New API: multiple subtitle tracks
                subtitleTracks = subtitlesArray
            } else if let stPath = call.options["subtitle"] as? String {
                // Backward compatibility: single subtitle
                Self.logger.warning("[CapacitorVideoPlayer] The 'subtitle' option is deprecated. Use 'subtitles' array instead.")
                let stLanguage = call.options["language"] as? String ?? "en"
                subtitleTracks = [[
                    "id": stLanguage,
                    "url": stPath,
                    "language": stLanguage,
                    "label": stLanguage,
                    "isDefault": true
                ]]
            }
            
            // Get selected subtitle ID
            if let selectedId = call.options["selectedSubtitleId"] as? String {
                selectedSubtitleId = selectedId
            } 
            
            // Legacy single subtitle for backward compatibility
            var subTitlePath: String = ""
            if !subtitleTracks.isEmpty {
                let firstTrack = subtitleTracks[0]
                subTitlePath = firstTrack["url"] as? String ?? ""
            } else if let stPath = call.options["subtitle"] as? String {
                subTitlePath = stPath
            }
            var subTitleLanguage: String = ""
            if !subtitleTracks.isEmpty {
                let firstTrack = subtitleTracks[0]
                subTitleLanguage = firstTrack["language"] as? String ?? ""
            } else if let stLanguage = call.options["language"] as? String {
                subTitleLanguage = stLanguage
            }

            let subTitleOptions: [String: Any] = call.getObject("subtitleOptions") ?? [:]

            if videoPath == "internal" {
                DispatchQueue.main.async { [weak self] in
                    if let videoPickerViewController =
                        self?.implementation.pickVideoFromInternal(
                            rate: self?.videoRate ?? 1.0,
                            exitOnEnd: self?.exitOnEnd ?? true,
                            loopOnEnd: self?.loopOnEnd ?? false,
                            pipEnabled: self?.pipEnabled ?? true,
                            backModeEnabled: self?.backModeEnabled ?? true,
                            showControls: self?.showControls ?? true,
                            displayMode: self?.displayMode ?? "all") {
                        self?.bridge?.viewController?.present(
                            videoPickerViewController,
                            animated: true, completion: {return})
                    }
                }

            } else {
                let dictUrl: [String: Any] =
                    getURLFromFilePath(filePath: videoPath)
                if let message = dictUrl["message"] as? String {
                    if message.count > 0 {
                        call.resolve([ "result": false, "method": "initPlayer",
                                       "message": message])
                        return
                    }
                }
                guard let url = dictUrl["url"] as? URL else {
                    call.resolve([ "result": false, "method": "initPlayer",
                                   "message": "url not defined"])
                    return
                }
                var subTitle: URL?
                if subTitlePath.count > 0 {

                    let dictSubTitle: [String: Any] =
                        getURLFromFilePath(filePath: subTitlePath)
                    if let message = dictSubTitle["message"] as? String {
                        if message.count > 0 {
                            call.resolve([ "result": false, "method": "initPlayer",
                                           "message": message])
                            return
                        }
                    }
                    guard let sturl = dictSubTitle["url"] as? URL else {
                        call.resolve([ "result": false, "method": "initPlayer",
                                       "message": "subtitle url not defined"])
                        return
                    }
                    subTitle = sturl
                }
                guard let call = self.call else { return }
                self.createVideoPlayerFullscreenView(
                    call: call, videoUrl: url, rate: videoRate,
                    exitOnEnd: exitOnEnd, loopOnEnd: loopOnEnd,
                    pipEnabled: pipEnabled,
                    backModeEnabled: backModeEnabled,
                    showControls: showControls,
                    displayMode: displayMode,
                    subTitleUrl: subTitle,
                    subTitleLanguage: subTitleLanguage,
                    subTitleOptions: subTitleOptions,
                    headers: headers,
                    title: title,
                    smallTitle: smallTitle,
                    artwork: artwork,
                    subtitleTracks: subtitleTracks,
                    selectedSubtitleId: selectedSubtitleId,
                    positionUpdateInterval: positionUpdateInterval)

            }
        } else {
            call.resolve([ "result": false,
                           "method": "initPlayer",
                           "message": "Not implemented"])
            return
        }
    }
    // swiftlint:enable function_body_length
    // swiftlint:enable cyclomatic_complexity

    // MARK: - Play the given player

    @objc func isPlaying(_ call: CAPPluginCall) {
        self.call = call
        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "isPlaying", "message": error])
            return
        }
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {

            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    let isPlaying: Bool = playerView.isPlaying
                    call.resolve([ "result": true, "method": "isPlaying", "value": isPlaying])
                    return
                }
            } else {
                let error: String = "Fullscreen player not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "isPlaying", "message": error])
                return
            }
        }
    }
    // MARK: - Play the given player

    @objc func play(_ call: CAPPluginCall) {
        self.call = call
        
        // Check if player has been dismissed
        if self.isPlayerDismissed {
            let error: String = "Player has been dismissed"
            Self.logger.warning("\(error, privacy: .public) - ignoring play call")
            call.resolve([ "result": false, "method": "play", "message": error])
            return
        }
        
        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "play", "message": error])
            return
        }
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {

            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    playerView.play()
                    call.resolve([ "result": true, "method": "play", "value": true])
                    return
                }
            } else {
                let error: String = "Fullscreen player not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "play", "message": error])
                return
            }
        }
    }

    // MARK: - Pause the given player

    @objc func pause(_ call: CAPPluginCall) {
        self.call = call
        
        // Check if player has been dismissed
        if self.isPlayerDismissed {
            let error: String = "Player has been dismissed"
            Self.logger.warning("\(error, privacy: .public) - ignoring pause call")
            call.resolve([ "result": false, "method": "pause", "message": error])
            return
        }

        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "pause", "message": error])
            return
        }
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    playerView.pause()
                    call.resolve([ "result": true, "method": "pause", "value": true])
                    return
                }
            } else {
                let error: String = "Fullscreen player not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "pause", "message": error])
                return
            }
        }
    }

    // MARK: - get Duration for the given player

    @objc func getDuration(_ call: CAPPluginCall) {
        self.call = call

        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "getDuration", "message": error])
            return
        }
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    let duration: Double = playerView.getDuration()
                    call.resolve([ "result": true, "method": "getDuration", "value": duration])
                    return
                }
            } else {
                let error: String = "Fullscreen playerId not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "getDuration", "message": error])
                return
            }
        }
    }

    // MARK: - get CurrentTime for the given player

    @objc func getCurrentTime(_ call: CAPPluginCall) {
        self.call = call

        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "getCurrentTime", "message": error])
            return
        }
        
        // Check if player has been dismissed
        if self.isPlayerDismissed {
            let error: String = "Player has been dismissed"
            Self.logger.warning("\(error, privacy: .public) - ignoring getCurrentTime call")
            call.resolve([ "result": false, "method": "getCurrentTime", "message": error])
            return
        }
        
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    let currentTime: Double = playerView.getCurrentTime()
                    call.resolve([ "result": true, "method": "getCurrentTime",
                                   "value": currentTime])
                    return
                }
            } else {
                let error: String = "Fullscreen playerId not found"
                Self.logger.warning("\(error, privacy: .public) - player may have been dismissed")
                call.resolve([ "result": false, "method": "getCurrentTime", "message": error])
                return
            }

        }
    }

    // MARK: - getLastKnownPosition (persisted on each position tick; survives WebView suspend)

    @objc func getLastKnownPosition(_ call: CAPPluginCall) {
        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "getLastKnownPosition", "message": error])
            return
        }
        let key = Self.lastKnownPositionKeyPrefix + playerId
        let stored = UserDefaults.standard.double(forKey: key)
        call.resolve([ "result": true, "method": "getLastKnownPosition", "value": stored])
    }

    // MARK: - set CurrentTime for the given player

    @objc func setCurrentTime(_ call: CAPPluginCall) {
        self.call = call
        
        // Check if player has been dismissed
        if self.isPlayerDismissed {
            let error: String = "Player has been dismissed"
            Self.logger.warning("\(error, privacy: .public) - ignoring setCurrentTime call")
            call.resolve([ "result": false, "method": "setCurrentTime", "message": error])
            return
        }

        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "setCurrentTime", "message": error])
            return
        }
        guard let seekTime = call.getDouble("seektime")
            ?? Self.parseSeekTimeSeconds(from: call.options["seektime"]) else {
            let error: String = "Must provide a time in second"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "setCurrentTime", "message": error])
            return
        }
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    playerView.setCurrentTime(time: seekTime)
                    call.resolve([ "result": true, "method": "setCurrentTime",
                                   "value": seekTime])
                    return
                }
            } else {
                let error: String = "Fullscreen playerId not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "setCurrentTime", "message": error])
                return
            }
        }
    }

    // MARK: - get Volume for the given player

    @objc func getVolume(_ call: CAPPluginCall) {
        self.call = call

        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "getVolume", "message": error])
            return
        }
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    let volume: Float = playerView.getVolume()
                    call.resolve([ "result": true, "method": "getVolume", "value": volume])
                    return
                }
            } else {
                let error: String = "Fullscreen playerId not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "getVolume", "message": error])
                return
            }
        }
    }

    // MARK: - set Volume for the given player

    @objc func setVolume(_ call: CAPPluginCall) {
        self.call = call

        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "setVolume", "message": error])
            return
        }
        guard let volume = call.options["volume"] as? Float else {
            let error: String = "Must provide a volume value"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "setVolume", "message": error])

            return
        }
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    playerView.setVolume(volume: volume)
                    call.resolve([ "result": true, "method": "setVolume", "value": volume])
                    return
                }
            } else {
                let error: String = "Fullscreen playerId not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "setVolume", "message": error])
                return
            }
        }

    }

    // MARK: - get Muted for the given player

    @objc func getMuted(_ call: CAPPluginCall) {
        self.call = call

        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "getMuted", "message": error])
            return
        }
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    let muted: Bool = playerView.getMuted()
                    call.resolve([ "result": true, "method": "getMuted", "value": muted])
                    return
                }
            } else {
                let error: String = "Fullscreen playerId not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "getMuted", "message": error])
                return
            }
        }
    }

    // MARK: - set Muted for the given player

    @objc func setMuted(_ call: CAPPluginCall) {
        self.call = call

        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "setMuted", "message": error])
            return
        }
        guard let muted = call.options["muted"] as? Bool else {
            let error: String = "Must provide a boolean true/false"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "setMuted", "message": error])
            return
        }
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    playerView.setMuted(muted: muted)
                    call.resolve([ "result": true, "method": "setMuted", "value": muted])
                    return
                }
            } else {
                let error: String = "Fullscreen playerId not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "setMuted", "message": error])
                return
            }
        }
    }

    // MARK: - Stop all player(s) playing

    @objc func stopAllPlayers(_ call: CAPPluginCall) {
        self.call = call
        if self.mode == "fullscreen" {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    if playerView.isPlaying {
                        playerView.pause()
                    }
                    call.resolve([ "result": true, "method": "stopAllPlayers", "value": true])
                    return
                }
            } else {
                let error: String = "Fullscreen player not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "stopAllPlayers", "message": error])
                return
            }

        }
    }

    // MARK: - get Rate for the given player

    @objc func getRate(_ call: CAPPluginCall) {
        self.call = call

        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "getRate", "message": error])
            return
        }
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    let rate: Float = playerView.getRate()
                    call.resolve([ "result": true, "method": "getRate", "value": rate])
                    return
                }
            } else {
                let error: String = "Fullscreen playerId not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "getRate", "message": error])
                return
            }
        }
    }

    // MARK: - set Rate for the given player

    @objc func setRate(_ call: CAPPluginCall) {
        self.call = call

        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "setRate", "message": error])
            return
        }
        guard let rate = call.options["rate"] as? Float else {
            let error: String = "Must provide a rate value"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "setRate", "message": error])

            return
        }
        self.videoRate = rateList.contains(rate) ? rate : 1.0

        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async {
                    playerView.setRate(rate: self.videoRate)
                    call.resolve([ "result": true, "method": "setRate",
                                   "value": self.videoRate])
                    return
                }
            } else {
                let error: String = "Fullscreen playerId not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "setRate", "message": error])
                return
            }
        }

    }

    @objc func exitFullScreen(_ call: CAPPluginCall) {
        self.call = call
        
        guard let playerId = call.options["playerId"] as? String else {
            let error: String = "Must provide a playerId"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "exitFullScreen", "message": error])
            return
        }
        
        if self.mode == "fullscreen" && self.fsPlayerId == playerId {
            if let playerView = self.videoPlayerFullScreenView {
                DispatchQueue.main.async { [playerView] in
                    // Pause the video if it's playing
                    if playerView.isPlaying {
                        playerView.pause()
                    }
                    
                    // Use the existing notification system to trigger proper cleanup
                    NotificationCenter.default.post(name: .playerFullscreenDismiss, object: nil)
                    
                    // Resolve the call with success
                    call.resolve([ "result": true, "method": "exitFullScreen", "value": true])
                }
            } else {
                let error: String = "Fullscreen player not found"
                Self.logger.error("\(error, privacy: .public)")
                call.resolve([ "result": false, "method": "exitFullScreen", "message": error])
                return
            }
        } else {
            let error: String = "Invalid player mode or playerId mismatch"
            Self.logger.error("\(error, privacy: .public)")
            call.resolve([ "result": false, "method": "exitFullScreen", "message": error])
            return
        }
    }
}

// swiftlint:enable type_body_length
// swiftlint:enable file_length
