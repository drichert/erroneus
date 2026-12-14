// Erroneus: non-destructive per-track sample manager.
// Start erroneus-v0.scd first, then evaluate this file in SuperCollider IDE.
// Requires no quarks. SoundFile/Buffer decoding supports WAV and AIFF.
//
// Each loaded sample is drawn as a waveform with detected onsets as vertical
// lines. The spans between lines are regions: click selects one, ctrl-click
// toggles, shift-click extends a range. The sensitivity slider re-runs onset
// picking. Analysis lives in erroneus-waveform.scd, loaded automatically.
//
// Loading reads the complete mono/stereo file into the track. An unloaded track
// is silent. The file buffers are freed only after the Synth switches.

(
// Load the analysis module from the same folder if it isn't loaded yet.
if(~erroneusWaveformSync.isNil and: { thisProcess.nowExecutingPath.notNil }, {
    thisProcess.interpreter.executeFile(
        thisProcess.nowExecutingPath.dirname +/+ "erroneus-waveform.scd"
    );
});

// The step sequence follows each track's region selection.
if(~erroneusSeqNew.isNil and: { thisProcess.nowExecutingPath.notNil }, {
    thisProcess.interpreter.executeFile(
        thisProcess.nowExecutingPath.dirname +/+ "erroneus-sequence.scd"
    );
});
// Every selection change lands here: the sequencer steps follow the selected
// regions, and so does direct playback (Free/Sync/Retrigger).
~erroneusSeqFollow = { |track|
    if(~erroneusSeqSyncTrack.notNil, { ~erroneusSeqSyncTrack.value(track); });
    if(~erroneusRegionPush.notNil, { ~erroneusRegionPush.value(track); });
};

~erroneusWaveformColors = (
    background: Color.new255(24, 26, 30),
    wave: Color.new255(110, 190, 230),
    onset: Color.new255(240, 170, 60),
    moved: Color.new255(230, 90, 160),
    selected: Color.new255(240, 170, 60, 70),
    playhead: Color.new255(255, 255, 255),
    grainhead: Color.new255(120, 230, 150),
    text: Color.new255(170, 175, 185)
);

~erroneusWaveformSummary = { |entry|
    var spans, seconds, rate;
    if(entry.isNil or: { entry[\status] != \ready }, { "" }, {
        rate = entry[\sampleRate];
        spans = entry[\selected].collect({ |i| ~erroneusWaveformRegion.value(entry, i) });
        seconds = spans.sum({ |span| span[1] - span[0] }) / rate;
        (entry[\onsets].size.asString ++ " onsets"
            ++ if((entry[\added].size + entry[\removed].size) > 0, {
                " (+" ++ entry[\added].size ++ "/-" ++ entry[\removed].size ++ " manual)"
            }, { "" })
            ++ if(entry[\moves].size > 0, { ", " ++ entry[\moves].size ++ " moved" }, { "" }) ++ ", "
            ++ entry[\selected].size.asString ++ " of "
            ++ ~erroneusWaveformRegionCount.value(entry).asString
            ++ " regions selected (" ++ seconds.round(0.01).asString ++ " s)   view "
            ++ (entry[\viewStart] / rate).round(0.01).asString ++ "-"
            ++ ((entry[\viewStart] + entry[\viewFrames]) / rate).round(0.01).asString ++ " s")
    })
};

// Screen x <-> frame, for the current zoom.
~erroneusWaveformFrameAt = { |entry, view, x|
    entry[\viewStart] + ((x / view.bounds.width) * entry[\viewFrames])
};

~erroneusWaveformDraw = { |track, view|
    var entry, w, h, mid, colors, b, frames, vs, vf, cols, ph, x, label;
    colors = ~erroneusWaveformColors;
    w = view.bounds.width;
    h = view.bounds.height;
    mid = h / 2;
    entry = if(~erroneusWaveforms.notNil, { ~erroneusWaveforms[track] }, { nil });
    Pen.color = colors[\background];
    Pen.fillRect(Rect(0, 0, w, h));
    if(entry.isNil or: { entry[\status] != \ready }, {
        Pen.color = colors[\text];
        Pen.stringAtPoint(
            case
            { entry.isNil } { "No sample loaded" }
            { entry[\status] == \failed } { "Could not read waveform" }
            { "Analyzing..." },
            Point(8, 6)
        );
    }, {
        frames = entry[\frames];
        vs = entry[\viewStart];
        vf = entry[\viewFrames];
        b = ~erroneusWaveformBoundaries.value(entry);
        // Selected regions first, so the waveform and lines draw over them.
        Pen.color = colors[\selected];
        entry[\selected].do({ |i|
            var x0, x1;
            x0 = ((b[i] - vs) / vf) * w;
            x1 = ((b[i + 1] - vs) / vf) * w;
            if((x1 > 0) and: { x0 < w }, {
                x0 = x0.max(0);
                x1 = x1.min(w);
                Pen.fillRect(Rect(x0, 0, (x1 - x0).max(1), h));
            });
        });
        Pen.color = colors[\wave];
        cols = ~erroneusWaveformColumns.value(entry, w.asInteger);
        cols.do({ |col, x|
            // Always draw at least a 1 px line so silence shows a center line.
            Pen.line(
                Point(x + 0.5, mid - (col[1].clip(-1, 1) * mid * 0.95) - 0.5),
                Point(x + 0.5, mid - (col[0].clip(-1, 1) * mid * 0.95) + 0.5)
            );
        });
        Pen.stroke;
        Pen.color = colors[\onset];
        entry[\onsets].do({ |frame|
            var x;
            x = (((frame - vs) / vf) * w).round + 0.5;
            if((x >= 0) and: { x <= w }, { Pen.line(Point(x, 0), Point(x, h)); });
        });
        Pen.stroke;
        // Dragged detected markers: pink, with a tick back to the transient.
        Pen.color = colors[\moved];
        entry[\moves].do({ |m|
            var x, x0;
            x = (((m[1] - vs) / vf) * w).round + 0.5;
            x0 = (((m[0] - vs) / vf) * w).round + 0.5;
            if((x >= 0) and: { x <= w }, { Pen.line(Point(x, 0), Point(x, h)); });
            if((x0 >= 0) and: { x0 <= w }, { Pen.line(Point(x0, h - 8), Point(x0, h)); });
        });
        Pen.stroke;
        // Live read positions: white = direct playback, green = grain read position.
        // Reports older than 0.3 s (engine stopped, sample replaced) are ignored.
        ph = ~erroneusPlayheadValues.notNil.if({ ~erroneusPlayheadValues[track] }, { nil });
        if(ph.notNil and: { (SystemClock.seconds - ph[7]) < 0.3 }, {
            var mix = ph[3], held = ph[4] < 0.5;
            if(mix < 1, {
                Pen.color = colors[\playhead].copy.alpha_(if(held, 0.35, 1));
                Pen.width = 2;
                x = ((ph[0] - vs) / vf) * w;
                if((x >= 0) and: { x <= w }, { Pen.line(Point(x, 0), Point(x, h)); });
                Pen.stroke;
            });
            if(mix > 0, {
                Pen.color = colors[\grainhead];
                Pen.width = 2;
                x = ((ph[1] - vs) / vf) * w;
                if((x >= 0) and: { x <= w }, { Pen.line(Point(x, 0), Point(x, h)); });
                Pen.stroke;
            });
            Pen.width = 1;
            label = "direct" ++ if(mix >= 1, { " (off)" }, { if(held, { " (held)" }, { "" }) })
                ++ "  |  grain read" ++ if(mix <= 0, { " (off)" }, { "" });
        }, { label = "no live position" });
        Pen.color = colors[\text];
        Pen.font = Font.default.copy.size_(10);
        Pen.stringAtPoint(label, Point(w - 190, 3));
        Pen.color = colors[\text];
        Pen.font = Font.default.copy.size_(10);
        Pen.stringAtPoint(~erroneusWaveformSummary.value(entry), Point(6, 3));
    });
};

~erroneusWaveformReady = { |track|
    var entry;
    entry = if(~erroneusWaveforms.notNil, { ~erroneusWaveforms[track] }, { nil });
    if(entry.notNil and: { entry[\status] == \ready }, { entry }, { nil })
};

// Marker edit mode (per track): click empty space adds a marker and lets you
// drag it, dragging a marker moves it, ctrl-click on a marker removes it.
~erroneusWaveformEditing = Array.fill(4, false);
~erroneusWaveformMarkerGrabPixels = 5;
~erroneusWaveformMarkerDrag = nil;

~erroneusWaveformMarkerChanged = { |track|
    if(~erroneusApplySnap.notNil, { ~erroneusApplySnap.value(track); });
    ~erroneusSeqFollow.value(track);
    ~erroneusWaveformRefresh.value(track);
};

~erroneusWaveformEditDown = { |track, view, x, mods, entry|
    var frame, near, ctrl, grab;
    frame = ~erroneusWaveformFrameAt.value(entry, view, x).clip(1, entry[\frames] - 2);
    grab = ~erroneusWaveformMarkerGrabPixels * entry[\viewFrames] / view.bounds.width;
    near = ~erroneusWaveformNearestMarker.value(entry, frame, grab);
    ctrl = ((mods & QKeyModifiers.control) != 0) or: { mods.isCtrl or: { mods.isCmd } };
    case
    { near.notNil and: { (mods & QKeyModifiers.shift) != 0 or: { mods.isShift } } } {
        // Shift-click a dragged marker: resync it to its transient.
        ~erroneusWaveformResync.value(entry, near);
        ~erroneusWaveformMarkerChanged.value(track);
    }
    { near.notNil and: { ctrl } } {
        ~erroneusWaveformRemoveMarker.value(entry, near);
        ~erroneusWaveformMarkerChanged.value(track);
    }
    { near.notNil } { ~erroneusWaveformMarkerDrag = [track, near]; }
    { ~erroneusWaveformMarkerDrag = [track, ~erroneusWaveformAddMarker.value(entry, frame)];
        ~erroneusWaveformMarkerChanged.value(track); };
};

~erroneusWaveformEditMove = { |track, view, x|
    var entry, drag, moved;
    drag = ~erroneusWaveformMarkerDrag;
    entry = ~erroneusWaveformReady.value(track);
    if(drag.notNil and: { drag[0] == track } and: { entry.notNil }, {
        moved = ~erroneusWaveformMoveMarker.value(
            entry, drag[1], ~erroneusWaveformFrameAt.value(entry, view, x)
        );
        if(moved != drag[1], {
            ~erroneusWaveformMarkerDrag = [track, moved];
            ~erroneusWaveformMarkerChanged.value(track);
        });
    });
};

~erroneusWaveformMouse = { |track, view, x, mods|
    var entry, frame, index, mode;
    entry = ~erroneusWaveformReady.value(track);
    if(entry.notNil and: { ~erroneusWaveformEditing[track] }, {
        ~erroneusWaveformEditDown.value(track, view, x, mods, entry);
    }, {
    if(entry.notNil, {
        frame = ~erroneusWaveformFrameAt.value(entry, view, x).clip(0, entry[\frames] - 1);
        index = ~erroneusWaveformRegionAt.value(entry, frame);
        // Qt mouse events carry Qt's modifier bits, which Integer.isCtrl
        // (legacy Cocoa bits) does not recognize. Accept either encoding.
        mode = case
            { (mods & QKeyModifiers.control) != 0 or: { mods.isCtrl or: { mods.isCmd } } } { \toggle }
            { (mods & QKeyModifiers.shift) != 0 or: { mods.isShift } } { \extend }
            { \replace };
        ~erroneusWaveformSelect.value(entry, index, mode);
        ~erroneusSeqFollow.value(track);
        ~erroneusWaveformRefresh.value(track);
    });
    });
};

// Wheel zooms around the cursor; shift-wheel or horizontal wheel pans.
~erroneusWaveformWheel = { |track, view, x, mods, xDelta, yDelta|
    var entry, shift;
    entry = ~erroneusWaveformReady.value(track);
    if(entry.notNil, {
        shift = ((mods & QKeyModifiers.shift) != 0) or: { mods.isShift };
        if(shift or: { xDelta != 0 }, {
            ~erroneusWaveformPan.value(
                entry,
                (if(xDelta != 0, { xDelta }, { yDelta }).sign.neg) * entry[\viewFrames] * 0.1
            );
        }, {
            if(yDelta != 0, {
                ~erroneusWaveformZoom.value(
                    entry,
                    if(yDelta > 0, { 1.25 }, { 0.8 }),
                    ~erroneusWaveformFrameAt.value(entry, view, x)
                );
            });
        });
        ~erroneusWaveformRefresh.value(track);
    });
};

// Right-button (or alt-left) drag pans.
~erroneusWaveformDragStart = { |track, x|
    var entry;
    entry = ~erroneusWaveformReady.value(track);
    if(entry.notNil, { ~erroneusWaveformDrag = [track, x, entry[\viewStart]]; });
};

~erroneusWaveformDragMove = { |track, view, x|
    var entry, drag;
    drag = ~erroneusWaveformDrag;
    entry = ~erroneusWaveformReady.value(track);
    if(drag.notNil and: { drag[0] == track } and: { entry.notNil }, {
        entry[\viewStart] = drag[2] - ((x - drag[1]) / view.bounds.width * entry[\viewFrames]);
        ~erroneusWaveformViewClamp.value(entry);
        ~erroneusWaveformRefresh.value(track);
    });
};

~erroneusWaveformRefresh = { |track|
    var entry;
    if(~erroneusWaveformViews.notNil, {
        ~erroneusWaveformViews[track].refresh;
        ~erroneusWaveformSliders[track].enabled_(
            ~erroneusWaveforms[track].notNil and: { ~erroneusWaveforms[track][\status] == \ready }
        );
        if(~erroneusWaveforms[track].notNil, {
            ~erroneusWaveformSliders[track].value_(~erroneusWaveforms[track][\sensitivity]);
        });
        // lo_/hi_ set the handle without firing the action.
        entry = ~erroneusWaveformReady.value(track);
        ~erroneusWaveformScrolls[track].enabled_(entry.notNil);
        if(entry.notNil, {
            ~erroneusWaveformScrolls[track].lo_(entry[\viewStart] / entry[\frames]);
            ~erroneusWaveformScrolls[track].hi_((entry[\viewStart] + entry[\viewFrames]) / entry[\frames]);
        }, {
            ~erroneusWaveformScrolls[track].lo_(0);
            ~erroneusWaveformScrolls[track].hi_(1);
        });
    });
};

~erroneusSampleRefresh = {
    if(~erroneusWaveformSync.notNil and: { ~erroneusWaveformViews.notNil }, {
        ~erroneusWaveformSync.value;
        4.do({ |t| ~erroneusWaveformRefresh.value(t); });
    });
    if(~erroneusSampleLabels.notNil, {
        ~erroneusSampleLabels.do({ |label, index|
            var status;
            status = if(~erroneusSampleStatus.notNil, {
                ~erroneusSampleStatus[index]
            }, { "Start the audio engine" });
            label.string_(status);
            if(~erroneusPlaybackModes.notNil and: { ~erroneusSamplePlaybackMenus.notNil }, {
                ~erroneusSamplePlaybackMenus[index].value_(~erroneusPlaybackModes[index]);
                ~erroneusSampleBeatMenus[index].value_(~erroneusLoopBeats.indexOf(~erroneusPlaybackBeats[index]));
            });
            if(~erroneusDirectRates.notNil and: { ~erroneusSampleRateBoxes.notNil }, {
                ~erroneusSampleRateBoxes[index].value_(~erroneusDirectRates[index]);
                ~erroneusSampleFadeBoxes[index].value_(~erroneusEdgeFades[index]);
            });
        });
    });
};

~erroneusOpenSampleGUI = {
    var window, heading, note, labels, makeRow, normalizeLoads;
    if(~erroneusWaveformSync.isNil, {
        "Could not find erroneus-waveform.scd next to this file; save the document and evaluate it, or evaluate erroneus-waveform.scd first.".warn;
    }, {
    if(~erroneusTracks.isNil or: { ~erroneusTracks.size != 4 }, {
        "Start erroneus-v0.scd and wait for all four tracks.".warn;
    }, {
        if(~erroneusSampleWindow.notNil, {
            ~erroneusSampleWindow.front;
        }, {
            window = Window(
                "Erroneus | Samples",
                Rect(20, 20, 960, 704)
            );
            ~erroneusSampleWindow = window;
            heading = StaticText(window, Rect(18, 12, 600, 27));
            heading.string_("ERRONEUS  |  SAMPLES");
            heading.font_(Font.default.boldVariant);

            normalizeLoads = Button(window, Rect(700, 12, 245, 27))
                .states_([["Peak-normalize future loads"], ["Load at original level"]]);

            labels = Array.newClear(4);
            ~erroneusSamplePlaybackMenus = Array.newClear(4);
            ~erroneusSampleBeatMenus = Array.newClear(4);
            ~erroneusSampleRateBoxes = Array.newClear(4);
            ~erroneusSampleFadeBoxes = Array.newClear(4);
            ~erroneusWaveformViews = Array.newClear(4);
            ~erroneusWaveformSliders = Array.newClear(4);
            ~erroneusWaveformScrolls = Array.newClear(4);
            makeRow = { |index|
                var y, trackLabel, loadButton, sampleButton;
                var unloadButton, statusLabel, playbackMenu, beatMenu;

                y = 54 + (index * 140);
                trackLabel = StaticText(window, Rect(18, y, 70, 24));
                trackLabel.string_("Track " ++ (index + 1));

                loadButton = Button(window, Rect(92, y, 100, 28));
                loadButton.states_([["Load file..."]]);
                loadButton.action_({
                    Dialog.openPanel({ |selectedPath|
                        ~erroneusLoadSample.value(index, selectedPath, normalizeLoads.value == 0);
                    });
                });

                Button(window, Rect(299, y, 115, 28))
                    .states_([["Edit markers"], ["Editing", Color.white, Color.new255(60, 120, 80)]])
                    .toolTip_("On: click adds a marker, drag moves one, ctrl-click removes it")
                    .action_({ |button|
                        ~erroneusWaveformEditing[index] = button.value == 1;
                        ~erroneusWaveformRefresh.value(index);
                    });
                Button(window, Rect(419, y, 115, 28))
                    .states_([["Resync moved"]])
                    .toolTip_("Return dragged markers to their detected transients (shift-click one marker to resync just it)")
                    .action_({
                        var entry = ~erroneusWaveformReady.value(index);
                        if(entry.notNil, {
                            ~erroneusWaveformResync.value(entry);
                            ~erroneusWaveformMarkerChanged.value(index);
                        });
                    });
                unloadButton = Button(window, Rect(202, y, 91, 28));
                unloadButton.states_([["Unload"]]);
                unloadButton.action_({
                    ~erroneusUnloadSample.value(index);
                });

                // Direct playback shape: signed rate (negative = reverse) and
                // region edge fade. Selected regions set what plays.
                StaticText(window, Rect(540, y + 4, 34, 22)).string_("Rate");
                ~erroneusSampleRateBoxes[index] = NumberBox(window, Rect(574, y + 2, 52, 24))
                    .clipLo_(-4).clipHi_(4).step_(0.05).scroll_step_(0.05).decimals_(2).value_(1)
                    .toolTip_("Direct playback rate; negative plays the region backwards")
                    .action_({ |box| ~erroneusSetDirectRate.value(index, box.value); });
                StaticText(window, Rect(632, y + 4, 54, 22)).string_("Fade ms");
                ~erroneusSampleFadeBoxes[index] = NumberBox(window, Rect(686, y + 2, 44, 24))
                    .clipLo_(0).clipHi_(50).step_(0.5).scroll_step_(0.5).decimals_(1).value_(2)
                    .toolTip_("Fade at region edges (0 = hard cuts)")
                    .action_({ |box| ~erroneusSetEdgeFade.value(index, box.value); });
                statusLabel = StaticText(window, Rect(738, y, 206, 30))
                    .font_(Font.default.copy.size_(11));
                labels[index] = statusLabel;
                playbackMenu = PopUpMenu(window, Rect(92, y + 34, 145, 25));
                playbackMenu.items_(["Free", "Sync (resample)", "Retrigger", "Stem (native)"]);
                beatMenu = PopUpMenu(window, Rect(247, y + 34, 120, 25));
                beatMenu.items_(~erroneusLoopBeats.collect({ |n| n.asString ++ " beats" }));
                ~erroneusSamplePlaybackMenus[index] = playbackMenu;
                ~erroneusSampleBeatMenus[index] = beatMenu;
                playbackMenu.action_({
                    ~erroneusSetSamplePlayback.value(index, playbackMenu.value, ~erroneusLoopBeats[beatMenu.value]);
                });
                beatMenu.action_({
                    ~erroneusSetSamplePlayback.value(index, playbackMenu.value, ~erroneusLoopBeats[beatMenu.value]);
                });

                StaticText(window, Rect(385, y + 34, 80, 25)).string_("Onset sens.");
                ~erroneusWaveformSliders[index] = Slider(window, Rect(462, y + 37, 70, 18))
                    .value_(0.5)
                    .enabled_(false)
                    .action_({ |slider|
                        var entry = ~erroneusWaveforms[index];
                        if(entry.notNil and: { entry[\status] == \ready }, {
                            entry[\sensitivity] = slider.value;
                            ~erroneusWaveformRecompute.value(entry);
                            if(~erroneusApplySnap.notNil, { ~erroneusApplySnap.value(index); });
                            ~erroneusSeqFollow.value(index);
                            ~erroneusWaveformRefresh.value(index);
                        });
                    });
                Button(window, Rect(536, y + 34, 64, 25))
                    .states_([["Snap off"], ["Snap on"]])
                    .value_(if(~erroneusSnapOnsets.notNil, { ~erroneusSnapOnsets[index].binaryValue }, 0))
                    .toolTip_("Snap Position and playback start to the nearest onset")
                    .action_({ |button|
                        if(~erroneusSnapOnsets.isNil, { ~erroneusSnapOnsets = Array.fill(4, false); });
                        ~erroneusSnapOnsets[index] = button.value == 1;
                        if(~erroneusApplySnap.notNil, { ~erroneusApplySnap.value(index); });
                    });
                Button(window, Rect(602, y + 34, 80, 25))
                    .states_([["Select all"]])
                    .action_({
                        var entry = ~erroneusWaveforms[index];
                        if(entry.notNil and: { entry[\status] == \ready }, {
                            ~erroneusWaveformSelectAll.value(entry);
                            ~erroneusSeqFollow.value(index);
                            ~erroneusWaveformRefresh.value(index);
                        });
                    });
                Button(window, Rect(688, y + 34, 70, 25))
                    .states_([["Clear"]])
                    .action_({
                        var entry = ~erroneusWaveforms[index];
                        if(entry.notNil, {
                            ~erroneusWaveformClearSelection.value(entry);
                            ~erroneusSeqFollow.value(index);
                            ~erroneusWaveformRefresh.value(index);
                        });
                    });
                Button(window, Rect(764, y + 34, 36, 25))
                    .states_([["+"]])
                    .action_({
                        var entry = ~erroneusWaveformReady.value(index);
                        if(entry.notNil, {
                            ~erroneusWaveformZoom.value(entry, 2, entry[\viewStart] + (entry[\viewFrames] / 2));
                            ~erroneusWaveformRefresh.value(index);
                        });
                    });
                Button(window, Rect(804, y + 34, 36, 25))
                    .states_([["-"]])
                    .action_({
                        var entry = ~erroneusWaveformReady.value(index);
                        if(entry.notNil, {
                            ~erroneusWaveformZoom.value(entry, 0.5, entry[\viewStart] + (entry[\viewFrames] / 2));
                            ~erroneusWaveformRefresh.value(index);
                        });
                    });
                Button(window, Rect(844, y + 34, 44, 25))
                    .states_([["Fit"]])
                    .action_({
                        var entry = ~erroneusWaveformReady.value(index);
                        if(entry.notNil, {
                            ~erroneusWaveformViewReset.value(entry);
                            ~erroneusWaveformRefresh.value(index);
                        });
                    });
                Button(window, Rect(892, y + 34, 50, 25))
                    .states_([["Sel"]])
                    .toolTip_("Zoom to selected regions")
                    .action_({
                        var entry = ~erroneusWaveformReady.value(index);
                        if(entry.notNil, {
                            ~erroneusWaveformZoomToSelection.value(entry);
                            ~erroneusWaveformRefresh.value(index);
                        });
                    });

                ~erroneusWaveformViews[index] = UserView(window, Rect(18, y + 64, 924, 56))
                    .drawFunc_({ |view| ~erroneusWaveformDraw.value(index, view); })
                    .mouseDownAction_({ |view, x, y, mods, button|
                        if((button == 1) or: { (mods & QKeyModifiers.alt) != 0 }, {
                            ~erroneusWaveformDragStart.value(index, x);
                        }, {
                            ~erroneusWaveformDrag = nil;
                            ~erroneusWaveformMouse.value(index, view, x, mods);
                        });
                    })
                    .mouseMoveAction_({ |view, x, y, mods|
                        ~erroneusWaveformDragMove.value(index, view, x);
                        ~erroneusWaveformEditMove.value(index, view, x);
                    })
                    .mouseUpAction_({
                        ~erroneusWaveformDrag = nil;
                        ~erroneusWaveformMarkerDrag = nil;
                    })
                    .mouseWheelAction_({ |view, x, y, mods, xDelta, yDelta|
                        ~erroneusWaveformWheel.value(index, view, x, mods, xDelta, yDelta);
                    });

                // Scrollbar: drag the bar to scroll, its ends to zoom.
                ~erroneusWaveformScrolls[index] = RangeSlider(window, Rect(18, y + 122, 924, 12))
                    .enabled_(false)
                    .action_({ |bar|
                        var entry = ~erroneusWaveformReady.value(index);
                        if(entry.notNil, {
                            entry[\viewStart] = bar.lo * entry[\frames];
                            entry[\viewFrames] = (bar.hi - bar.lo) * entry[\frames];
                            ~erroneusWaveformViewClamp.value(entry);
                            ~erroneusWaveformViews[index].refresh;
                        });
                    });
            };
            4.do({ |index| makeRow.value(index); });
            ~erroneusSampleLabels = labels;

            Button(window, Rect(18, 624, 120, 28))
                .states_([["Click off"], ["Click on"]])
                .action_({ |button| ~erroneusSetMetronome.value(button.value * 0.07); });
            Button(window, Rect(150, 624, 120, 28))
                .states_([["Reset clock"]])
                .action_({ ~erroneusResetClock.value; });
            Button(window, Rect(282, 624, 180, 28))
                .states_([["Launch loaded stems"]])
                .action_({ ~erroneusLaunchStems.value; });
            note = StaticText(window, Rect(480, 606, 460, 94));
            note.string_(
                "Load complete WAV/AIFF files (mono/stereo); no silent truncation.\n"
                ++ "Stem: native pitch, full-file loop, shared downbeat/reset and transport pause.\n"
                ++ "Selected regions drive Free (loops first-to-last), Sync and Retrigger (one region per loop, in order); none selected = whole file.\n"
                ++ "Launch loaded stems aligns every loaded track. "
                ++ "Sample memory budget: " ++ ~erroneusSampleMemoryBudgetMiB.asString ++ " MiB.\n"
                ++ "Waveform: click selects, ctrl-click toggles, shift-click extends. Wheel zooms, shift-wheel or right-drag pans.\n"
                ++ "Edit markers: click adds a marker (drag to place), drag a marker to move it, ctrl-click removes it, shift-click (or Resync moved) returns a dragged marker to its transient. Manual edits survive changing Onset sens."
            );

            if(~erroneusSubscribePlayheads.notNil, {
                ~erroneusSubscribePlayheads.value(\sampleWaveforms, { |index|
                    if(~erroneusWaveformViews.notNil, { ~erroneusWaveformViews[index].refresh; });
                });
            });
            window.onClose_({
                if(~erroneusUnsubscribePlayheads.notNil, { ~erroneusUnsubscribePlayheads.value(\sampleWaveforms); });
                ~erroneusSampleWindow = nil;
                ~erroneusSampleLabels = nil;
                ~erroneusSamplePlaybackMenus = nil;
                ~erroneusSampleBeatMenus = nil;
                ~erroneusSampleRateBoxes = nil;
                ~erroneusSampleFadeBoxes = nil;
                ~erroneusWaveformViews = nil;
                ~erroneusWaveformSliders = nil;
                ~erroneusWaveformScrolls = nil;
            });
            ~erroneusSampleRefresh.value;
            window.front;
        });
    });
    });
};

if(~erroneusSampleGuiCompileOnly != true, {
    ~erroneusOpenSampleGUI.value;
});
)
