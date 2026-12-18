// Erroneus step sequencer window: one sequence per track, built from the regions
// selected in the sample window. Start erroneus-v0.scd first. Evaluate this file,
// or press "Sequencer..." in the main window. Model and playback live in
// erroneus-sequence.scd; this file only draws and edits.
// For headless syntax checking: ~erroneusSeqGuiCompileOnly = true.
//
// Steps: click selects, drag reorders. Delete/Backspace deletes the selected step,
// Ctrl+Z / Ctrl+Y undo and redo.

(
if(~erroneusSeqNew.isNil and: { thisProcess.nowExecutingPath.notNil }, {
    thisProcess.interpreter.executeFile(
        thisProcess.nowExecutingPath.dirname +/+ "erroneus-sequence.scd"
    );
});

~erroneusSeqGuiStepDivs = [1, 2, 4, 8, 16];
~erroneusSeqGuiStepNames = ["1/4", "1/8", "1/16", "1/32", "1/64"];
~erroneusSeqGuiCols = 16;
~erroneusSeqGuiRowsMax = 4;
~erroneusSeqGuiCell = [52, 48, 4];   // width, height, gap

~erroneusSeqGuiRollSpecs = [
    // key, label, spec, default
    [\rate,        "Rate / step",   ControlSpec(2, 64, \exp, 1), 4],
    [\ramp,        "Accel",         ControlSpec(-2, 2, \lin), 0],
    [\jitter,      "Jitter",        ControlSpec(0, 1, \lin), 0],
    [\chance,      "Chance",        ControlSpec(0, 1, \lin), 1],
    [\decay,       "Level / hit",   ControlSpec(0.5, 1.2, \lin), 1],
    [\pitch,       "Semis / hit",   ControlSpec(-12, 12, \lin), 0],
    [\pitchRandom, "Pitch random",  ControlSpec(0, 1, \lin), 0]
];

// The window shows the shared selected track (~erroneusSelectedTrack).
~erroneusSeqGuiSelected = nil;

~erroneusSeqGuiSeq = { ~erroneusSeqFor.value(~erroneusSelectedTrack) };

~erroneusSeqGuiStep = { |seq|
    var id;
    id = ~erroneusSeqGuiSelected;
    if(id.isNil, { nil }, { seq[\steps].detect({ |s| s[\id] == id }) })
};

// Cell geometry: index -> Rect inside the strip view; and the reverse.
~erroneusSeqGuiCellRect = { |i|
    var c, w, h, g;
    c = ~erroneusSeqGuiCell; w = c[0]; h = c[1]; g = c[2];
    Rect((i % ~erroneusSeqGuiCols) * (w + g), (i div: ~erroneusSeqGuiCols) * (h + g), w, h)
};
~erroneusSeqGuiCellAt = { |x, y|
    var c, col, row;
    c = ~erroneusSeqGuiCell;
    col = (x / (c[0] + c[2])).floor.asInteger;
    row = (y / (c[1] + c[2])).floor.asInteger;
    if((col < 0) or: { col >= ~erroneusSeqGuiCols } or: { row < 0 } or: { row >= ~erroneusSeqGuiRowsMax }, {
        nil
    }, { (row * ~erroneusSeqGuiCols) + col })
};

// Region number (1-based, file order) for a step, or nil if the analysis is gone.
~erroneusSeqGuiRegionNumber = { |step|
    var entry;
    entry = if(~erroneusWaveforms.notNil, { ~erroneusWaveforms[~erroneusSelectedTrack] }, { nil });
    if(entry.notNil and: { entry[\status] == \ready }, {
        ~erroneusWaveformRegionAt.value(entry, step[\span][0]) + 1
    }, { nil })
};

// Step (slot index) the server sequencer is on, or nil when it is not playing
// this track's sequence or the report is stale (engine stopped, sample replaced).
~erroneusSeqGuiPlayingSlot = {
    var ph, seq;
    ph = if(~erroneusPlayheadValues.notNil, { ~erroneusPlayheadValues[~erroneusSelectedTrack] }, { nil });
    if(ph.notNil and: { ph[6] > 0.5 } and: { (SystemClock.seconds - ph[7]) < 0.3 }, {
        seq = ~erroneusSeqGuiSeq.value;
        (ph[5] / (1 / seq[\stepDiv])).floor.asInteger.clip(0, ~erroneusSeqActiveLength.value(seq) - 1)
    }, { nil })
};

~erroneusSeqGuiDraw = { |view|
    var seq, total, len, step, label, rect, color, region, dropRect, playing;
    seq = ~erroneusSeqGuiSeq.value;
    playing = ~erroneusSeqGuiPlayingSlot.value;
    len = ~erroneusSeqActiveLength.value(seq);
    total = max(len, seq[\steps].size).min(~erroneusSeqGuiCols * ~erroneusSeqGuiRowsMax);
    Pen.font = Font.default.copy.size_(11);
    total.do({ |i|
        step = seq[\steps][i];
        rect = ~erroneusSeqGuiCellRect.value(i);
        if(step.isNil, {
            // Implicit rest: the fixed length is longer than the steps.
            Pen.color = Color.new255(34, 36, 40);
            Pen.fillRect(rect);
            Pen.color = Color.new255(70, 74, 82);
            Pen.stringCenteredIn("-", rect);
        }, {
            if(step[\kind] == \rest, {
                color = Color.new255(48, 50, 56);
                label = "rest";
            }, {
                region = ~erroneusSeqGuiRegionNumber.value(step);
                color = Color.hsv(((region ? 0) * 0.137) % 1, 0.45, 0.72);
                label = if(region.notNil, { region.asString }, { "?" });
            });
            if(i >= len, { color = color.blend(Color.black, 0.65); });
            Pen.color = color;
            Pen.fillRect(rect);
            Pen.color = Color.white.alpha_(if(i >= len, { 0.35 }, { 0.95 }));
            Pen.stringCenteredIn(label, rect.copy.height_(rect.height * 0.62));
            // Tail and roll badges along the bottom edge.
            Pen.font = Font.default.copy.size_(9);
            if(step[\tail] > 0, {
                Pen.stringLeftJustIn("T" ++ step[\tail].round(0.01).asString, Rect(rect.left + 3, rect.bottom - 14, 26, 12));
            });
            if(step[\repeat].notNil, {
                Pen.stringRightJustIn("x" ++ (step[\repeat][\rate] ? 4).round.asInteger.asString, Rect(rect.right - 30, rect.bottom - 14, 27, 12));
            });
            Pen.font = Font.default.copy.size_(11);
            if(step[\id] == ~erroneusSeqGuiSelected, {
                Pen.color = Color.white;
                Pen.width = 2;
                Pen.strokeRect(rect.insetBy(1, 1));
            });
        });
    });
    // Step the engine is playing right now.
    if(playing.notNil and: { playing < total }, {
        rect = ~erroneusSeqGuiCellRect.value(playing);
        Pen.color = Color.new255(120, 230, 150, 70);
        Pen.fillRect(rect);
        Pen.color = Color.new255(120, 230, 150);
        Pen.width = 3;
        Pen.strokeRect(rect.insetBy(1, 1));
    });
    // Length marker and drag insertion line.
    if(seq[\autoLength].not and: { len < total }, {
        rect = ~erroneusSeqGuiCellRect.value(len);
        Pen.color = Color.new255(230, 160, 60);
        Pen.width = 2;
        Pen.line(Point(rect.left - 2, rect.top), Point(rect.left - 2, rect.bottom));
        Pen.stroke;
    });
    if(~erroneusSeqGuiDragTo.notNil and: { ~erroneusSeqGuiDragFrom != ~erroneusSeqGuiDragTo }, {
        dropRect = ~erroneusSeqGuiCellRect.value(~erroneusSeqGuiDragTo);
        Pen.color = Color.new255(110, 190, 230);
        Pen.width = 3;
        Pen.strokeRect(dropRect.insetBy(1, 1));
    });
};

// The current roll as an Event built from the sliders.
~erroneusSeqGuiReadRoll = {
    var roll;
    roll = (seed: ~erroneusSeqGuiSeedBox.value.asInteger);
    ~erroneusSeqGuiRollSpecs.do({ |row, i|
        roll[row[0]] = row[2].map(~erroneusSeqGuiRollSliders[i].value);
    });
    roll[\rate] = roll[\rate].round;
    roll
};

~erroneusSeqGuiSetRoll = { |merge|
    var seq, step;
    seq = ~erroneusSeqGuiSeq.value;
    step = ~erroneusSeqGuiStep.value(seq);
    if(step.notNil and: { step[\repeat].notNil }, {
        ~erroneusSeqSetRepeat.value(seq, step[\id], ~erroneusSeqGuiReadRoll.value, merge);
    });
};

~erroneusSeqGuiRefresh = {
    var seq, step, stepIndex, roll, on;
    if(~erroneusSeqGuiWindow.notNil, {
        seq = ~erroneusSeqGuiSeq.value;
        step = ~erroneusSeqGuiStep.value(seq);
        if(step.isNil, { ~erroneusSeqGuiSelected = nil; });
        stepIndex = ~erroneusSeqGuiStepDivs.indexOf(seq[\stepDiv]);
        ~erroneusSeqGuiTrackMenu.value_(~erroneusSelectedTrack);
        ~erroneusSeqGuiPlayButton.value_(seq[\playing].notNil.if({ seq[\playing].binaryValue }, { 0 }));
        ~erroneusSeqGuiStepMenu.value_(stepIndex ? 2);
        ~erroneusSeqGuiAutoButton.value_(seq[\autoLength].binaryValue);
        ~erroneusSeqGuiLengthBox.value_(~erroneusSeqActiveLength.value(seq));
        ~erroneusSeqGuiLengthBox.enabled_(seq[\autoLength].not);
        ~erroneusSeqGuiUndoButton.enabled_(seq[\undo].size > 0);
        ~erroneusSeqGuiRedoButton.enabled_(seq[\redo].size > 0);
        ~erroneusSeqGuiRestoreButton.states_([["Restore deleted (" ++ seq[\suppressed].size.asString ++ ")"]]);
        ~erroneusSeqGuiRestoreButton.enabled_(seq[\suppressed].size > 0);
        [~erroneusSeqGuiDupButton, ~erroneusSeqGuiDelButton, ~erroneusSeqGuiLeftButton, ~erroneusSeqGuiRightButton]
            .do({ |b| b.enabled_(step.notNil); });
        ~erroneusSeqGuiTailBox.enabled_(step.notNil and: { step[\kind] == \region });
        ~erroneusSeqGuiTailBox.value_(if(step.notNil, { step[\tail] }, { 0 }));
        on = step.notNil and: { step[\kind] == \region };
        roll = if(on, { step[\repeat] }, { nil });
        ~erroneusSeqGuiRollButton.enabled_(on);
        ~erroneusSeqGuiRollButton.value_(roll.notNil.binaryValue);
        ~erroneusSeqGuiRollSpecs.do({ |row, i|
            var v;
            v = if(roll.notNil, { roll[row[0]] ? row[3] }, { row[3] });
            ~erroneusSeqGuiRollSliders[i].value_(row[2].unmap(v));
            ~erroneusSeqGuiRollSliders[i].enabled_(roll.notNil);
            ~erroneusSeqGuiRollLabels[i].string_(v.round(0.01).asString);
        });
        ~erroneusSeqGuiSeedBox.value_(if(roll.notNil, { roll[\seed] ? 0 }, { 0 }));
        ~erroneusSeqGuiSeedBox.enabled_(roll.notNil);
        ~erroneusSeqGuiDiceButton.enabled_(roll.notNil);
        ~erroneusSeqGuiInfo.string_(
            seq[\steps].size.asString ++ " steps, playing length "
            ++ ~erroneusSeqActiveLength.value(seq).asString
            ++ if(seq[\steps].size > (~erroneusSeqGuiCols * ~erroneusSeqGuiRowsMax), { "  (first 64 shown)" }, { "" })
        );
        ~erroneusSeqGuiStrip.refresh;
    });
};

~erroneusSeqGuiEdit = { |fn|
    var seq;
    seq = ~erroneusSeqGuiSeq.value;
    fn.value(seq);
    ~erroneusSeqGuiRefresh.value;
};

~erroneusOpenSeqGUI = {
    var window, strip, rollX, labelFont;

    if(~erroneusTracks.isNil or: { ~erroneusTracks.size != 4 }, {
        "Start erroneus-v0.scd before opening the sequencer.".warn;
    }, {
        if(~erroneusSeqGuiWindow.notNil, {
            ~erroneusSeqGuiWindow.front;
        }, {
            window = Window("Erroneus | Sequencer", Rect(120, 90, 932, 548));
            ~erroneusSeqGuiWindow = window;
            labelFont = Font.default.copy.size_(11);

            StaticText(window, Rect(18, 12, 700, 24))
                .string_("ERRONEUS  |  STEP SEQUENCER  (steps follow the regions selected in Samples)")
                .font_(Font.default.boldVariant);

            // Row 1: track, transport, timing.
            StaticText(window, Rect(18, 46, 42, 24)).string_("Track");
            ~erroneusSeqGuiTrackMenu = PopUpMenu(window, Rect(62, 46, 90, 24))
                .items_(["Track 1", "Track 2", "Track 3", "Track 4"])
                .action_({ |m| ~erroneusDispatch.value(\selectTrack, [m.value], \seqPanel) });
            ~erroneusSeqGuiPlayButton = Button(window, Rect(164, 44, 130, 28))
                .states_([["Sequence off"], ["Sequence on", Color.white, Color.new255(40, 130, 70)]])
                .toolTip_("Play this track's sequence instead of free playback")
                .action_({ |b|
                    var ok;
                    ok = ~erroneusSeqSetPlaying.value(~erroneusSelectedTrack, b.value == 1);
                    if(ok.not, { b.value_(0); });
                });
            StaticText(window, Rect(306, 46, 80, 24)).string_("Step length");
            ~erroneusSeqGuiStepMenu = PopUpMenu(window, Rect(388, 46, 64, 24))
                .items_(~erroneusSeqGuiStepNames)
                .action_({ |m|
                    ~erroneusSeqGuiEdit.value({ |seq|
                        ~erroneusSeqSetStepDiv.value(seq, ~erroneusSeqGuiStepDivs[m.value]);
                    });
                });
            ~erroneusSeqGuiAutoButton = Button(window, Rect(466, 44, 126, 28))
                .states_([["Length: fixed"], ["Length: auto"]])
                .toolTip_("Auto: the sequence is exactly as long as its steps")
                .action_({ |b|
                    ~erroneusSeqGuiEdit.value({ |seq|
                        // Entering fixed mode keeps the current length.
                        if(b.value == 0, { ~erroneusSeqSetLength.value(seq, ~erroneusSeqActiveLength.value(seq).max(1)); });
                        ~erroneusSeqSetAutoLength.value(seq, b.value == 1);
                    });
                });
            StaticText(window, Rect(604, 46, 50, 24)).string_("Steps");
            ~erroneusSeqGuiLengthBox = NumberBox(window, Rect(646, 46, 54, 24))
                .clipLo_(1).clipHi_(64).step_(1).decimals_(0)
                .action_({ |box|
                    ~erroneusSeqGuiEdit.value({ |seq| ~erroneusSeqSetLength.value(seq, box.value.asInteger); });
                });
            ~erroneusSeqGuiUndoButton = Button(window, Rect(730, 44, 80, 28))
                .states_([["Undo"]])
                .action_({ ~erroneusSeqGuiEdit.value({ |seq| ~erroneusSeqUndo.value(seq); }); });
            ~erroneusSeqGuiRedoButton = Button(window, Rect(816, 44, 80, 28))
                .states_([["Redo"]])
                .action_({ ~erroneusSeqGuiEdit.value({ |seq| ~erroneusSeqRedo.value(seq); }); });

            // Row 2: step editing.
            Button(window, Rect(18, 82, 80, 28))
                .states_([["+ Rest"]])
                .toolTip_("Insert a rest after the selected step (or at the end)")
                .action_({
                    ~erroneusSeqGuiEdit.value({ |seq|
                        var at;
                        at = ~erroneusSeqGuiStep.value(seq).notNil.if({
                            ~erroneusSeqIndexOf.value(seq, ~erroneusSeqGuiSelected) + 1
                        }, { nil });
                        ~erroneusSeqInsertRest.value(seq, at);
                        ~erroneusSeqGuiSelected = seq[\steps][at ? (seq[\steps].size - 1)][\id];
                    });
                });
            ~erroneusSeqGuiDupButton = Button(window, Rect(104, 82, 90, 28))
                .states_([["Duplicate"]])
                .action_({
                    ~erroneusSeqGuiEdit.value({ |seq|
                        var at;
                        ~erroneusSeqDuplicate.value(seq, ~erroneusSeqGuiSelected);
                        at = ~erroneusSeqIndexOf.value(seq, ~erroneusSeqGuiSelected);
                        if(at.notNil, { ~erroneusSeqGuiSelected = seq[\steps][at + 1][\id]; });
                    });
                });
            ~erroneusSeqGuiDelButton = Button(window, Rect(200, 82, 80, 28))
                .states_([["Delete"]])
                .action_({
                    ~erroneusSeqGuiEdit.value({ |seq|
                        ~erroneusSeqDelete.value(seq, ~erroneusSeqGuiSelected);
                        ~erroneusSeqGuiSelected = nil;
                    });
                });
            ~erroneusSeqGuiLeftButton = Button(window, Rect(292, 82, 70, 28))
                .states_([["< Move"]])
                .action_({
                    ~erroneusSeqGuiEdit.value({ |seq|
                        var at;
                        at = ~erroneusSeqIndexOf.value(seq, ~erroneusSeqGuiSelected);
                        if(at.notNil, { ~erroneusSeqMove.value(seq, ~erroneusSeqGuiSelected, at - 1); });
                    });
                });
            ~erroneusSeqGuiRightButton = Button(window, Rect(366, 82, 70, 28))
                .states_([["Move >"]])
                .action_({
                    ~erroneusSeqGuiEdit.value({ |seq|
                        var at;
                        at = ~erroneusSeqIndexOf.value(seq, ~erroneusSeqGuiSelected);
                        if(at.notNil, { ~erroneusSeqMove.value(seq, ~erroneusSeqGuiSelected, at + 1); });
                    });
                });
            ~erroneusSeqGuiRestoreButton = Button(window, Rect(460, 82, 170, 28))
                .states_([["Restore deleted (0)"]])
                .toolTip_("Bring back regions you deleted while they were still selected")
                .action_({ ~erroneusSeqGuiEdit.value({ |seq| ~erroneusSeqRestoreSuppressed.value(seq); }); });
            ~erroneusSeqGuiInfo = StaticText(window, Rect(650, 84, 270, 24)).font_(labelFont);

            // Step strip.
            strip = UserView(window, Rect(18, 124,
                ~erroneusSeqGuiCols * (~erroneusSeqGuiCell[0] + ~erroneusSeqGuiCell[2]),
                ~erroneusSeqGuiRowsMax * (~erroneusSeqGuiCell[1] + ~erroneusSeqGuiCell[2])));
            ~erroneusSeqGuiStrip = strip;
            strip.background_(Color.new255(22, 24, 28));
            strip.drawFunc_({ |v| ~erroneusSeqGuiDraw.value(v); });
            strip.mouseDownAction_({ |v, x, y|
                var i, seq;
                seq = ~erroneusSeqGuiSeq.value;
                i = ~erroneusSeqGuiCellAt.value(x, y);
                ~erroneusSeqGuiDragFrom = nil;
                ~erroneusSeqGuiDragTo = nil;
                if(i.notNil and: { i < seq[\steps].size }, {
                    ~erroneusSeqGuiSelected = seq[\steps][i][\id];
                    ~erroneusSeqGuiDragFrom = i;
                }, { ~erroneusSeqGuiSelected = nil; });
                ~erroneusSeqGuiRefresh.value;
            });
            strip.mouseMoveAction_({ |v, x, y|
                var i, seq;
                if(~erroneusSeqGuiDragFrom.notNil, {
                    seq = ~erroneusSeqGuiSeq.value;
                    i = ~erroneusSeqGuiCellAt.value(x, y);
                    ~erroneusSeqGuiDragTo = if(i.notNil, { i.min(seq[\steps].size - 1) }, { nil });
                    v.refresh;
                });
            });
            strip.mouseUpAction_({ |v, x, y|
                var from, to;
                from = ~erroneusSeqGuiDragFrom;
                to = ~erroneusSeqGuiDragTo;
                ~erroneusSeqGuiDragFrom = nil;
                ~erroneusSeqGuiDragTo = nil;
                if(from.notNil and: { to.notNil } and: { from != to }, {
                    ~erroneusSeqGuiEdit.value({ |seq|
                        ~erroneusSeqMove.value(seq, seq[\steps][from][\id], to);
                    });
                }, { v.refresh; });
            });

            // Selected-step editor.
            StaticText(window, Rect(18, 358, 300, 22)).string_("Selected step").font_(Font.default.boldVariant);
            StaticText(window, Rect(18, 388, 120, 24)).string_("Tail (steps)");
            ~erroneusSeqGuiTailBox = NumberBox(window, Rect(98, 388, 60, 24))
                .clipLo_(0).clipHi_(16).step_(0.25).decimals_(2)
                .toolTip_("Keep playing past the region end for this many steps (0 = stop at the region end)")
                .action_({ |box|
                    var seq, step;
                    seq = ~erroneusSeqGuiSeq.value;
                    step = ~erroneusSeqGuiStep.value(seq);
                    if(step.notNil, { ~erroneusSeqSetTail.value(seq, step[\id], box.value, true); });
                });

            ~erroneusSeqGuiRollButton = Button(window, Rect(190, 386, 110, 28))
                .states_([["Roll off"], ["Roll on", Color.white, Color.new255(150, 90, 30)]])
                .toolTip_("Repeat the step faster than the step length")
                .action_({ |b|
                    var seq, step, defaults;
                    seq = ~erroneusSeqGuiSeq.value;
                    step = ~erroneusSeqGuiStep.value(seq);
                    if(step.notNil, {
                        if(b.value == 1, {
                            defaults = (seed: 0);
                            ~erroneusSeqGuiRollSpecs.do({ |row| defaults[row[0]] = row[3]; });
                            ~erroneusSeqSetRepeat.value(seq, step[\id], defaults);
                        }, {
                            ~erroneusSeqSetRepeat.value(seq, step[\id], nil);
                        });
                        ~erroneusSeqGuiRefresh.value;
                    });
                });

            ~erroneusSeqGuiRollSliders = List.new;
            ~erroneusSeqGuiRollLabels = List.new;
            ~erroneusSeqGuiRollSpecs.do({ |row, i|
                var x, y, slider, label;
                x = 18 + ((i % 4) * 226);
                y = 426 + ((i div: 4) * 34);
                StaticText(window, Rect(x, y, 90, 24)).string_(row[1]).font_(labelFont);
                slider = Slider(window, Rect(x + 90, y + 2, 90, 20))
                    .action_({ |s|
                        ~erroneusSeqGuiRollLabels[i].string_(row[2].map(s.value).round(0.01).asString);
                        ~erroneusSeqGuiSetRoll.value(true);
                    });
                label = StaticText(window, Rect(x + 184, y, 40, 24)).font_(labelFont);
                ~erroneusSeqGuiRollSliders.add(slider);
                ~erroneusSeqGuiRollLabels.add(label);
            });
            StaticText(window, Rect(18 + (3 * 226), 460, 90, 24)).string_("Seed").font_(labelFont);
            ~erroneusSeqGuiSeedBox = NumberBox(window, Rect(18 + (3 * 226) + 40, 462, 60, 22))
                .clipLo_(0).clipHi_(99999).step_(1).decimals_(0)
                .action_({ ~erroneusSeqGuiSetRoll.value(true); });
            ~erroneusSeqGuiDiceButton = Button(window, Rect(18 + (3 * 226) + 106, 460, 60, 26))
                .states_([["Reseed"]])
                .action_({
                    ~erroneusSeqGuiSeedBox.value_(100000.rand);
                    ~erroneusSeqGuiSetRoll.value(false);
                });

            StaticText(window, Rect(18, 500, 896, 36)).font_(labelFont).string_(
                "Click a step to edit it, drag to reorder. Regions come from Samples: select regions there and they appear here in file order. "
                ++ "Deleting a step whose region is still selected keeps it out until you restore it. Changes are undoable (Ctrl+Z / Ctrl+Y)."
            );

            window.view.keyDownAction_({ |view, char, mods, unicode, keycode, key|
                var seq;
                seq = ~erroneusSeqGuiSeq.value;
                case
                { ~erroneusPerformanceKey.value(char, mods, unicode, key, \keyboard) } { true }
                { (unicode == 127) or: { unicode == 8 } or: { key == 16777223 } or: { key == 16777219 } } {
                    if(~erroneusSeqGuiStep.value(seq).notNil, {
                        ~erroneusSeqGuiEdit.value({ |q|
                            ~erroneusSeqDelete.value(q, ~erroneusSeqGuiSelected);
                            ~erroneusSeqGuiSelected = nil;
                        });
                    });
                }
                { unicode == 26 } { ~erroneusSeqGuiEdit.value({ |q| ~erroneusSeqUndo.value(q); }); }
                { unicode == 25 } { ~erroneusSeqGuiEdit.value({ |q| ~erroneusSeqRedo.value(q); }); };
            });

            // Redraw the strip only when the playing step changes.
            ~erroneusSeqGuiLastSlot = nil;
            if(~erroneusSubscribePlayheads.notNil, {
                ~erroneusSubscribePlayheads.value(\sequencerStrip, { |index|
                    var slot;
                    if(index == ~erroneusSelectedTrack and: { ~erroneusSeqGuiStrip.notNil }, {
                        slot = ~erroneusSeqGuiPlayingSlot.value;
                        if(slot != ~erroneusSeqGuiLastSlot, {
                            ~erroneusSeqGuiLastSlot = slot;
                            ~erroneusSeqGuiStrip.refresh;
                        });
                    });
                });
            });
            // Follow the shared track selection.
            ~erroneusSubscribe.value(\seqPanel, { |key|
                if(key == \selectedTrack, {
                    ~erroneusSeqGuiSelected = nil;
                    ~erroneusRefreshLater.value(\seqPanel, { ~erroneusSeqGuiRefresh.value });
                });
            });
            window.onClose_({
                ~erroneusUnsubscribe.value(\seqPanel);
                if(~erroneusUnsubscribePlayheads.notNil, { ~erroneusUnsubscribePlayheads.value(\sequencerStrip); });
                ~erroneusSeqGuiWindow = nil;
                ~erroneusSeqGuiStrip = nil;
                ~erroneusSeqGuiDragFrom = nil;
                ~erroneusSeqGuiDragTo = nil;
            });
            ~erroneusSeqGuiRefresh.value;
            window.front;
        });
    });
};

if(~erroneusSeqGuiCompileOnly != true, {
    ~erroneusOpenSeqGUI.value;
});
)
