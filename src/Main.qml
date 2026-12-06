import QtQuick
import QtQml
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtMultimedia
import "Format.js" as Format

ApplicationWindow {
    id: win
    width: 960
    height: 680
    minimumWidth: 640
    minimumHeight: 460
    visible: true
    title: backend.source.toString() === "" ? "omacut" : "omacut — " + fileName(backend.source)
    readonly property bool hasVideo: backend.source.toString() !== ""
    readonly property color accent: theme.accent
    readonly property color accentForeground: theme.accentForeground
    readonly property bool audioOutputReady: audioOutput !== null
    property var audioOutput: null
    property string noticeText: ""
    property bool helpVisible: false
    property bool quitConfirmVisible: false
    property bool openConfirmVisible: false
    // Cropping the clip under the playhead: the preview shows its whole frame
    // with the kept part framed in the accent.
    property bool cropMode: false
    // A crop drag changes no timing, so it needs no resync of the frame on
    // screen, and mustn't seek the player under the pointer.
    property bool cropping: false
    // Leaving crop mode mid-drag ends the gesture there, so the drag stays one
    // undo step and a later edit isn't folded into it.
    onCropModeChanged: {
        if (!cropMode) {
            cropping = false;
            timeline.endGesture();
        }
    }
    readonly property string statusText: noticeText !== "" ? noticeText : backend.status
    // Right-to-left languages mirror the window; the Translator sets the
    // application's layout direction.
    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft

    readonly property var timeline: backend.timeline
    // Quitting only warns about unexported edits. One clip spanning the whole
    // first video is never dirty — that's just the source.
    readonly property bool unexported: hasVideo && timeline.unexported
    // Quitting mid-export would stop it, so that asks too, edited or not.
    readonly property bool quitAsks: unexported || backend.exporting
    onQuitAsksChanged: if (!quitAsks) quitConfirmVisible = false
    // Editing shortcuts go quiet while a dialog or the help overlay is up,
    // a probe is about to replace the timeline, or a handle is dragged.
    // A confirmation or the shortcuts overlay is up, and has the keyboard.
    readonly property bool overlayOpen: quitConfirmVisible || openConfirmVisible || helpVisible
    readonly property bool editing: hasVideo && timeline.duration > 0 && !overlayOpen && !backend.probing && !editBar.interacting

    Material.theme: Material.Dark
    Material.accent: win.accent
    color: "#0e0e10"

    function fileName(url) {
        var s = url.toString();
        return s === "" ? "" : decodeURIComponent(s.substring(s.lastIndexOf('/') + 1));
    }
    function showNotice(text) {
        noticeText = text;
        noticeTimer.restart();
    }
    // Not while exporting: the export would mark the new edit as exported.
    // Replacing an unexported edit asks first, like quitting does.
    function openVideo() {
        if (backend.busy)
            return;
        if (unexported) {
            player.pause();
            openConfirmVisible = true;
            return;
        }
        backend.openVideoDialog();
    }
    function addVideo() {
        if (backend.busy)
            return;
        player.pause();
        backend.addVideoDialog(editBar.playheadSec);
    }
    // Dropped videos open into an empty window, and otherwise join the edit
    // after the clip under the playhead, in the order dropped, the way the +
    // button adds one. Adding is undoable, so a stray drop costs nothing.
    // Probing happens in the background, in drop order; a file that won't
    // open is skipped and the rest go on. When some made it, one notice
    // counts the skipped, since each error replaces the last.
    function dropVideos(urls) {
        return backend.addVideos(urls, editBar.playheadSec);
    }
    function exportVideo() {
        if (!win.hasVideo || timeline.duration <= 0 || backend.busy)
            return;
        player.pause();
        backend.exportDialog();
    }
    // Cropping is about the frame, not the time, so entering it pauses: the
    // clip cropped is the one under the playhead.
    function toggleCrop() {
        if (win.cropMode) {
            win.cropMode = false;
            return;
        }
        if (!win.hasVideo || timeline.duration <= 0)
            return;
        player.pause();
        win.cropMode = true;
    }
    // The whole frame of the clip under the playhead, uncropped again.
    function resetCrop() {
        if (stage.clipIndex >= 0)
            timeline.resetCrop(stage.clipIndex);
    }
    function ensureAudioOutput() {
        if (audioOutput === null && win.hasVideo)
            audioOutput = audioOutputComponent.createObject(win);
    }
    function releaseAudioOutput() {
        if (audioOutput === null)
            return;
        var oldAudioOutput = audioOutput;
        audioOutput = null;
        oldAudioOutput.destroy();
    }
    function playing() {
        return player.playbackState === MediaPlayer.PlayingState && !player.priming;
    }
    function togglePlay() {
        if (!win.hasVideo || timeline.duration <= 0)
            return;
        ensureAudioOutput();
        if (playing()) {
            player.pause();
            return;
        }
        // From the playhead, or from the top once at the end.
        var t = editBar.playheadSec >= timeline.duration - 0.03 ? 0 : editBar.playheadSec;
        var i = timeline.clipAt(t), clip = timeline.clips[i];
        editBar.playheadSec = t;
        player.show(i, clip.in + t - clip.start, true);
    }
    function seekTo(seconds) {
        if (!win.hasVideo || timeline.duration <= 0)
            return;
        var t = Math.max(0, Math.min(seconds, timeline.duration));
        var i = timeline.clipAt(t), clip = timeline.clips[i];
        editBar.playheadSec = t;
        player.show(i, clip.in + t - clip.start, playing());
    }
    // Moves the clip under the playhead one place earlier or later, keeping
    // the playhead on the same frame of it.
    function moveClipBy(direction) {
        var t = editBar.playheadSec, i = timeline.clipAt(t);
        var into = t - timeline.clipStart(i);
        if (i + direction < 0 || i + direction >= timeline.clips.length)
            return;
        timeline.moveClip(i, i + direction);
        seekTo(timeline.clipStart(i + direction) + into);
    }
    property bool quitting: false
    function requestQuit() {
        if (quitAsks) {
            if (player.playbackState === MediaPlayer.PlayingState)
                player.pause();
            quitConfirmVisible = true;
            return;
        }
        forceQuit();
    }
    // Closing the window is what reliably ends the app (quitOnLastWindowClosed);
    // Qt.quit() alone has proven ignorable in a live session, so it's only the
    // backstop. The quitting flag stops onClosing from re-asking on the way out.
    function forceQuit() {
        quitting = true;
        player.stop();
        releaseAudioOutput();
        win.close();
        Qt.quit();
    }

    Component.onCompleted: ensureAudioOutput()
    onHasVideoChanged: {
        if (hasVideo) {
            ensureAudioOutput();
        } else {
            cropMode = false;
            player.wasPlaying = false;
            player.lateEofResumeMs = -1;
            player.stop();
            releaseAudioOutput();
        }
    }
    onClosing: (close) => {
        if (win.quitting)
            return;
        // A close with the open confirmation up just puts it away, rather
        // than stacking the quit confirmation on top of it.
        if (win.openConfirmVisible) {
            close.accepted = false;
            win.openConfirmVisible = false;
            return;
        }
        if (win.quitAsks) {
            close.accepted = false;
            requestQuit();
            return;
        }
        forceQuit();
    }

    // The playback and editing shortcuts go quiet while the quit confirmation is
    // up — a disabled Shortcut also stops swallowing its key, which lets the
    // dialog's own keyboard navigation receive the arrows, Space and Enter.
    // 0-9 jump to 0%-90% of the whole edit.
    Instantiator {
        model: 10
        delegate: Shortcut {
            required property int index
            sequence: index.toString()
            context: Qt.ApplicationShortcut
            enabled: win.editing
            // Held down, repeats would keep seeking to the same spot.
            autoRepeat: false
            onActivated: seekTo(timeline.duration * index / 10)
        }
    }

    Shortcut {
        sequence: "Space"
        context: Qt.ApplicationShortcut
        enabled: win.hasVideo && !win.overlayOpen
        onActivated: togglePlay()
    }

    Shortcut {
        sequence: "Left"
        context: Qt.ApplicationShortcut
        enabled: win.editing
        onActivated: seekTo(editBar.playheadSec - 1)
    }

    Shortcut {
        sequence: "Right"
        context: Qt.ApplicationShortcut
        enabled: win.editing
        onActivated: seekTo(editBar.playheadSec + 1)
    }

    Shortcut {
        sequence: "Shift+Left"
        context: Qt.ApplicationShortcut
        enabled: win.editing
        onActivated: seekTo(editBar.playheadSec - 5)
    }

    Shortcut {
        sequence: "Shift+Right"
        context: Qt.ApplicationShortcut
        enabled: win.editing
        onActivated: seekTo(editBar.playheadSec + 5)
    }

    // A tap of Alt+Left/Right pauses and steps one video frame. Holding the
    // key repeats far faster than anyone taps, so a repeat within 100ms in
    // the same direction moves 0.2s instead, to cover ground quickly.
    property double lastAltStepAt: 0
    property int lastAltStepDirection: 0
    function altStep(direction) {
        var now = Date.now();
        var held = direction === lastAltStepDirection && now - lastAltStepAt < 100;
        lastAltStepAt = now;
        lastAltStepDirection = direction;
        if (held) {
            seekTo(editBar.playheadSec + 0.2 * direction);
        } else {
            // A source still loading must not start playing once it's in.
            player.pause();
            player.pendingPlay = false;
            backend.stepFrame(editBar.playheadSec, direction);
        }
    }

    Shortcut {
        sequence: "Alt+Left"
        context: Qt.ApplicationShortcut
        enabled: win.editing
        onActivated: altStep(-1)
    }

    Shortcut {
        sequence: "Alt+Right"
        context: Qt.ApplicationShortcut
        enabled: win.editing
        onActivated: altStep(1)
    }

    Shortcut {
        sequence: "["
        context: Qt.ApplicationShortcut
        enabled: win.editing
        onActivated: {
            player.pause();
            seekTo(timeline.edgeFrom(editBar.playheadSec, -1));
        }
    }

    Shortcut {
        sequence: "]"
        context: Qt.ApplicationShortcut
        enabled: win.editing
        onActivated: {
            player.pause();
            seekTo(timeline.edgeFrom(editBar.playheadSec, 1));
        }
    }

    Shortcut {
        sequence: "Alt+["
        context: Qt.ApplicationShortcut
        enabled: win.editing
        onActivated: moveClipBy(-1)
    }

    Shortcut {
        sequence: "Alt+]"
        context: Qt.ApplicationShortcut
        enabled: win.editing
        onActivated: moveClipBy(1)
    }

    Shortcut {
        sequence: "S"
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: win.editing
        onActivated: timeline.split(editBar.playheadSec)
    }

    Shortcut {
        sequences: ["X", "Delete", "Backspace"]
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: win.editing
        onActivated: timeline.removeAt(editBar.playheadSec)
    }

    Shortcut {
        sequence: "Ctrl+Space"
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: win.editing
        onActivated: {
            // The frame under the playhead becomes the clip's first, and the
            // playhead stays on it: now the clip's start, not as far into the
            // edit as before, which would be further into the footage.
            var i = timeline.clipAt(editBar.playheadSec), was = timeline.clips[i].in;
            timeline.trimTo(editBar.playheadSec, true);
            // The edit's resync shows the frame, keeping a pending play.
            if (timeline.clips[i].in !== was)
                editBar.playheadSec = timeline.clipStart(i);
        }
    }

    Shortcut {
        sequence: "Ctrl+Shift+Space"
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: win.editing
        onActivated: {
            // The clip now ends at the playhead, and the playhead stays at the
            // cut, on the clip's last frame, as when dragging its end handle;
            // the frame at the playhead itself now belongs to what follows.
            var t = editBar.playheadSec, i = timeline.clipAt(t), was = timeline.clips[i].out;
            // Within a millisecond of the end, the playhead is on the last
            // frame already: the cut is here, so pressing again does nothing.
            if (timeline.clipStart(i) + was - timeline.clips[i].in - t < 0.002)
                return;
            timeline.trimTo(t, false);
            var clip = timeline.clips[i];
            if (clip.out !== was)
                editBar.playheadSec = timeline.clipStart(i) + clip.out - clip.in - 0.001;
        }
    }

    Shortcut {
        sequence: "Z"
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: win.editing
        onActivated: editBar.toggleZoom()
    }

    Shortcut {
        sequence: "C"
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: win.editing
        onActivated: toggleCrop()
    }

    Shortcut {
        sequence: "F"
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: win.editing && !backend.busy
        onActivated: backend.saveFrame(editBar.playheadSec)
    }

    Shortcut {
        sequence: "Ctrl+Z"
        context: Qt.ApplicationShortcut
        enabled: win.editing && timeline.canUndo
        onActivated: timeline.undo()
    }

    Shortcut {
        sequences: ["Ctrl+Shift+Z", "Ctrl+Y"]
        context: Qt.ApplicationShortcut
        enabled: win.editing && timeline.canRedo
        onActivated: timeline.redo()
    }

    Shortcut {
        sequence: "Ctrl+S"
        context: Qt.ApplicationShortcut
        enabled: win.hasVideo && timeline.duration > 0 && !backend.busy && !win.helpVisible && !win.openConfirmVisible
        onActivated: {
            win.quitConfirmVisible = false;
            exportVideo();
        }
    }

    Shortcut {
        sequence: "Ctrl+O"
        context: Qt.ApplicationShortcut
        enabled: !win.overlayOpen && !backend.busy
        onActivated: openVideo()
    }

    Shortcut {
        sequence: "Ctrl+Shift+O"
        context: Qt.ApplicationShortcut
        enabled: win.editing && !backend.busy
        onActivated: addVideo()
    }

    // Off while a dialog is up, so the quit confirmation's own Q can answer:
    // two enabled shortcuts on one key are ambiguous and neither fires.
    Shortcut {
        sequence: "Q"
        context: Qt.ApplicationShortcut
        enabled: !win.overlayOpen
        onActivated: requestQuit()
    }

    Shortcut {
        sequence: "?"
        context: Qt.ApplicationShortcut
        onActivated: {
            if (!win.quitConfirmVisible && !win.openConfirmVisible)
                win.helpVisible = !win.helpVisible;
        }
    }

    Shortcut {
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        onActivated: {
            if (win.quitConfirmVisible)
                win.quitConfirmVisible = false;
            else if (win.openConfirmVisible)
                win.openConfirmVisible = false;
            else if (win.helpVisible)
                win.helpVisible = false;
            else if (win.cropMode)
                win.cropMode = false;
        }
    }

    MediaPlayer {
        id: player
        videoOutput: videoOut
        audioOutput: win.audioOutput

        // The clip on screen, and where to go once a newly set source has
        // loaded (pendingMs is -1 when nothing is waiting).
        property int clip: -1
        property int pendingMs: -1
        property bool pendingPlay: false
        // Switching sources first reports the old video as loaded again; only
        // a load that follows the new one starting counts.
        property bool loadStarted: false
        // A freshly loaded source shows black until played; playing it muted
        // until the first frame arrives, then pausing, puts that frame up.
        property bool priming: false
        property int primeMs: 0
        // Keep the exact paused seek target: rounding a frame up to the
        // clip's end must not turn the next backward step into a repeat.
        property real pausedSourceTime: -1

        // Remember active playback across EndOfMedia, since Qt can flip
        // playbackState to StoppedState before reporting EndOfMedia.
        property bool wasPlaying: false
        // Target ms to resume if a late EndOfMedia from the previous clip on
        // the same source arrives right after onPositionChanged sought away.
        property int lateEofResumeMs: -1

        // Shows sourceTime in clip index, and plays on from there if asked.
        function show(index, sourceTime, andPlay) {
            var url = backend.videos[timeline.clips[index].source].url;
            var ms = Math.round(sourceTime * 1000);
            pausedSourceTime = andPlay ? -1 : sourceTime;
            lateEofResumeMs = -1;
            if (!andPlay)
                wasPlaying = false;
            clip = index;
            // Compared as text: url values are never identical as objects.
            if (source.toString() !== url.toString() || mediaStatus === MediaPlayer.LoadingMedia) {
                pendingMs = ms;
                pendingPlay = andPlay;
                loadStarted = mediaStatus === MediaPlayer.LoadingMedia && source.toString() === url.toString();
                source = url;
                return;
            }
            pendingMs = -1;
            finishPriming();
            position = ms;
            if (andPlay)
                play();
        }

        // Moves a load still in progress to sourceTime in clip index, keeping
        // whether it plays once loaded.
        function retarget(index, sourceTime) {
            var url = backend.videos[timeline.clips[index].source].url;
            if (source.toString() !== url.toString()) {
                show(index, sourceTime, pendingPlay);
                return;
            }
            clip = index;
            pausedSourceTime = pendingPlay ? -1 : sourceTime;
            pendingMs = Math.round(sourceTime * 1000);
        }

        function startPriming(ms) {
            win.ensureAudioOutput();
            priming = true;
            primeMs = ms;
            position = ms;
            play();
            primeFallback.restart();
        }

        function finishPriming() {
            if (!priming)
                return;
            primeFallback.stop();
            pause();
            position = primeMs;
            priming = false;
        }

        onPlaybackStateChanged: {
            if (playbackState === MediaPlayer.PlayingState && !priming) {
                wasPlaying = true;
            } else if (playbackState === MediaPlayer.PausedState) {
                wasPlaying = false;
                lateEofResumeMs = -1;
            }
        }
        onMediaStatusChanged: {
            // A video that won't load leaves nothing to wait for.
            if (mediaStatus === MediaPlayer.InvalidMedia) {
                pendingMs = -1;
                wasPlaying = false;
                lateEofResumeMs = -1;
            }
            if (mediaStatus === MediaPlayer.LoadingMedia)
                loadStarted = true;
            if (mediaStatus === MediaPlayer.EndOfMedia) {
                if (priming) {
                    Qt.callLater(finishPriming);
                    return;
                }
                if (wasPlaying && pendingMs < 0) {
                    Qt.callLater(finishEndOfMedia);
                    return;
                }
            }
            // Seeking or playing from inside this handler makes the player
            // load the video over again, so it waits for the handler to return.
            if (pendingMs >= 0 && loadStarted
                    && (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia))
                Qt.callLater(takePending);
        }
        function advanceClip(fromPosition) {
            if (clip + 1 >= timeline.clips.length) {
                pause();
                if (!editBar.interacting)
                    editBar.playheadSec = timeline.duration;
                return;
            }
            var cur = timeline.clips[clip];
            var next = timeline.clips[clip + 1];
            var sameSource = fromPosition && cur.source === next.source;
            show(clip + 1, next.in, true);
            if (sameSource)
                lateEofResumeMs = Math.round(next.in * 1000);
        }
        function finishEndOfMedia() {
            if (!wasPlaying || pendingMs >= 0 || clip < 0 || clip >= timeline.clips.length)
                return;
            if (lateEofResumeMs >= 0) {
                var resumeMs = lateEofResumeMs;
                lateEofResumeMs = -1;
                show(clip, resumeMs / 1000, true);
                return;
            }
            wasPlaying = false;
            advanceClip(false);
        }
        function takePending() {
            if (pendingMs < 0)
                return;
            var ms = pendingMs;
            pendingMs = -1;
            if (pendingPlay) {
                position = ms;
                play();
            } else {
                startPriming(ms);
            }
        }
        onPositionChanged: {
            if (priming) {
                if (player.position > primeMs)
                    finishPriming();
                return;
            }
            if (pendingMs >= 0 || clip < 0 || clip >= timeline.clips.length)
                return;
            if (lateEofResumeMs >= 0 && playbackState === MediaPlayer.PlayingState
                    && player.position !== lateEofResumeMs)
                lateEofResumeMs = -1;
            var c = timeline.clips[clip], t = player.position / 1000;
            if (!win.playing() && pausedSourceTime >= 0
                    && player.position === Math.round(pausedSourceTime * 1000))
                t = pausedSourceTime;
            // Play the clips in order: carry on into a clip that continues
            // this one, jump to any other, and stop after the last.
            while (playbackState === MediaPlayer.PlayingState && t >= c.out - 0.03) {
                if (clip + 1 >= timeline.clips.length || !timeline.continues(clip)) {
                    advanceClip(true);
                    return;
                }
                clip += 1;
                c = timeline.clips[clip];
            }
            if (!editBar.interacting)
                editBar.playheadSec = c.start + Math.max(0, Math.min(t, c.out) - c.in);
        }
    }

    // After an edit, the clip under the playhead may be another one now, or
    // gone, so put the playhead's frame back up.
    Connections {
        target: win.timeline
        function onChanged() {
            Qt.callLater(win.resync);
        }
    }
    function resync() {
        if (!hasVideo || timeline.duration <= 0 || editBar.interacting || cropping)
            return;
        var t = Math.min(editBar.playheadSec, timeline.duration);
        var i = timeline.clipAt(t), clip = timeline.clips[i];
        var sourceTime = clip.in + t - clip.start;
        // Edited while a video loads: aim the wait at the playhead's clip now,
        // not the one it was started for.
        if (player.pendingMs >= 0) {
            player.retarget(i, sourceTime);
            return;
        }
        // Still playing the right stretch, e.g. after a split: no need to seek.
        if (playing() && backend.videos[clip.source].url.toString() === player.source.toString()
                && Math.abs(sourceTime - player.position / 1000) < 0.1) {
            player.clip = i;
            return;
        }
        editBar.playheadSec = t;
        player.show(i, sourceTime, playing());
    }

    Component {
        id: audioOutputComponent
        AudioOutput {
            // Follows the system's default output as it changes, between
            // headphones, speakers, monitor audio, etc. Created with the
            // output, so nothing watches devices before a video is open.
            property MediaDevices devices: MediaDevices {}
            device: devices.defaultAudioOutput
            muted: player.priming
        }
    }

    Timer {
        id: primeFallback
        interval: 250
        repeat: false
        onTriggered: player.finishPriming()
    }

    Timer {
        id: noticeTimer
        interval: 5000
        repeat: false
        onTriggered: win.noticeText = ""
    }

    component IconButton: Rectangle {
        id: iconButton
        implicitWidth: 44
        implicitHeight: 44
        radius: 22

        property string iconName: "play"
        property color iconColor: "white"
        property color buttonColor: "#2c2c2f"
        property string tipText: ""
        signal clicked()

        color: buttonColor
        opacity: enabled ? 1 : 0.45

        HoverHandler { id: iconHover }
        ToolTip.visible: iconHover.hovered && tipText !== ""
        ToolTip.text: tipText

        Canvas {
            id: iconCanvas
            anchors.centerIn: parent
            width: 24
            height: 24

            onPaint: {
                var ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                ctx.fillStyle = iconButton.iconColor;
                ctx.strokeStyle = iconButton.iconColor;
                ctx.lineWidth = 2.4;
                ctx.lineCap = "round";
                ctx.lineJoin = "round";

                if (iconButton.iconName === "pause") {
                    ctx.fillRect(7, 5, 4, 14);
                    ctx.fillRect(14, 5, 4, 14);
                } else if (iconButton.iconName === "play") {
                    ctx.beginPath();
                    ctx.moveTo(8, 5);
                    ctx.lineTo(8, 19);
                    ctx.lineTo(19, 12);
                    ctx.closePath();
                    ctx.fill();
                } else if (iconButton.iconName === "plus") {
                    ctx.beginPath();
                    ctx.moveTo(12, 5);
                    ctx.lineTo(12, 19);
                    ctx.moveTo(5, 12);
                    ctx.lineTo(19, 12);
                    ctx.stroke();
                } else if (iconButton.iconName === "crop") {
                    // Two crossing Ls: the corner brackets of a crop.
                    ctx.beginPath();
                    ctx.moveTo(8, 3);
                    ctx.lineTo(8, 16);
                    ctx.lineTo(21, 16);
                    ctx.moveTo(3, 8);
                    ctx.lineTo(16, 8);
                    ctx.lineTo(16, 21);
                    ctx.stroke();
                } else if (iconButton.iconName === "download") {
                    ctx.beginPath();
                    ctx.moveTo(12, 4);
                    ctx.lineTo(12, 14);
                    ctx.stroke();

                    ctx.beginPath();
                    ctx.moveTo(7, 10);
                    ctx.lineTo(12, 15);
                    ctx.lineTo(17, 10);
                    ctx.stroke();

                    ctx.beginPath();
                    ctx.moveTo(6, 20);
                    ctx.lineTo(18, 20);
                    ctx.stroke();
                }
            }

            Connections {
                target: iconButton
                function onIconNameChanged() { iconCanvas.requestPaint(); }
                function onIconColorChanged() { iconCanvas.requestPaint(); }
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: iconButton.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: iconButton.clicked()
        }
    }

    // The crop of the clip under the playhead, drawn over the whole frame it
    // is a part of: the margins outside it are dimmed, its corners and edges
    // drag it, and dragging inside it moves it. Edits go through the timeline,
    // so a drag is one undo step and lands in the same history as a trim.
    component CropOverlay: Item {
        id: cropOverlay
        // The whole frame, in this item's pixels, and the clip being cropped.
        property rect frame: Qt.rect(0, 0, 0, 0)
        property int clipIndex: -1
        // The kept part of the frame, as fractions of it.
        property var crop: ({ x: 0, y: 0, width: 1, height: 1 })

        // The kept rectangle, in this item's pixels.
        readonly property var kept: Qt.rect(frame.x + crop.x * frame.width,
                                           frame.y + crop.y * frame.height,
                                           crop.width * frame.width,
                                           crop.height * frame.height)

        // What a point grabs: the edges it moves, or the whole crop, or
        // nothing. Handles are caught from either side of their edge.
        function grabAt(x, y) {
            const r = kept, near = 18;
            if (x < r.x - near || x > r.x + r.width + near
                    || y < r.y - near || y > r.y + r.height + near)
                return null;
            const left = Math.abs(x - r.x) <= near;
            const right = Math.abs(x - r.x - r.width) <= near;
            const top = Math.abs(y - r.y) <= near;
            const bottom = Math.abs(y - r.y - r.height) <= near;
            const inside = !left && !right && !top && !bottom
                && x > r.x && x < r.x + r.width && y > r.y && y < r.y + r.height;
            if (!inside && !left && !right && !top && !bottom)
                return null;
            return { left: left, right: right, top: top, bottom: bottom, inside: inside };
        }
        function cursorFor(grab) {
            if (!grab)
                return Qt.ArrowCursor;
            if (grab.inside)
                return Qt.DragMoveCursor;
            if ((grab.left && grab.top) || (grab.right && grab.bottom))
                return Qt.SizeFDiagCursor;
            if ((grab.right && grab.top) || (grab.left && grab.bottom))
                return Qt.SizeBDiagCursor;
            return grab.top || grab.bottom ? Qt.SizeVerCursor : Qt.SizeHorCursor;
        }

        // What the press grabbed, and what the crop was then: a drag moves
        // those edges from where it started, not from each report.
        property var grab: null
        property var startCrop: ({ x: 0, y: 0, width: 1, height: 1 })
        property real pressX: 0
        property real pressY: 0

        function dragTo(x, y) {
            if (!grab || clipIndex < 0 || frame.width <= 0 || frame.height <= 0)
                return;
            const dx = (x - pressX) / frame.width;
            const dy = (y - pressY) / frame.height;
            var next = { x: startCrop.x, y: startCrop.y,
                         width: startCrop.width, height: startCrop.height };
            if (grab.inside) {
                next.x += dx;
                next.y += dy;
            } else {
                if (grab.left) {
                    next.x += dx;
                    next.width -= dx;
                } else if (grab.right) {
                    next.width += dx;
                }
                if (grab.top) {
                    next.y += dy;
                    next.height -= dy;
                } else if (grab.bottom) {
                    next.height += dy;
                }
            }
            // The timeline keeps it inside the frame, and above the minimum.
            timeline.setCrop(clipIndex, next.x, next.y, next.width, next.height);
        }
        function finish() {
            if (!grab)
                return;
            grab = null;
            win.cropping = false;
            timeline.endGesture();
        }

        // Dimmed margins, so what stays is obvious.
        Rectangle {
            x: 0; y: 0
            width: cropOverlay.width; height: Math.max(0, cropOverlay.kept.y)
            color: "black"; opacity: 0.6
        }
        Rectangle {
            x: 0; y: cropOverlay.kept.y + cropOverlay.kept.height
            width: cropOverlay.width
            height: Math.max(0, cropOverlay.height - cropOverlay.kept.y - cropOverlay.kept.height)
            color: "black"; opacity: 0.6
        }
        Rectangle {
            x: 0; y: cropOverlay.kept.y
            width: Math.max(0, cropOverlay.kept.x); height: cropOverlay.kept.height
            color: "black"; opacity: 0.6
        }
        Rectangle {
            x: cropOverlay.kept.x + cropOverlay.kept.width; y: cropOverlay.kept.y
            width: Math.max(0, cropOverlay.width - cropOverlay.kept.x - cropOverlay.kept.width)
            height: cropOverlay.kept.height
            color: "black"; opacity: 0.6
        }

        Rectangle {
            x: cropOverlay.kept.x; y: cropOverlay.kept.y
            width: cropOverlay.kept.width; height: cropOverlay.kept.height
            color: "transparent"
            border.color: win.accent
            border.width: 2
        }

        // A grip on each corner and each edge, where handleAt() finds them:
        // round on the corners, a bar along the edge it moves.
        Repeater {
            model: [
                { across: 0, down: 0 }, { across: 1, down: 0 },
                { across: 1, down: 1 }, { across: 0, down: 1 },
                { across: 0, down: 0.5 }, { across: 1, down: 0.5 },
                { across: 0.5, down: 0 }, { across: 0.5, down: 1 }
            ]
            Rectangle {
                required property var modelData
                readonly property bool atCorner: modelData.across !== 0.5
                    && modelData.down !== 0.5
                // A left or right edge handle stands up; a top or bottom one lies flat.
                readonly property bool upright: modelData.down === 0.5
                width: atCorner ? 12 : upright ? 6 : 18
                height: atCorner ? 12 : upright ? 18 : 6
                x: cropOverlay.kept.x + modelData.across * cropOverlay.kept.width - width / 2
                y: cropOverlay.kept.y + modelData.down * cropOverlay.kept.height - height / 2
                radius: Math.min(width, height) / 2
                color: win.accent
                border.color: "#0e0e10"
                border.width: 1
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            property var hovered: null
            cursorShape: cropOverlay.cursorFor(cropOverlay.grab ? cropOverlay.grab : hovered)
            onPositionChanged: mouse => {
                if (cropOverlay.grab) {
                    cropOverlay.dragTo(mouse.x, mouse.y);
                    return;
                }
                hovered = cropOverlay.grabAt(mouse.x, mouse.y);
            }
            onPressed: mouse => {
                cropOverlay.grab = cropOverlay.grabAt(mouse.x, mouse.y);
                if (!cropOverlay.grab)
                    return;
                cropOverlay.startCrop = cropOverlay.crop;
                cropOverlay.pressX = mouse.x;
                cropOverlay.pressY = mouse.y;
                win.cropping = true;
                timeline.beginGesture();
            }
            onReleased: cropOverlay.finish()
            onCanceled: cropOverlay.finish()
            onExited: hovered = null
        }
    }

    ColumnLayout {
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true
        anchors.fill: parent
        anchors.margins: win.hasVideo ? 16 : 0
        spacing: 14

        // --- video preview ---
        Rectangle {
            id: stage
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: win.hasVideo ? theme.radius : 0
            color: "black"
            clip: true

            // The clip under the playhead: the frame the preview shows, and
            // the one crop mode crops. Reading the list makes edits retarget it.
            readonly property int clipIndex: {
                var count = timeline.clips.length;
                if (!win.hasVideo || timeline.duration <= 0 || count === 0)
                    return -1;
                return Math.min(timeline.clipAt(editBar.playheadSec), count - 1);
            }
            readonly property var currentClip: clipIndex >= 0 ? timeline.clips[clipIndex] : null
            readonly property var video: currentClip !== null && currentClip.source < backend.videos.length
                ? backend.videos[currentClip.source] : null
            // The part of that clip's frame kept, as fractions of it.
            readonly property real cropX: currentClip !== null ? currentClip.cropX : 0
            readonly property real cropY: currentClip !== null ? currentClip.cropY : 0
            readonly property real cropWidth: currentClip !== null && currentClip.cropW > 0 ? currentClip.cropW : 1
            readonly property real cropHeight: currentClip !== null && currentClip.cropH > 0 ? currentClip.cropH : 1
            readonly property real frameAspect: video !== null && video.width > 0 && video.height > 0
                ? video.width / video.height : 16 / 9
            // Outside crop mode the preview shows the cropped frame, fitted and
            // letterboxed; in it, the whole frame, so the handles reach every edge.
            readonly property real shownAspect: win.cropMode ? frameAspect
                : frameAspect * cropWidth / cropHeight
            readonly property real shownWidth: {
                if (!(shownAspect > 0) || stage.width <= 0 || stage.height <= 0)
                    return 0;
                return Math.min(stage.width, stage.height * shownAspect);
            }
            readonly property real shownHeight: shownAspect > 0 ? shownWidth / shownAspect : 0
            // The whole frame around it: as wide as the crop makes it, and
            // shifted so the kept part lands where the preview shows it.
            readonly property real frameWidth: win.cropMode ? shownWidth : shownWidth / cropWidth
            readonly property real frameHeight: win.cropMode ? shownHeight : shownHeight / cropHeight
            readonly property real frameX: (stage.width - shownWidth) / 2
                - (win.cropMode ? 0 : cropX * frameWidth)
            readonly property real frameY: (stage.height - shownHeight) / 2
                - (win.cropMode ? 0 : cropY * frameHeight)

            VideoOutput {
                id: videoOut
                objectName: "videoOutput"
                // The player fits a frame of the sink's shape inside this
                // geometry, so the geometry takes the whole frame's shape.
                x: stage.frameX
                y: stage.frameY
                width: stage.frameWidth
                height: stage.frameHeight
            }
            Connections {
                target: videoOut.videoSink
                enabled: player.priming
                function onVideoFrameChanged(frame) {
                    player.finishPriming();
                }
            }

            // Only the empty state opens on a preview click: with a video
            // loaded, a stray click must not reach the file picker at all.
            MouseArea {
                anchors.fill: parent
                enabled: !win.hasVideo
                cursorShape: Qt.PointingHandCursor
                onClicked: openVideo()
            }

            // What the crop keeps, over the frame it's part of.
            CropOverlay {
                objectName: "cropOverlay"
                anchors.fill: parent
                visible: win.cropMode && stage.currentClip !== null
                frame: Qt.rect(stage.frameX, stage.frameY, stage.frameWidth, stage.frameHeight)
                clipIndex: stage.clipIndex
                crop: ({ x: stage.cropX, y: stage.cropY, width: stage.cropWidth, height: stage.cropHeight })
            }

            // Crop mode's own controls, over it: what it is, and the way out.
            Rectangle {
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.topMargin: 12
                visible: win.cropMode
                width: cropBar.width + 28
                height: cropBar.height + 16
                radius: theme.radius
                color: "#e61c1c1e"
                border.color: "#3a3a3e"
                border.width: 1

                Row {
                    id: cropBar
                    anchors.centerIn: parent
                    spacing: 10

                    Label {
                        text: qsTr("Crop")
                        color: "white"
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    Button {
                        objectName: "cropReset"
                        text: qsTr("Reset")
                        flat: true
                        focusPolicy: Qt.NoFocus
                        enabled: stage.cropX > 0 || stage.cropY > 0
                            || stage.cropWidth < 1 || stage.cropHeight < 1
                        Material.roundedScale: theme.radius
                        onClicked: win.resetCrop()
                    }
                    Button {
                        objectName: "cropDone"
                        text: qsTr("Done")
                        highlighted: true
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        onClicked: win.cropMode = false
                    }
                }
            }

            Button {
                id: openVideoButton
                anchors.centerIn: parent
                visible: !win.hasVideo
                text: qsTr("Open a video")
                highlighted: true
                // Material.roundedScale isn't inherited, so the control sets it itself.
                Material.roundedScale: theme.radius
                focusPolicy: Qt.NoFocus
                font.pixelSize: 18
                Material.foreground: win.accentForeground
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
                contentItem: Label {
                    text: openVideoButton.text
                    font: openVideoButton.font
                    color: win.accentForeground
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                onClicked: openVideo()
            }

            // With no video open there's no status line, so a file that
            // won't open says why here.
            Label {
                anchors.top: openVideoButton.bottom
                anchors.topMargin: 16
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, parent.width - 32)
                visible: !win.hasVideo && win.noticeText !== ""
                textFormat: Text.PlainText
                text: win.noticeText
                color: win.accent
                font.pixelSize: 13
                font.family: "monospace"
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }
        }

        // --- timeline ---
        RowLayout {
            visible: win.hasVideo
            Layout.fillWidth: true
            spacing: 10

            IconButton {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                iconName: win.playing() ? "pause" : "play"
                tipText: win.playing() ? qsTr("Pause") : qsTr("Play")
                enabled: timeline.duration > 0
                onClicked: togglePlay()
            }

            EditBar {
                id: editBar
                objectName: "editBar"
                Layout.fillWidth: true
                // Frozen while a probe is in flight: it is about to replace
                // or extend the timeline the bar is showing.
                enabled: !backend.probing
                accent: win.accent
                accentForeground: win.accentForeground
                onScrub: (seconds) => {
                    player.pause();
                    seekTo(seconds);
                }
                onScrubClip: (index, sourceTime) => {
                    player.pause();
                    player.show(index, sourceTime, false);
                }
            }

            IconButton {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                iconName: "plus"
                tipText: qsTr("Add a video")
                enabled: timeline.duration > 0 && !backend.busy
                onClicked: addVideo()
            }

            IconButton {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                iconName: "crop"
                tipText: qsTr("Crop")
                // Lit while crop mode is on, so the button says where you are.
                buttonColor: win.cropMode ? win.accent : "#2c2c2f"
                iconColor: win.cropMode ? win.accentForeground : "white"
                enabled: timeline.duration > 0 && !backend.busy
                onClicked: win.toggleCrop()
            }

            IconButton {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                iconName: "download"
                tipText: qsTr("Export")
                enabled: timeline.duration > 0 && !backend.busy
                onClicked: exportVideo()
            }
        }

        // --- status line ---
        Item {
            visible: win.hasVideo
            Layout.fillWidth: true
            Layout.preferredHeight: 26

            Label {
                anchors.centerIn: parent
                width: parent.width
                visible: win.statusText !== ""
                // ffprobe's and ffmpeg's errors are shown as they are.
                textFormat: Text.PlainText
                text: win.statusText
                color: win.noticeText !== "" ? win.accent : "#b8b8bc"
                font.pixelSize: 13
                font.family: "monospace"
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideMiddle
            }

            Label {
                anchors.centerIn: parent
                visible: win.statusText === "" && timeline.duration > 0 && !editBar.trimming
                textFormat: Text.StyledText
                text: Format.fmt(editBar.playheadSec) + " (" + Format.fmt(win.timeline.duration) + ")"
                    + (editBar.zoomed ? " · <font color=\"" + win.accent + "\">" + qsTr("zoomed") + "</font>" : "")
                color: "#d6d6da"
                font.pixelSize: 13
                font.family: "monospace"
            }
        }
    }

    DropArea {
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true
        id: videoDropArea
        objectName: "videoDropArea"
        anchors.fill: parent
        z: 5
        enabled: !win.overlayOpen && !backend.busy
        // Only local files: "file:-report" or "file:http://..." would reach
        // ffprobe as an option or an address, and "file:////host/..." is a
        // network share.
        onEntered: (drag) => {
            drag.accepted = drag.hasUrls && drag.urls.length > 0
                && drag.urls.every((url) => /^file:\/\/\/(?!\/)/.test(url.toString()));
        }
        onDropped: (drop) => {
            player.pause();
            player.pendingPlay = false;
            if (win.dropVideos(drop.urls))
                drop.accept(Qt.CopyAction);
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 8
            visible: videoDropArea.containsDrag
            color: "#cc0e0e10"
            border.color: win.accent
            border.width: 2
            radius: theme.radius
            Label {
                anchors.centerIn: parent
                text: win.hasVideo ? qsTr("Drop to add to the edit") : qsTr("Drop a video to open it")
                font.pixelSize: 20
                color: win.accent
            }
        }
    }

    // --- subtle help toggle in the corner ---
    Rectangle {
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 10
        width: 24
        height: 24
        radius: 12
        color: helpHover.hovered ? "#2c2c2f" : "transparent"

        Text {
            anchors.centerIn: parent
            text: "?"
            color: helpHover.hovered ? "white" : "#7a7a80"
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }
        HoverHandler {
            id: helpHover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: win.helpVisible = !win.helpVisible
        }
    }

    // --- hotkey overlay ---
    Rectangle {
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true
        visible: win.helpVisible
        anchors.fill: parent
        color: "#cc000000"

        MouseArea {
            anchors.fill: parent
            onClicked: win.helpVisible = false
        }

        DialogPanel {
            anchors.centerIn: parent
            width: helpColumn.width + 56
            height: helpColumn.height + 48

            Column {
                id: helpColumn
                anchors.centerIn: parent
                spacing: 10

                Label {
                    text: qsTr("Keyboard shortcuts")
                    color: "white"
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    bottomPadding: 8
                }

                Repeater {
                    model: [
                        { keys: "Space", action: qsTr("Play / pause") },
                        { keys: "0–9", action: qsTr("Jump to 0%–90% of the edit") },
                        { keys: "← / →", action: qsTr("Move playhead 1s") },
                        { keys: "Shift ← / →", action: qsTr("Move playhead 5s") },
                        { keys: "Alt ← / →", action: qsTr("One frame; hold to move 0.2s") },
                        { keys: "[ / ]", action: qsTr("Previous / next clip edge") },
                        { keys: "S", action: qsTr("Split the clip at the playhead") },
                        { keys: "X", action: qsTr("Remove the clip") },
                        { keys: "C", action: qsTr("Crop the clip (Esc to finish)") },
                        { keys: "Alt [ / ]", action: qsTr("Move the clip earlier / later") },
                        { keys: "Ctrl Space", action: qsTr("Clip start to playhead") },
                        { keys: "Ctrl Shift Space", action: qsTr("Clip end to playhead") },
                        { keys: "Ctrl Z", action: qsTr("Undo (Ctrl Shift Z redo)") },
                        { keys: "Z", action: qsTr("Zoom to the clip") },
                        { keys: "F", action: qsTr("Save the playhead frame as a PNG") },
                        { keys: "Ctrl O", action: qsTr("Open a video") },
                        { keys: "Ctrl Shift O", action: qsTr("Add a video after this clip") },
                        { keys: "Ctrl S", action: qsTr("Export") },
                        { keys: "Q", action: qsTr("Quit") },
                        { keys: "?", action: qsTr("Show these shortcuts") }
                    ]
                    delegate: Row {
                        spacing: 18
                        Label {
                            width: 110
                            horizontalAlignment: Text.AlignRight
                            text: modelData.keys
                            color: win.accent
                            font.pixelSize: 13
                            font.family: "monospace"
                        }
                        Label {
                            text: modelData.action
                            color: "#d6d6da"
                            font.pixelSize: 13
                        }
                    }
                }
            }
        }
    }

    // --- open confirmation (replacing an unexported edit) ---
    ConfirmDialog {
        visible: win.openConfirmVisible
        title: qsTr("Unexported edit")
        message: qsTr("Opening another video will discard this edit. Open it anyway?")
        buttons: [
            { text: qsTr("Keep editing"), mnemonic: "K" },
            { text: qsTr("Open video"), mnemonic: "O", primary: true }
        ]
        onDismissed: win.openConfirmVisible = false
        onChosen: (index) => {
            win.openConfirmVisible = false;
            if (index === 1)
                backend.openVideoDialog();
        }
    }

    // --- quit confirmation ---
    ConfirmDialog {
        visible: win.quitConfirmVisible
        title: backend.exporting ? qsTr("Exporting") : qsTr("Unexported edit")
        message: backend.exporting ? qsTr("The export is still running, and quitting stops it. Quit anyway?")
                                   : qsTr("Your edit hasn't been exported. Quit anyway?")
        // Already exporting: there's nothing to start, so no Export.
        buttons: [
            { text: qsTr("Cancel"), mnemonic: "C" },
            { text: qsTr("Quit"), mnemonic: "Q" }
        ].concat(backend.exporting ? [] : [{ text: qsTr("Export"), mnemonic: "E", primary: true }])
        initialFocus: backend.exporting ? 0 : 2
        onDismissed: win.quitConfirmVisible = false
        onChosen: (index) => {
            win.quitConfirmVisible = false;
            if (index === 1)
                forceQuit();
            else if (index === 2)
                exportVideo();
        }
    }

    Connections {
        target: backend
        function onFrameStepped(from, to) {
            if (win.editing && !win.playing() && Math.abs(editBar.playheadSec - from) < 0.000001)
                win.seekTo(to);
        }
        function onInfoChanged() {
            win.noticeText = "";
            win.cropMode = false;
            noticeTimer.stop();
            // Drop any prime or load still pending for the last video.
            primeFallback.stop();
            player.priming = false;
            player.wasPlaying = false;
            player.lateEofResumeMs = -1;
            player.pendingMs = -1;
            // Load afresh, even the same path: it may be a new file now.
            player.source = "";
            editBar.zoomed = false;
            editBar.playheadSec = 0;
            if (win.hasVideo)
                player.show(0, 0, false);
        }
        function onExportDone(path) {
            win.showNotice(qsTr("Saved %1").arg(path));
        }
        function onExportFailed(message) {
            win.showNotice(qsTr("Export failed: %1").arg(message));
        }
        function onFrameSaved(path) {
            win.showNotice(qsTr("Saved %1").arg(path));
        }
        function onFrameFailed(message) {
            win.showNotice(qsTr("Could not save the frame: %1").arg(message));
        }
        function onFrameStepFailed(message) {
            win.showNotice(qsTr("Could not step to the frame: %1").arg(message));
        }
        function onLoadError(message) {
            win.showNotice(qsTr("Cannot open video: %1").arg(message));
        }
        function onExportReopenFailed() {
            win.showNotice(qsTr("Saved, but couldn't reopen it, so the clips no longer match the file."));
        }
        function onSkippedVideos(count) {
            win.showNotice(qsTr("Skipped %n files that won't open.", "", count));
        }
    }
}
