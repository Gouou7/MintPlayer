import Foundation
import AVFoundation
import Observation

@MainActor
@Observable
class AudioPlayer: NSObject, AVAudioPlayerDelegate {
    var currentSong: Song? {
        didSet { ArtworkStore.shared.setCurrentArtworkPath(currentSong?.coverPath) }
    }
    var volume: Float = 0.7
    var isPlaying: Bool = false
    var duration: TimeInterval = 0
    var playbackError: String?
    var isShuffleEnabled = false
    var isRepeatEnabled = false
    private(set) var queue: [Song] = []
    private(set) var history: [Song] = []
    private(set) var canUndoClearQueue = false
    private(set) var currentTime: TimeInterval = 0
    private(set) var timelineRevision = 0

    var preciseCurrentTime: TimeInterval {
        isPlaying ? audioPlayer?.currentTime ?? currentTime : currentTime
    }

    @ObservationIgnored private var clearedQueue: (queue: [Song], source: [Song], currentID: Song.ID?)?

    @ObservationIgnored private var audioPlayer: AVAudioPlayer?
    @ObservationIgnored private var playbackTimer: Timer?
    @ObservationIgnored private var currentIndex: Int?
    @ObservationIgnored private var sourceQueue: [Song] = []
    @ObservationIgnored private let volumeDefaultsKey = AppConfiguration.userDefaultsKey("player.volume")
    @ObservationIgnored private let playbackSessionDefaultsKey = AppConfiguration.userDefaultsKey("player.session")
    @ObservationIgnored private let playbackTimerInterval: TimeInterval = 0.2
    @ObservationIgnored private let volumeSliderExponent: Float = 2
    @ObservationIgnored private let playbackFadeDuration: TimeInterval = 0.22
    @ObservationIgnored private let nowPlayingService = NowPlayingService()
    @ObservationIgnored private var lastNowPlayingElapsedUpdate: TimeInterval = 0
    @ObservationIgnored private var lastSessionElapsedUpdate: TimeInterval = 0
    @ObservationIgnored private var pendingStartTime: TimeInterval?
    @ObservationIgnored private var playbackCountingSession: PlaybackCountingSession?
    @ObservationIgnored private var pendingPauseTask: Task<Void, Never>?

    @ObservationIgnored var onPlaybackCounted: ((Song.ID) -> Void)?

    var volumeSliderValue: Float {
        guard volume > 0 else { return 0 }
        return powf(volume, 1 / volumeSliderExponent)
    }

    override init() {
        let storedVolume = AppConfiguration.sharedUserDefaults.object(forKey: volumeDefaultsKey) as? Float
        volume = min(max(storedVolume ?? 0.7, 0), 1)
        super.init()

        // 配置音频会话
        setupAudioSession()
        setupRemoteCommandCenter()
    }

    // 配置音频会话
    private func setupAudioSession() {
        // macOS 中不需要 AVAudioSession，当前直接使用 AVAudioPlayer 播放本地文件。
    }

    var upcomingSongs: [Song] {
        guard let currentSong, let index = queue.firstIndex(where: { $0.id == currentSong.id }) else { return queue }
        return Array(queue.dropFirst(index + 1))
    }

    private func invalidateQueueUndo() {
        clearedQueue = nil
        canUndoClearQueue = false
    }

    func undoClearQueue() {
        guard let saved = clearedQueue, saved.currentID == currentSong?.id else {
            invalidateQueueUndo()
            return
        }
        queue = saved.queue
        sourceQueue = saved.source
        currentIndex = currentSong.flatMap { song in queue.firstIndex { $0.id == song.id } }
        invalidateQueueUndo()
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    func removeUpcomingSongs(withIDs ids: Set<Song.ID>) {
        let removable = Set(upcomingSongs.map(\.id)).intersection(ids)
        guard !removable.isEmpty else { return }
        invalidateQueueUndo()
        queue.removeAll { removable.contains($0.id) }
        sourceQueue.removeAll { removable.contains($0.id) }
        currentIndex = currentSong.flatMap { song in queue.firstIndex { $0.id == song.id } }
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    func moveUpcomingSongs(from offsets: IndexSet, to destination: Int) {
        var upcoming = upcomingSongs
        guard !offsets.isEmpty, offsets.allSatisfy({ upcoming.indices.contains($0) }),
              (0...upcoming.count).contains(destination) else { return }
        let moved = offsets.map { upcoming[$0] }
        let insertion = destination - offsets.filter { $0 < destination }.count
        for index in offsets.reversed() { upcoming.remove(at: index) }
        upcoming.insert(contentsOf: moved, at: insertion)
        invalidateQueueUndo()
        queue = Array(queue.prefix(queue.count - upcoming.count)) + upcoming
        let upcomingIDs = Set(upcoming.map(\.id))
        var next = upcoming.makeIterator()
        sourceQueue = sourceQueue.map { upcomingIDs.contains($0.id) ? (next.next() ?? $0) : $0 }
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    func replayHistorySong(_ song: Song) {
        playImmediatelyPreservingUpcoming(song)
    }

    func playImmediatelyPreservingUpcoming(_ song: Song) {
        let upcoming = upcomingSongs.filter { $0.id != song.id }
        invalidateQueueUndo()
        queue = [song] + upcoming
        let upcomingIDs = Set(upcoming.map(\.id))
        sourceQueue = [song] + sourceQueue.filter { upcomingIDs.contains($0.id) }
        currentIndex = 0
        start(song: song)
    }

    func moveUpcomingSong(_ songID: Song.ID, before targetID: Song.ID?) -> Bool {
        let upcoming = upcomingSongs
        guard let source = upcoming.firstIndex(where: { $0.id == songID }) else { return false }
        let destination: Int
        if let targetID {
            guard let index = upcoming.firstIndex(where: { $0.id == targetID }) else { return false }
            destination = index
        } else {
            destination = upcoming.count
        }
        moveUpcomingSongs(from: IndexSet(integer: source), to: destination)
        return true
    }

    func refreshLibrarySongs(_ songs: [Song]) {
        let songsByID = Dictionary(uniqueKeysWithValues: songs.map { ($0.id, $0) })
        let currentID = currentSong?.id
        let refreshed: (Song) -> Song? = { song in
            songsByID[song.id] ?? (song.id == currentID ? song : nil)
        }
        queue = queue.compactMap(refreshed)
        sourceQueue = sourceQueue.compactMap(refreshed)
        history = history.compactMap { songsByID[$0.id] }
        if let currentID, let updatedSong = songsByID[currentID] { currentSong = updatedSong }
        currentIndex = queue.firstIndex { $0.id == currentID }
        if let saved = clearedQueue {
            let restoredQueue = saved.queue.compactMap(refreshed)
            let restoredSource = saved.source.compactMap(refreshed)
            let nextIndex = restoredQueue.firstIndex { $0.id == currentID }.map { $0 + 1 } ?? 0
            if nextIndex < restoredQueue.count {
                clearedQueue = (restoredQueue, restoredSource, saved.currentID)
            } else {
                invalidateQueueUndo()
            }
        }
        updateRemoteCommandAvailability()
        updateNowPlayingInfo()
        savePlaybackSession()
    }

    func retryPlayback() {
        guard let currentSong else { return }
        pendingStartTime = currentTime
        start(song: currentSong)
    }

    // 播放歌曲
    func play(song: Song) {
        invalidateQueueUndo()
        if queue.isEmpty {
            queue = [song]
            sourceQueue = [song]
            currentIndex = 0
        } else if let index = queue.firstIndex(where: { $0.id == song.id }) {
            currentIndex = index
        } else {
            queue.append(song)
            appendToSourceQueueIfNeeded(song)
            currentIndex = queue.count - 1
        }

        start(song: song)
    }

    // 使用指定队列播放歌曲
    func play(song: Song, in songs: [Song]) {
        invalidateQueueUndo()
        configureQueue(startingWith: song, sourceSongs: songs, shuffled: isShuffleEnabled)
        start(song: song)
    }

    // 顺序播放指定歌曲列表
    func play(songs: [Song]) {
        guard let firstSong = songs.first else { return }
        isShuffleEnabled = false
        play(song: firstSong, in: songs)
    }

    // 随机播放指定歌曲列表，并同步播放器随机状态
    func shuffle(songs: [Song]) {
        invalidateQueueUndo()
        guard !songs.isEmpty else { return }

        isShuffleEnabled = true
        sourceQueue = songs
        queue = freshlyShuffled(songs, avoiding: queue)
        currentIndex = 0

        guard let firstSong = queue.first else { return }
        start(song: firstSong)
    }

    // 更新播放队列
    func setQueue(_ songs: [Song]) {
        invalidateQueueUndo()
        if let currentSong = currentSong {
            configureQueue(startingWith: currentSong, sourceSongs: songs, shuffled: isShuffleEnabled)
        } else {
            sourceQueue = songs
            queue = isShuffleEnabled ? songs.shuffled() : songs
            currentIndex = nil
        }
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    // 下一首播放
    func playNext(_ song: Song) {
        invalidateQueueUndo()
        guard song.id != currentSong?.id else { return }
        queue.removeAll { $0.id == song.id }
        sourceQueue.removeAll { $0.id == song.id }
        currentIndex = currentSong.flatMap { current in queue.firstIndex { $0.id == current.id } }
        let insertIndex = min((currentIndex ?? -1) + 1, queue.count)
        queue.insert(song, at: insertIndex)
        insertIntoSourceQueueAfterCurrentIfNeeded(song)
        if currentIndex == nil {
            currentIndex = 0
        }
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    // 加入队列末尾
    func addToQueue(_ song: Song) {
        invalidateQueueUndo()
        guard !queue.contains(where: { $0.id == song.id }) else { return }
        queue.append(song)
        appendToSourceQueueIfNeeded(song)
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    // 从队列移除
    func removeFromQueue(songId: UUID) {
        invalidateQueueUndo()
        guard songId != currentSong?.id else { return }
        guard let index = queue.firstIndex(where: { $0.id == songId }) else { return }
        queue.remove(at: index)
        sourceQueue.removeAll { $0.id == songId }

        if let currentIndex {
            if index < currentIndex {
                self.currentIndex = currentIndex - 1
            } else if index == currentIndex {
                self.currentIndex = nil
            }
        }
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    // 清空队列
    func clearQueue() {
        guard !upcomingSongs.isEmpty else { return }
        clearedQueue = (queue, sourceQueue, currentSong?.id)
        canUndoClearQueue = true
        if let currentSong {
            queue = [currentSong]
            sourceQueue = [currentSong]
            currentIndex = 0
        } else {
            queue.removeAll()
            sourceQueue.removeAll()
            currentIndex = nil
        }
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    func restoreLastSession(from songs: [Song]) {
        guard currentSong == nil,
              let session = loadPlaybackSession(),
              let restoredSong = resolveSong(id: session.currentSongId, path: session.currentSongPath, from: songs)
        else { return }

        let restoredQueue = session.queue.compactMap { item in
            resolveSong(id: item.id, path: item.path, from: songs)
        }
        let restoredSourceQueue = session.sourceQueue?.compactMap { item in
            resolveSong(id: item.id, path: item.path, from: songs)
        } ?? []
        queue = queueIncludingCurrentSong(restoredSong, songs: restoredQueue)
        sourceQueue = queueIncludingCurrentSong(
            restoredSong,
            songs: restoredSourceQueue.isEmpty ? queue : restoredSourceQueue
        )
        currentIndex = queue.firstIndex(where: { $0.id == restoredSong.id })
        currentSong = restoredSong
        duration = restoredSong.duration
        currentTime = min(max(session.currentTime, 0), max(restoredSong.duration, 0))
        pendingStartTime = currentTime
        isShuffleEnabled = session.isShuffleEnabled
        isRepeatEnabled = session.isRepeatEnabled
        isPlaying = false
        timelineRevision &+= 1
        updateNowPlayingInfo()
        updateRemoteCommandAvailability()
    }

    private func start(song: Song) {
        defer { timelineRevision &+= 1 }
        cancelPendingPause()
        updatePlaybackCounting()
        if currentSong?.id != song.id {
            pendingStartTime = nil
        }

        if let previousSong = currentSong, previousSong.id != song.id {
            history.insert(previousSong, at: 0)
            if history.count > 50 {
                history.removeLast(history.count - 50)
            }
        }

        currentSong = song
        playbackError = nil
        playbackTimer?.invalidate()
        audioPlayer?.stop()

        duration = song.duration
        currentTime = min(max(pendingStartTime ?? 0, 0), max(duration, 0))
        // 加载真实的音频文件
        let url = URL(fileURLWithPath: song.path)
        do {
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw PlaybackFailure.fileMissing
            }
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                throw PlaybackFailure.fileUnreadable
            }
            audioPlayer = nil
            let player: AVAudioPlayer
            do { player = try AVAudioPlayer(contentsOf: url) }
            catch { throw PlaybackFailure.decodeFailed }
            audioPlayer = player
            audioPlayer?.delegate = self
            audioPlayer?.volume = volume
            audioPlayer?.prepareToPlay()

            // 获取真实的歌曲时长
            duration = audioPlayer?.duration ?? song.duration
            let startTime = min(max(pendingStartTime ?? 0, 0), max(duration, 0))
            audioPlayer?.currentTime = startTime
            currentTime = startTime
            pendingStartTime = nil

            // 开始播放
            guard player.play() else { throw PlaybackFailure.decodeFailed }
            isPlaying = true
            startPlaybackCounting(for: song, duration: duration)
            updateNowPlayingInfo()
            updateRemoteCommandAvailability()

            // 启动播放计时器
            startPlaybackTimer()
            savePlaybackSession()

            print("Playing: \(song.title) by \(song.artist)")
        } catch {
            print("Error playing song: \(error)")
            playbackError = L10n.current(.playbackFailed, song.title, error.localizedDescription)
            audioPlayer = nil
            pendingStartTime = nil
            isPlaying = false
            playbackCountingSession = nil
            updateNowPlayingInfo()
            updateRemoteCommandAvailability()
            savePlaybackSession()
        }
    }

    // 暂停播放
    func pause() {
        guard isPlaying else { return }

        currentTime = preciseCurrentTime
        isPlaying = false
        timelineRevision &+= 1
        updatePlaybackCounting()
        playbackTimer?.invalidate()
        fadeOutAndPause()
        updateNowPlayingPlaybackState()
        savePlaybackSession()
        print("Paused")
    }

    // 恢复播放
    func resume() {
        cancelPendingPause()

        if currentTime >= duration, let currentSong {
            pendingStartTime = nil
            play(song: currentSong)
            return
        }

        if let audioPlayer {
            audioPlayer.volume = 0
            guard audioPlayer.play() else {
                reportPlaybackFailure()
                return
            }
            playbackError = nil
            audioPlayer.setVolume(volume, fadeDuration: playbackFadeDuration)
            isPlaying = true
            timelineRevision &+= 1
            resumePlaybackCounting()
            startPlaybackTimer()
            updateNowPlayingPlaybackState()
            savePlaybackSession()
            print("Resumed")
        } else if let currentSong {
            play(song: currentSong)
        }
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    // 停止播放
    func stop() {
        cancelPendingPause()
        isPlaying = false
        updatePlaybackCounting()
        audioPlayer?.stop()
        audioPlayer?.currentTime = 0
        playbackTimer?.invalidate()
        pendingStartTime = nil
        currentTime = 0
        timelineRevision &+= 1
        updateNowPlayingPlaybackState()
        savePlaybackSession()
        print("Stopped")
    }

    // 上一曲
    func previous() {
        invalidateQueueUndo()
        guard !queue.isEmpty else { return }

        if currentTime > 3, let currentSong {
            seek(to: 0)
            if isPlaying {
                audioPlayer?.play()
            } else {
                self.currentSong = currentSong
            }
            return
        }

        let index = currentIndex ?? queue.firstIndex(where: { $0.id == currentSong?.id }) ?? 0

        let previousIndex = index == 0 ? (isRepeatEnabled ? queue.count - 1 : 0) : index - 1
        currentIndex = previousIndex
        start(song: queue[previousIndex])
    }

    // 下一曲
    func next() {
        invalidateQueueUndo()
        guard !queue.isEmpty else {
            finishPlayback()
            return
        }

        let index = currentIndex ?? queue.firstIndex(where: { $0.id == currentSong?.id }) ?? 0

        guard index < queue.count - 1 else {
            if isRepeatEnabled {
                startNextQueueCycle()
            } else {
                finishPlayback()
            }
            return
        }

        let nextIndex = index + 1
        currentIndex = nextIndex
        start(song: queue[nextIndex])
    }

    // 切换随机播放
    func toggleShuffle() {
        invalidateQueueUndo()
        isShuffleEnabled.toggle()
        if isShuffleEnabled {
            shuffleUpcomingQueue()
        } else {
            restoreSourceQueueOrder()
        }
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    // 切换列表循环
    func toggleRepeat() {
        isRepeatEnabled.toggle()
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    // 调整音量
    func setVolume(_ value: Float) {
        let normalizedValue = min(max(value, 0), 1)
        volume = normalizedValue
        if isPlaying {
            audioPlayer?.setVolume(normalizedValue, fadeDuration: playbackFadeDuration)
        } else {
            audioPlayer?.volume = normalizedValue
        }
        AppConfiguration.sharedUserDefaults.set(normalizedValue, forKey: volumeDefaultsKey)
    }

    func setVolumeFromSlider(_ value: Float) {
        let normalizedValue = min(max(value, 0), 1)
        setVolume(powf(normalizedValue, volumeSliderExponent))
    }

    // 跳转到指定时间
    func seek(to time: TimeInterval) {
        guard time.isFinite else { return }
        updatePlaybackCounting()
        let normalizedTime = min(max(time, 0), duration)
        audioPlayer?.currentTime = normalizedTime
        if audioPlayer == nil, currentSong != nil {
            pendingStartTime = normalizedTime
        }
        currentTime = normalizedTime
        timelineRevision &+= 1
        updateNowPlayingPlaybackState()
        savePlaybackSession()
    }

    // 启动播放计时器
    private func startPlaybackTimer() {
        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: playbackTimerInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, let player = self.audioPlayer else { return }
                let updatedTime = player.currentTime
                if self.currentTime != updatedTime {
                    self.currentTime = updatedTime
                }

                if abs(self.currentTime - self.lastNowPlayingElapsedUpdate) >= 1 {
                    self.updateNowPlayingPlaybackState()
                }

                if abs(self.currentTime - self.lastSessionElapsedUpdate) >= 5 {
                    self.savePlaybackSession()
                    self.lastSessionElapsedUpdate = self.currentTime
                }

                self.updatePlaybackCounting()
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.audioPlayer === player else { return }
            guard flag else {
                self.reportPlaybackFailure()
                return
            }
            self.currentTime = self.duration
            self.next()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.audioPlayer === player else { return }
            self.reportPlaybackFailure()
        }
    }

    private func reportPlaybackFailure() {
        cancelPendingPause()
        updatePlaybackCounting()
        playbackTimer?.invalidate()
        audioPlayer?.stop()
        audioPlayer = nil
        isPlaying = false
        playbackCountingSession = nil
        playbackError = L10n.current(.playbackFailed, currentSong?.title ?? "", L10n.current(.audioDecodeFailed))
        updateNowPlayingInfo()
        updateRemoteCommandAvailability()
        savePlaybackSession()
    }

    private func shuffleUpcomingQueue() {
        guard !queue.isEmpty else {
            queue = sourceQueue.shuffled()
            currentIndex = nil
            return
        }

        guard let currentSong,
              (currentIndex ?? queue.firstIndex(where: { $0.id == currentSong.id })) != nil else {
            if sourceQueue.isEmpty {
                sourceQueue = queue
            }
            queue = sourceQueue.shuffled()
            currentIndex = nil
            return
        }

        if sourceQueue.isEmpty {
            sourceQueue = queue
        }

        let upcomingSongs = sourceQueue
            .filter { $0.id != currentSong.id }
            .shuffled()

        queue = [currentSong] + upcomingSongs
        currentIndex = 0
    }

    private func restoreSourceQueueOrder() {
        guard !sourceQueue.isEmpty else { return }

        if let currentSong, !sourceQueue.contains(where: { $0.id == currentSong.id }) {
            sourceQueue.insert(currentSong, at: 0)
        }

        queue = sourceQueue
        currentIndex = currentSong.flatMap { currentSong in
            queue.firstIndex { $0.id == currentSong.id }
        }
    }

    private func startNextQueueCycle() {
        guard let currentSong else {
            finishPlayback()
            return
        }

        if isShuffleEnabled {
            var nextCycle = (sourceQueue.isEmpty ? queue : sourceQueue).shuffled()
            if nextCycle.count > 1,
               nextCycle.first?.id == currentSong.id,
               let differentSongIndex = nextCycle.firstIndex(where: { $0.id != currentSong.id }) {
                nextCycle.swapAt(0, differentSongIndex)
            }
            queue = nextCycle
        } else if !sourceQueue.isEmpty {
            queue = sourceQueue
        }

        guard let firstSong = queue.first else {
            finishPlayback()
            return
        }

        currentIndex = 0
        start(song: firstSong)
    }

    private func configureQueue(startingWith song: Song, sourceSongs: [Song], shuffled: Bool) {
        sourceQueue = queueIncludingCurrentSong(song, songs: sourceSongs)

        if shuffled {
            queue = [song] + sourceQueue.filter { $0.id != song.id }.shuffled()
            currentIndex = 0
        } else {
            queue = sourceQueue
            currentIndex = queue.firstIndex { $0.id == song.id }
        }
    }

    private func freshlyShuffled(_ songs: [Song], avoiding previousQueue: [Song]) -> [Song] {
        guard songs.count > 1 else { return songs }

        let previousOrder = previousQueue.map(\.id)
        var generator = SystemRandomNumberGenerator()
        var shuffledSongs = songs
        shuffledSongs.shuffle(using: &generator)

        if shuffledSongs.map(\.id) == previousOrder {
            let swapIndex = Int.random(in: 1..<shuffledSongs.count, using: &generator)
            shuffledSongs.swapAt(0, swapIndex)
        }

        return shuffledSongs
    }

    private func queueIncludingCurrentSong(_ song: Song, songs: [Song]) -> [Song] {
        guard !songs.contains(where: { $0.id == song.id }) else { return songs }
        return [song] + songs
    }

    private func appendToSourceQueueIfNeeded(_ song: Song) {
        guard !sourceQueue.contains(where: { $0.id == song.id }) else { return }
        sourceQueue.append(song)
    }

    private func insertIntoSourceQueueAfterCurrentIfNeeded(_ song: Song) {
        guard !sourceQueue.contains(where: { $0.id == song.id }) else { return }

        guard let currentSong,
              let sourceIndex = sourceQueue.firstIndex(where: { $0.id == currentSong.id })
        else {
            sourceQueue.append(song)
            return
        }

        sourceQueue.insert(song, at: min(sourceIndex + 1, sourceQueue.count))
    }

    private func finishPlayback() {
        cancelPendingPause()
        isPlaying = false
        updatePlaybackCounting()
        playbackTimer?.invalidate()
        audioPlayer?.stop()
        currentTime = duration
        timelineRevision &+= 1
        updateNowPlayingPlaybackState()
        savePlaybackSession()
    }

    private func startPlaybackCounting(for song: Song, duration: TimeInterval) {
        let threshold = duration * 0.6
        guard threshold.isFinite, threshold > 0 else {
            playbackCountingSession = nil
            return
        }

        playbackCountingSession = PlaybackCountingSession(
            songID: song.id,
            countedThreshold: threshold,
            accumulatedPlaybackTime: 0,
            lastStartedAt: Date(),
            hasCounted: false
        )
    }

    private func resumePlaybackCounting() {
        guard var session = playbackCountingSession,
              !session.hasCounted,
              session.lastStartedAt == nil
        else { return }

        session.lastStartedAt = Date()
        playbackCountingSession = session
    }

    private func fadeOutAndPause() {
        guard let player = audioPlayer else { return }

        cancelPendingPause()
        player.setVolume(0, fadeDuration: playbackFadeDuration)
        let delay = playbackFadeDuration
        pendingPauseTask = Task { [weak self, weak player] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, let player, self.audioPlayer === player, !self.isPlaying else { return }
            player.pause()
            player.volume = self.volume
            self.pendingPauseTask = nil
        }
    }

    private func cancelPendingPause() {
        pendingPauseTask?.cancel()
        pendingPauseTask = nil
    }

    private func updatePlaybackCounting() {
        guard var session = playbackCountingSession,
              !session.hasCounted,
              let lastStartedAt = session.lastStartedAt
        else { return }

        let now = Date()
        session.accumulatedPlaybackTime += max(0, now.timeIntervalSince(lastStartedAt))
        session.lastStartedAt = isPlaying ? now : nil

        if session.accumulatedPlaybackTime >= session.countedThreshold {
            session.hasCounted = true
            session.lastStartedAt = nil
            onPlaybackCounted?(session.songID)
        }

        playbackCountingSession = session
    }

    // 接入系统“正在播放”和媒体键控制
    private func setupRemoteCommandCenter() {
        nowPlayingService.configureRemoteCommands(
            play: { [weak self] in
                guard let self, self.currentSong != nil else { return false }
                Task { @MainActor [weak self] in self?.resume() }
                return true
            },
            pause: { [weak self] in
                guard let self, self.currentSong != nil else { return false }
                Task { @MainActor [weak self] in self?.pause() }
                return true
            },
            togglePlayPause: { [weak self] in
                guard let self, self.currentSong != nil else { return false }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isPlaying ? self.pause() : self.resume()
                }
                return true
            },
            nextTrack: { [weak self] in
                guard let self, self.hasNextTrack else { return false }
                Task { @MainActor [weak self] in self?.next() }
                return true
            },
            previousTrack: { [weak self] in
                guard let self, self.hasPreviousTrack else { return false }
                Task { @MainActor [weak self] in self?.previous() }
                return true
            },
            seek: { [weak self] position in
                guard let self, self.currentSong != nil else { return false }
                Task { @MainActor [weak self] in self?.seek(to: position) }
                return true
            }
        )
        updateRemoteCommandAvailability()
    }

    private var hasNextTrack: Bool {
        guard !queue.isEmpty else { return false }
        if isRepeatEnabled {
            return true
        }
        let index = currentIndex ?? queue.firstIndex(where: { $0.id == currentSong?.id }) ?? 0
        return index < queue.count - 1
    }

    private var hasPreviousTrack: Bool {
        guard !queue.isEmpty else { return false }
        if currentTime > 3 || isRepeatEnabled {
            return true
        }
        let index = currentIndex ?? queue.firstIndex(where: { $0.id == currentSong?.id }) ?? 0
        return index > 0
    }

    private func updateRemoteCommandAvailability() {
        nowPlayingService.updateCommandAvailability(
            hasSong: currentSong != nil,
            hasNextTrack: hasNextTrack,
            hasPreviousTrack: hasPreviousTrack
        )
    }

    private func updateNowPlayingInfo() {
        guard let currentSong else {
            nowPlayingService.clear()
            return
        }

        nowPlayingService.updateInfo(
            song: currentSong,
            duration: duration,
            elapsedTime: currentTime,
            isPlaying: isPlaying
        )
        lastNowPlayingElapsedUpdate = currentTime
    }

    private func updateNowPlayingPlaybackState() {
        guard currentSong != nil else {
            nowPlayingService.clear()
            return
        }

        if !nowPlayingService.hasNowPlayingInfo {
            updateNowPlayingInfo()
            return
        }

        nowPlayingService.updatePlaybackState(
            elapsedTime: currentTime,
            isPlaying: isPlaying
        )
        lastNowPlayingElapsedUpdate = currentTime
        updateRemoteCommandAvailability()
    }

    private func loadPlaybackSession() -> PlaybackSession? {
        guard let data = AppConfiguration.sharedUserDefaults.data(forKey: playbackSessionDefaultsKey) else { return nil }
        return try? JSONDecoder().decode(PlaybackSession.self, from: data)
    }

    private func savePlaybackSession() {
        guard let currentSong else { return }

        let session = PlaybackSession(
            currentSongId: currentSong.id,
            currentSongPath: currentSong.path,
            currentTime: currentTime,
            queue: queue.map { PlaybackSession.QueueItem(id: $0.id, path: $0.path) },
            sourceQueue: sourceQueue.map { PlaybackSession.QueueItem(id: $0.id, path: $0.path) },
            currentIndex: currentIndex ?? queue.firstIndex(where: { $0.id == currentSong.id }),
            isShuffleEnabled: isShuffleEnabled,
            isRepeatEnabled: isRepeatEnabled
        )

        if let data = try? JSONEncoder().encode(session) {
            AppConfiguration.sharedUserDefaults.set(data, forKey: playbackSessionDefaultsKey)
        }
    }

    private func resolveSong(id: Song.ID, path: String, from songs: [Song]) -> Song? {
        songs.first { $0.id == id } ?? songs.first { standardizedPath($0.path) == standardizedPath(path) }
    }

    private func standardizedPath(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    // 清理资源
    isolated deinit {
        cancelPendingPause()
        updatePlaybackCounting()
        savePlaybackSession()
        audioPlayer?.stop()
        playbackTimer?.invalidate()
        nowPlayingService.reset()
    }
}

private struct PlaybackCountingSession {
    let songID: Song.ID
    let countedThreshold: TimeInterval
    var accumulatedPlaybackTime: TimeInterval
    var lastStartedAt: Date?
    var hasCounted: Bool
}

private struct PlaybackSession: Codable {
    struct QueueItem: Codable {
        let id: UUID
        let path: String
    }

    let currentSongId: UUID
    let currentSongPath: String
    let currentTime: TimeInterval
    let queue: [QueueItem]
    let sourceQueue: [QueueItem]?
    let currentIndex: Int?
    let isShuffleEnabled: Bool
    let isRepeatEnabled: Bool
}

private enum PlaybackFailure: LocalizedError {
    case fileMissing, fileUnreadable, decodeFailed

    var errorDescription: String? {
        switch self {
        case .fileMissing: return L10n.current(.audioFileMissing)
        case .fileUnreadable: return L10n.current(.audioFileUnreadable)
        case .decodeFailed: return L10n.current(.audioDecodeFailed)
        }
    }
}
