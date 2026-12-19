// Erroneus: non-destructive per-track sample manager.
// Start erroneus-v0.scd first, then evaluate this file in SuperCollider IDE.
// Requires no quarks. SoundFile/Buffer decoding supports WAV and AIFF.
//
// Each loaded sample is drawn as a waveform with detected onsets as vertical
// lines. The spans between lines are regions: click selects one, ctrl-click
// toggles, shift-click extends a range. The sensitivity slider re-runs onset
// picking. Analysis lives in erroneus-waveform.scd, loaded automatically.
// Selections can be saved as sets; the morph slider moves the selection
// between the sets chosen for A and B.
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
        ~erroneusSampleSetsRefresh.value(track, entry);
    });
};

// Selection-set controls of one track row. Menus are rebuilt only when the
// set names change, so a refresh during a slider drag leaves them alone.
~erroneusSampleNoSets = "(no sets)";
~erroneusSampleNoSet = "-";
~erroneusSampleMorphLabel = { |x| (x * 100).round.asInteger.asString ++ "%" };

// Id of the set chosen in a track's Sets menu, or nil.
~erroneusSampleMenuSet = { |track|
    var entry, set;
    entry = ~erroneusWaveformReady.value(track);
    if(entry.notNil and: { ~erroneusSampleSetMenus.notNil }, {
        set = (entry[\sets] ? Array.new)[~erroneusSampleSetMenus[track].value];
        set !? { |s| s[\id] }
    }, { nil })
};

~erroneusSampleSetsRefresh = { |track, entry|
    var sets, names, menu, items;
    if(~erroneusSampleSetMenus.notNil and: { ~erroneusSampleSetMenus[track].notNil }, {
        sets = if(entry.notNil, { entry[\sets] ? Array.new }, { Array.new });
        names = sets.collect(_[\name]);
        menu = ~erroneusSampleSetMenus[track];
        items = if(names.isEmpty, { [~erroneusSampleNoSets] }, { names });
        if(menu.items != items, {
            var keep = menu.value ? 0;
            menu.items_(items).value_(keep.clip(0, items.size - 1));
        });
        menu.enabled_(names.notEmpty);
        [\setA, \setB].do({ |key, k|
            var slot, wanted;
            slot = ~erroneusSampleSetSlotMenus[track][k];
            items = [~erroneusSampleNoSet] ++ names;
            if(slot.items != items, { slot.items_(items); });
            wanted = if(entry.notNil, { sets.detectIndex({ |s| s[\id] == entry[key] }) !? { |i| i + 1 } }, { nil }) ? 0;
            if(slot.value != wanted, { slot.value_(wanted); });
            slot.enabled_(entry.notNil);
        });
        ~erroneusSampleMorphSliders[track].enabled_(entry.notNil)
            .value_(if(entry.notNil, { entry[\morph] ? 0 }, { 0 }));
        ~erroneusSampleMorphLabels[track].string_(~erroneusSampleMorphLabel.value(~erroneusSampleMorphSliders[track].value));
    });
};

// Fade slider scale: 0-50 ms, curved so short fades get most of the travel.
~erroneusFadeSpec = ControlSpec(0, 50, 4, 0.1);
// Playback menu order differs from the engine's mode numbers (0 free,
// 1 sync each, 2 retrigger, 3 stem, 4 sync all): entry i selects mode
// ~erroneusPlaybackMenuModes[i].
~erroneusPlaybackMenuModes = [0, 2, 1, 4, 3];
~erroneusFadeLabel = { |ms| if(ms <= 0, { "off" }, { ms.round(0.1).asString ++ " ms" }) };
// Rate slider: -2 to 2, linear so 0 is centred, in steps of 0.01.
~erroneusRateSpec = ControlSpec(-2, 2, \lin, 0.01);
~erroneusRateLabel = { |rate| rate.round(0.01).asStringPrec(3) ++ "x" };

// Changes go through the dispatcher; the engine setters refresh this window.
~erroneusSampleSet = { |track, key, value|
    ~erroneusDispatch.value(\set, [track, key, value], \samplePanel);
};

~erroneusSampleRefresh = {
    if(~erroneusWaveformSync.notNil and: { ~erroneusWaveformViews.notNil }, {
        ~erroneusWaveformSync.value;
        4.do({ |t| ~erroneusWaveformRefresh.value(t); });
    });
    if(~erroneusSampleClickButton.notNil, {
        ~erroneusSampleClickButton.value_(((~erroneusMetronomeLevel ? 0) > 0).binaryValue);
    });
    if(~erroneusSampleLabels.notNil, {
        ~erroneusSampleLabels.do({ |label, index|
            var status;
            status = if(~erroneusSampleStatus.notNil, {
                ~erroneusSampleStatus[index]
            }, { "Start the audio engine" });
            label.string_(status);
            if(~erroneusSampleSnapButtons.notNil, {
                ~erroneusSampleSnapButtons[index].value_(~erroneusSnapOnsets[index].binaryValue);
            });
            if(~erroneusPlaybackModes.notNil and: { ~erroneusSamplePlaybackMenus.notNil }, {
                ~erroneusSamplePlaybackMenus[index].value_(~erroneusPlaybackMenuModes.indexOf(~erroneusPlaybackModes[index]) ? 0);
                ~erroneusSampleBeatMenus[index].value_(~erroneusLoopBeats.indexOf(~erroneusPlaybackBeats[index]));
            });
            if(~erroneusDirectRates.notNil and: { ~erroneusSampleRateSliders.notNil }, {
                ~erroneusSampleRateSliders[index].value_(~erroneusRateSpec.unmap(~erroneusDirectRates[index]));
                ~erroneusSampleRateLabels[index].string_(~erroneusRateLabel.value(~erroneusDirectRates[index]));
                2.do({ |k|
                    var ms = ~erroneusEdgeFades[index][k];
                    ~erroneusSampleFadeSliders[index][k].value_(~erroneusFadeSpec.unmap(ms));
                    ~erroneusSampleFadeLabels[index][k].string_(~erroneusFadeLabel.value(ms));
                });
            });
            if(~erroneusPadTimings.notNil and: { ~erroneusSamplePadTimingMenus.notNil }, {
                ~erroneusSamplePadTimingMenus[index] !? { |m| m.value_(~erroneusPadTimings[index]) };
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
                Rect(20, 20, 960, 982)
            );
            ~erroneusSampleWindow = window;
            heading = StaticText(window, Rect(18, 12, 200, 27));
            heading.string_("ERRONEUS  |  SAMPLES");
            heading.font_(Font.default.boldVariant);

            normalizeLoads = Button(window, Rect(700, 12, 245, 27))
                .states_([["Peak-normalize future loads"], ["Load at original level"]]);

            labels = Array.newClear(4);
            ~erroneusSamplePlaybackMenus = Array.newClear(4);
            ~erroneusSampleBeatMenus = Array.newClear(4);
            ~erroneusSampleSnapButtons = Array.newClear(4);
            ~erroneusSampleRateSliders = Array.newClear(4);
            ~erroneusSamplePadTimingMenus = Array.newClear(4);
            ~erroneusSampleRateLabels = Array.newClear(4);
            ~erroneusSampleFadeSliders = Array.fill(4, { Array.newClear(2) });
            ~erroneusSampleFadeLabels = Array.fill(4, { Array.newClear(2) });
            ~erroneusWaveformViews = Array.newClear(4);
            ~erroneusWaveformSliders = Array.newClear(4);
            ~erroneusWaveformScrolls = Array.newClear(4);
            ~erroneusSampleSetMenus = Array.newClear(4);
            ~erroneusSampleSetSlotMenus = Array.newClear(4);
            ~erroneusSampleMorphSliders = Array.newClear(4);
            ~erroneusSampleMorphLabels = Array.newClear(4);
            makeRow = { |index|
                var y, trackLabel, loadButton, sampleButton;
                var unloadButton, statusLabel, playbackMenu, beatMenu;

                y = 54 + (index * 202);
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

                statusLabel = StaticText(window, Rect(540, y, 404, 30))
                    .font_(Font.default.copy.size_(11));
                labels[index] = statusLabel;
                playbackMenu = PopUpMenu(window, Rect(92, y + 34, 145, 25));
                playbackMenu.items_(["Free", "Retrigger", "Sync Each", "Sync All", "Stem (native)"]);
                playbackMenu.toolTip_("Sync Each resamples one selected region per loop to fill it; Sync All plays every selected region in each loop, back to back, resampled to fill it");
                beatMenu = PopUpMenu(window, Rect(247, y + 34, 120, 25));
                beatMenu.items_(~erroneusLoopBeats.collect({ |n| n.asString ++ " beats" }));
                ~erroneusSamplePlaybackMenus[index] = playbackMenu;
                ~erroneusSampleBeatMenus[index] = beatMenu;
                playbackMenu.action_({
                    ~erroneusSampleSet.value(index, \playbackMode, ~erroneusPlaybackMenuModes[playbackMenu.value]);
                });
                beatMenu.action_({
                    ~erroneusSampleSet.value(index, \playbackBeats, ~erroneusLoopBeats[beatMenu.value]);
                });

                StaticText(window, Rect(385, y + 34, 80, 25)).string_("Onset sens.");
                ~erroneusWaveformSliders[index] = Slider(window, Rect(462, y + 37, 70, 18))
                    .value_(0.5)
                    .enabled_(false)
                    .action_({ |slider|
                        var entry = ~erroneusWaveforms[index];
                        if(entry.notNil and: { entry[\status] == \ready }, {
                            ~erroneusWaveformSetSensitivity.value(entry, slider.value);
                            if(~erroneusApplySnap.notNil, { ~erroneusApplySnap.value(index); });
                            ~erroneusSeqFollow.value(index);
                            ~erroneusWaveformRefresh.value(index);
                        });
                    });
                ~erroneusSampleSnapButtons[index] = Button(window, Rect(536, y + 34, 64, 25))
                    .states_([["Snap off"], ["Snap on"]])
                    .value_(if(~erroneusSnapOnsets.notNil, { ~erroneusSnapOnsets[index].binaryValue }, 0))
                    .toolTip_("Snap Position, Position drift and playback start to onsets")
                    .action_({ |button| ~erroneusSampleSet.value(index, \snap, button.value) });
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

                // Direct playback shape: signed rate (negative = reverse), with
                // shortcuts for forward and reverse at native speed, and the
                // region edge fades. Selected regions set what plays.
                StaticText(window, Rect(92, y + 64, 36, 24)).string_("Rate");
                ~erroneusSampleRateLabels[index] = StaticText(window, Rect(314, y + 64, 48, 24))
                    .string_(~erroneusRateLabel.value(1)).font_(Font.default.copy.size_(11));
                ~erroneusSampleRateSliders[index] = Slider(window, Rect(130, y + 67, 180, 18))
                    .value_(~erroneusRateSpec.unmap(1))
                    .toolTip_("Direct playback rate, -2 to 2; negative plays the region backwards")
                    .action_({ |slider|
                        var rate = ~erroneusRateSpec.map(slider.value);
                        ~erroneusSampleRateLabels[index].string_(~erroneusRateLabel.value(rate));
                        ~erroneusSampleSet.value(index, \directRate, rate);
                    });
                [["1", 1, "Forward at native speed"], ["-1", -1, "Reverse at native speed"]].do({ |spec, k|
                    Button(window, Rect(362 + (k * 34), y + 64, 30, 24))
                        .states_([[spec[0]]])
                        .toolTip_(spec[2])
                        .action_({
                            ~erroneusSampleRateSliders[index].valueAction_(~erroneusRateSpec.unmap(spec[1]));
                        });
                });
                // When a pad hit jumps (#15).
                ~erroneusSamplePadTimingMenus[index] = PopUpMenu(window, Rect(432, y + 64, 80, 24))
                    .items_(["Pad: now", "Pad: next"])
                    .toolTip_("Pad hits jump at once, or at the next boundary (loop; the wrap in Free)")
                    .action_({ |menu| ~erroneusSampleSet.value(index, \padTiming, menu.value) });
                // Fade in / fade out sliders, 0-50 ms (0 = hard cut).
                [["Fade in", 516, "Fade in at the start of each region as heard (0 = hard cut)"],
                 ["Fade out", 730, "Fade out at the end of each region as heard (0 = hard cut)"]].do({ |spec, k|
                    StaticText(window, Rect(spec[1], y + 64, 56, 24)).string_(spec[0]);
                    ~erroneusSampleFadeLabels[index][k] = StaticText(window, Rect(spec[1] + 160, y + 64, 54, 24))
                        .string_(~erroneusFadeLabel.value(2)).font_(Font.default.copy.size_(11));
                    ~erroneusSampleFadeSliders[index][k] = Slider(window, Rect(spec[1] + 56, y + 67, 100, 18))
                        .value_(~erroneusFadeSpec.unmap(2))
                        .toolTip_(spec[2])
                        .action_({
                            var ms = ~erroneusFadeSpec.map(~erroneusSampleFadeSliders[index][k].value);
                            ~erroneusSampleFadeLabels[index][k].string_(~erroneusFadeLabel.value(ms));
                            ~erroneusSampleSet.value(index, [\fadeInMs, \fadeOutMs][k], ms);
                        });
                });
                // Selection sets: save the selection, recall it, and morph
                // between the sets chosen for A and B.
                StaticText(window, Rect(92, y + 94, 34, 25)).string_("Sets");
                ~erroneusSampleSetMenus[index] = PopUpMenu(window, Rect(128, y + 94, 110, 25))
                    .items_([~erroneusSampleNoSets])
                    .toolTip_("Saved selection sets; choosing one recalls it")
                    .action_({ ~erroneusRecallSelectionSet.value(index, ~erroneusSampleMenuSet.value(index)); });
                [["Recall", 242, 52, "Select the regions of the chosen set", {
                    ~erroneusRecallSelectionSet.value(index, ~erroneusSampleMenuSet.value(index));
                }], ["Save", 298, 46, "Save the current selection as a new set", {
                    var id = ~erroneusSaveSelectionSet.value(index), entry;
                    entry = ~erroneusWaveformReady.value(index);
                    if(id.isNil and: { entry.notNil }, {
                        ("Track " ++ (index + 1) ++ " already has " ++ ~erroneusWaveformSetMax ++ " sets; delete one first.").warn;
                    });
                    if(id.notNil and: { entry.notNil }, {
                        ~erroneusSampleSetMenus[index].items_(entry[\sets].collect(_[\name]))
                            .value_(entry[\sets].size - 1);
                    });
                }], ["Update", 348, 56, "Replace the chosen set's regions with the current selection", {
                    ~erroneusUpdateSelectionSet.value(index, ~erroneusSampleMenuSet.value(index));
                }], ["Delete", 408, 52, "Delete the chosen set", {
                    ~erroneusDeleteSelectionSet.value(index, ~erroneusSampleMenuSet.value(index));
                }]].do({ |spec|
                    Button(window, Rect(spec[1], y + 94, spec[2], 25))
                        .states_([[spec[0]]])
                        .toolTip_(spec[3])
                        .action_(spec[4]);
                });
                ~erroneusSampleSetSlotMenus[index] = [[\a, "A", 472], [\b, "B", 594]].collect({ |spec|
                    StaticText(window, Rect(spec[2], y + 94, 14, 25)).string_(spec[1]);
                    PopUpMenu(window, Rect(spec[2] + 14, y + 94, 100, 25))
                        .items_([~erroneusSampleNoSet])
                        .toolTip_("Set at the " ++ spec[1] ++ " end of the morph slider")
                        .action_({ |menu|
                            var entry = ~erroneusWaveformReady.value(index);
                            if(entry.notNil, {
                                ~erroneusSetSelectionSlot.value(index, spec[0],
                                    if(menu.value > 0, { entry[\sets][menu.value - 1] !? { |s| s[\id] } }, { nil }));
                            });
                        })
                });
                ~erroneusSampleMorphLabels[index] = StaticText(window, Rect(892, y + 94, 50, 25))
                    .string_(~erroneusSampleMorphLabel.value(0)).font_(Font.default.copy.size_(11));
                ~erroneusSampleMorphSliders[index] = Slider(window, Rect(716, y + 97, 172, 18))
                    .toolTip_("Morph the selection from set A (left) to set B (right)")
                    .action_({ |slider|
                        ~erroneusSampleMorphLabels[index].string_(~erroneusSampleMorphLabel.value(slider.value));
                        ~erroneusDispatch.value(\set, [index, \selectionMorph, slider.value], \samplePanel);
                    });
                ~erroneusWaveformViews[index] = UserView(window, Rect(18, y + 124, 924, 56))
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
                ~erroneusWaveformScrolls[index] = RangeSlider(window, Rect(18, y + 182, 924, 12))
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

            ~erroneusSampleClickButton = Button(window, Rect(230, 12, 100, 27))
                .states_([["Click off"], ["Click on"]])
                .value_(((~erroneusMetronomeLevel ? 0) > 0).binaryValue)
                .action_({ |button| ~erroneusSampleSet.value(nil, \metronome, button.value * 0.07); });
            Button(window, Rect(336, 12, 100, 27))
                .states_([["Reset clock"]])
                .action_({ ~erroneusDispatch.value(\resetClock, [], \samplePanel); });
            Button(window, Rect(442, 12, 160, 27))
                .states_([["Launch loaded stems"]])
                .action_({ ~erroneusLaunchStems.value; });
            note = StaticText(window, Rect(18, 862, 924, 116));
            note.string_(
                "Load complete WAV/AIFF files (mono/stereo); no silent truncation.\n"
                ++ "Stem: native pitch, full-file loop, shared downbeat/reset and transport pause.\n"
                ++ "Regions drive Free (first-to-last), Sync Each/Retrigger (one per loop) and Sync All (all in each loop); none = whole file.\n"
                ++ "Launch loaded stems aligns every loaded track. "
                ++ "Sample memory budget: " ++ ~erroneusSampleMemoryBudgetMiB.asString ++ " MiB.\n"
                ++ "Waveform: click selects, ctrl-click toggles, shift-click extends. Wheel zooms, shift-wheel or right-drag pans.\n"
                ++ "Sets: Save stores the selection as a set. Pick sets for A and B; the slider morphs the selection from A to B (regions in both stay).\n"
                ++ "Edit markers: click adds a marker (drag to place), drag a marker to move it, ctrl-click removes it, shift-click (or Resync moved) returns a dragged marker to its transient. Manual edits survive changing Onset sens."
            );

            if(~erroneusSubscribePlayheads.notNil, {
                ~erroneusSubscribePlayheads.value(\sampleWaveforms, { |index|
                    if(~erroneusWaveformViews.notNil, { ~erroneusWaveformViews[index].refresh; });
                });
            });
            window.view.keyDownAction_({ |view, char, mods, unicode, keycode, key|
                if(~erroneusPerformanceKey.value(char, mods, unicode, key, \keyboard), { true }, { nil })
            });
            window.onClose_({
                if(~erroneusUnsubscribePlayheads.notNil, { ~erroneusUnsubscribePlayheads.value(\sampleWaveforms); });
                ~erroneusSampleWindow = nil;
                ~erroneusSampleLabels = nil;
                ~erroneusSampleClickButton = nil;
                ~erroneusSamplePlaybackMenus = nil;
                ~erroneusSampleBeatMenus = nil;
                ~erroneusSampleSnapButtons = nil;
                ~erroneusSampleRateSliders = nil;
                ~erroneusSamplePadTimingMenus = nil;
                ~erroneusSampleRateLabels = nil;
                ~erroneusSampleFadeSliders = nil;
                ~erroneusSampleFadeLabels = nil;
                ~erroneusWaveformViews = nil;
                ~erroneusWaveformSliders = nil;
                ~erroneusWaveformScrolls = nil;
                ~erroneusSampleSetMenus = nil;
                ~erroneusSampleSetSlotMenus = nil;
                ~erroneusSampleMorphSliders = nil;
                ~erroneusSampleMorphLabels = nil;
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
