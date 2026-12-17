// Erroneus: consolidated main panel. All four tracks side by side, with
// master clock on top and buttons that open the Samples and Modulation dialogs.
// Standalone: has its own state (~erroneusMain*), independent of erroneus-gui.scd.
// Start erroneus-v0.scd first. For headless parsing: ~erroneusMainGuiCompileOnly = true.

(
if(~erroneusLevelFader.isNil and: { thisProcess.nowExecutingPath.notNil }, {
    thisProcess.interpreter.executeFile(
        thisProcess.nowExecutingPath.dirname +/+ "erroneus-meter-gui.scd"
    );
});
// Load the dialog modules (Samples, Modulation, Sequencer) from this file's folder
// if they are not loaded yet, without opening them. Evaluate this file from a
// saved document so its folder is known; otherwise evaluate those files directly.
~erroneusMainLoadModule = { |openFunc, file, flagName|
    var dir, saved;
    if(openFunc.isNil, {
        dir = thisProcess.nowExecutingPath;
        if(dir.isNil, {
            ("Cannot locate " ++ file ++ " (save and evaluate this file from the IDE, or evaluate " ++ file ++ " directly).").warn;
        }, {
            saved = currentEnvironment[flagName];
            currentEnvironment[flagName] = true;
            try({ thisProcess.interpreter.executeFile(dir.dirname +/+ file); }, { |e|
                ("Could not load " ++ file ++ ": " ++ e.errorString).warn;
            });
            currentEnvironment[flagName] = saved;
        });
    });
};
~erroneusMainLoadModule.value(~erroneusOpenSampleGUI, "erroneus-sample-gui.scd", \erroneusSampleGuiCompileOnly);
~erroneusMainLoadModule.value(~erroneusOpenModGUI, "erroneus-mod-gui.scd", \erroneusModGuiCompileOnly);
~erroneusMainLoadModule.value(~erroneusOpenSeqGUI, "erroneus-sequence-gui.scd", \erroneusSeqGuiCompileOnly);
~erroneusMainLoadModule.value(~erroneusSaveProject, "erroneus-project.scd", \erroneusProjectCompileOnly);

~erroneusMainTitle = {
    "Erroneus | Main" ++ if(~erroneusProjectPath.notNil, {
        " | " ++ PathName(~erroneusProjectPath).fileNameWithoutExtension
    }, { "" })
};
~erroneusMainRefreshTitle = {
    if(~erroneusMainWindow.notNil, { ~erroneusMainWindow.name = ~erroneusMainTitle.value; });
};

// Open a dialog by name; say so when it is unavailable instead of doing nothing.
~erroneusMainOpenDialog = { |openFunc, name|
    if(openFunc.isNil, {
        (name ++ " window is not loaded. Evaluate its .scd file once, or re-evaluate erroneus-main-gui.scd from a saved document.").warn;
    }, { openFunc.value; });
};

~erroneusMainSpecs = [
    // key, label, min, max, warp, initial
    [\amp,       "Level",        0.0,     1.0, \lin, 0.25],
    [\grainMix,  "Grain mix",    0.0,     1.0,  \lin, 0.8],
    [\density,   "Grains / sec", 0.0,    40.0,  \lin, 15.0],
    [\grainDur,  "Grain length", 0.018,   1.3,  \exp, 0.22],
    [\pitch,     "Grain pitch", -4.0,     4.0,  \lin, 1.0],
    [\position,  "Position",     0.0,     1.0,  \lin, 0.35],
    [\scanHz,    "Scan Hz",     -0.20,    0.20, \lin, 0.0],
    [\spray,     "Position drift", 0.0,   0.25, \lin, 0.0],
    [\ringMix,   "Resonance",    0.0,     1.0,  \lin, 0.0],
    [\root,      "Resonator Hz", 40.0, 1000.0,  \exp, 110.0],
    [\ringTime,  "Ring decay",   0.02,    0.8,  \exp, 0.15],
    [\drive,     "Drive",        0.0,     1.0,  \lin, 0.0],
    [\space,     "Reverb",       0.0,     1.0,  \lin, 0.0],
    [\evolve,    "Random evolve", 0.0,    1.0,  \lin, 0.0]
];

~erroneusMainMakeDefaults = { |trackIndex|
    var values;
    values = IdentityDictionary.new;
    ~erroneusMainSpecs.do({ |entry| values[entry[0]] = entry[5] });
    values[\root] = [55.0, 80.0, 135.0, 220.0][trackIndex];
    values[\density] = [12.0, 16.0, 10.0, 19.0][trackIndex];
    values[\pitch] = [1.0, 0.5, 1.5, -0.75][trackIndex];
    values
};

// Onset snap: with ~erroneusSnapOnsets[t] on and a ready waveform, Position
// (grains) and startOffset (stem/retrigger playback start) land on the nearest
// onset, and Position drift jumps between onsets instead of sliding. The
// slider keeps the raw value; the synth gets the snapped one.
~erroneusSnapOnsets = Array.fill(4, false);
~erroneusSnappedFraction = { |trackIndex, fraction|
    var entry, onsets;
    entry = if(~erroneusWaveforms.notNil, { ~erroneusWaveforms[trackIndex] });
    if(~erroneusSnapOnsets[trackIndex] and: { entry.notNil and: { entry[\status] == \ready } }, {
        onsets = [0] ++ entry[\onsets];
        (onsets.minItem({ |f| (f - (fraction * entry[\frames])).abs }) / entry[\frames])
    }, { fraction })
};
// Position drift snaps on the server: the track gets the onset table and
// driftSnap while snap is on and the waveform is ready.
~erroneusPushDriftSnap = { |trackIndex|
    var entry, table;
    entry = if(~erroneusWaveforms.notNil, { ~erroneusWaveforms[trackIndex] });
    if(~erroneusSnapOnsets[trackIndex] and: { entry.notNil and: { entry[\status] == \ready } }
        and: { ~erroneusOnsetBuffers.notNil } and: { ~erroneusOnsetTable.notNil }, {
        table = ~erroneusOnsetTable.value(entry[\onsets], entry[\frames]);
        Server.default.makeBundle(nil, {
            ~erroneusOnsetBuffers[trackIndex].setn(0, table[1]);
            ~erroneusTracks[trackIndex].set(\onsetCount, table[0].size, \driftSnap, 1);
        });
    }, {
        ~erroneusTracks[trackIndex].set(\driftSnap, 0);
    });
};
~erroneusApplySnap = { |trackIndex|
    var raw, snapped;
    if(~erroneusTracks.notNil and: { ~erroneusTracks.size > trackIndex }, {
        raw = ~erroneusMainValues[trackIndex][\position];
        snapped = ~erroneusSnappedFraction.value(trackIndex, raw);
        ~erroneusTracks[trackIndex].set(\position, snapped,
            \startOffset, if(~erroneusSnapOnsets[trackIndex], snapped, 0));
        ~erroneusPushDriftSnap.value(trackIndex);
    });
};

~erroneusMainSet = { |trackIndex, key, value|
    if(~erroneusTracks.notNil and: { ~erroneusTracks.size > trackIndex }, {
        ~erroneusMainValues[trackIndex][key] = value;
        if(key == \position, {
            // The store keeps the raw position; the synth gets the snapped one.
            ~erroneusRecordParam.value(trackIndex, key, value);
            ~erroneusApplySnap.value(trackIndex);
        }, {
            ~erroneusSetParam.value(trackIndex, key, value);
        });
    });
};

~erroneusMainTempoSpec = ControlSpec.new(30, 300, \lin, 0.1);

~erroneusMainRefreshTransport = {
    if(~erroneusMainTempoBox.notNil, {
        ~erroneusMainTempoBox.value_(~erroneusBPM);
        ~erroneusMainTempoSlider.value_(~erroneusMainTempoSpec.unmap(~erroneusBPM));
        ~erroneusMainTransportButton.value_(1 - ~erroneusClockRunning);
    });
};

~erroneusMainRefreshGrainSync = {
    if(~erroneusMainGrainSyncMenus.notNil and: { ~erroneusTrackDivisions.notNil }, {
        4.do({ |t|
            var division, synced;
            division = ~erroneusTrackDivisions[t];
            synced = division > 0;
            ~erroneusMainGrainSyncMenus[t].value_(~erroneusClockDivisions.indexOf(division));
            // The density row is disabled; the clock owns grain rate while synced.
            ~erroneusMainRows[t].do({ |row| if(row[0] == \density, { row[1].enabled_(synced.not) }) });
            ~erroneusMainGrainSyncStatus[t].string_(if(synced, { "clock sets grain rate" }, { "density sets grain rate" }));
        });
    });
};

~erroneusMainRefreshMute = {
    if(~erroneusMainMuteButtons.notNil, {
        4.do({ |t| ~erroneusMainMuteButtons[t].value_(~erroneusTrackMutes[t]); });
    });
};

// ---- Insert slot boxes (filter, EQ) ----
// One tinted box per slot and track column. The header holds the module
// menu and the module's switches; below it one column per band, drawn from
// the module's parameter metadata: a knob with a readout (stepped knobs click
// between steps), or a button for named steps. A box is rebuilt when its
// track's module changes; values are read from the engine's insert store,
// not cached here.
~erroneusMainInsertLook = (
    filter: (color: Color.new255(232, 220, 204), height: 104, labelW: 40),
    eq: (color: Color.new255(206, 220, 236), height: 182, labelW: 24)
);
~erroneusMainInsertsHeight = {
    ~erroneusInsertKinds.collect({ |k| ~erroneusMainInsertLook[k][\height] + 6 }).sum
};

~erroneusMainInsertReadout = { |spec, value|
    spec[\format] !? { |f| f.value(value) } ?? { value.asString }
};

// Widget for one parameter: [key, view, readout or nil, spec].
~erroneusMainInsertWidget = { |parent, kind, t, spec, rect|
    var steps = spec[\steps], view, readout;
    if(spec[\names].notNil, {
        view = Button(parent, rect.copy.height_(20))
            .states_(spec[\names].collect({ |n| [n] }))
            .font_(Font.default.copy.size_(10))
            .action_({ |b| ~erroneusSetInsertParam.value(kind, t, spec[\key], steps[b.value]); });
    }, {
        view = Knob(parent, Rect(rect.left + ((rect.width - 32) / 2), rect.top, 32, 32))
            .action_({ |k|
                var i;
                if(steps.notNil, {
                    i = (k.value * (steps.size - 1)).round.asInteger;
                    k.value_(i / (steps.size - 1));
                    ~erroneusSetInsertParam.value(kind, t, spec[\key], steps[i]);
                }, {
                    ~erroneusSetInsertParam.value(kind, t, spec[\key], spec[\spec].map(k.value));
                });
            });
        readout = StaticText(parent, Rect(rect.left, rect.top + 32, rect.width, 14))
            .align_(\center).font_(Font.default.copy.size_(10));
    });
    [spec[\key], view, readout, spec]
};

~erroneusMainBuildInsert = { |kind, t|
    var box, slot, module, modules, look, inner, bandW, widgets, x;
    box = ~erroneusMainInsertBoxes[kind][t];
    box.children.do(_.remove);
    slot = ~erroneusInsertSlot.value(kind);
    look = ~erroneusMainInsertLook[kind];
    modules = ~erroneusInsertModules.value(kind);
    module = ~erroneusInsertModule.value(kind, ~erroneusInsertStates[kind][t][\module]);
    widgets = List.new;
    StaticText(box, Rect(6, 4, look[\labelW], 22)).string_(slot[\label]).font_(Font.default.boldVariant);
    x = look[\labelW] + 8;
    PopUpMenu(box, Rect(x, 4, 120, 22))
        .items_(modules.collect(_[\name]))
        .value_(modules.indexOf(module))
        .action_({ |menu| ~erroneusSetInsertModule.value(kind, t, modules[menu.value][\id]); });
    x = x + 126;
    module[\switches].do({ |key|
        var w = (box.bounds.width - x - 4).min(70);
        widgets.add(~erroneusMainInsertWidget.value(box, kind, t,
            ~erroneusInsertParamSpec.value(kind, module[\id], key), Rect(x, 5, w, 20)));
        x = x + w + 4;
    });
    if(module[\bands].isEmpty, {
        StaticText(box, Rect(8, 34, box.bounds.width - 16, 22))
            .string_("No " ++ slot[\label].toLower ++ " on this track.").font_(Font.default.copy.size_(11));
    });
    inner = box.bounds.width - 8;
    bandW = inner / module[\bands].size.max(1);
    module[\bands].do({ |band, b|
        var bx = 4 + (b * bandW), y = 32;
        StaticText(box, Rect(bx, y, bandW, 16)).string_(band[\label]).align_(\center)
            .font_(Font.default.boldVariant.size_(11));
        y = y + 18;
        band[\keys].do({ |key|
            var spec = ~erroneusInsertParamSpec.value(kind, module[\id], key);
            widgets.add(~erroneusMainInsertWidget.value(box, kind, t, spec, Rect(bx + 3, y, bandW - 6, 48)));
            y = y + if(spec[\names].notNil, 24, 50);
        });
    });
    ~erroneusMainInsertWidgets[kind][t] = widgets;
    ~erroneusMainInsertBuiltFor[kind][t] = module[\id];
};

~erroneusMainRefreshInserts = {
    if(~erroneusMainInsertBoxes.notNil, {
        ~erroneusInsertKinds.do({ |kind|
            4.do({ |t|
                var state = ~erroneusInsertStates[kind][t], values;
                if(~erroneusMainInsertBuiltFor[kind][t] != state[\module], { ~erroneusMainBuildInsert.value(kind, t); });
                values = state[\settings][state[\module]];
                ~erroneusMainInsertWidgets[kind][t].do({ |w|
                    var spec = w[3], steps = spec[\steps], value = values[w[0]], i;
                    if(steps.notNil, { i = steps.indexOf(value) ? 0 });
                    case
                    { spec[\names].notNil } { w[1].value_(i) }
                    { steps.notNil } { w[1].value_(i / (steps.size - 1)) }
                    { w[1].value_(spec[\spec].unmap(value)) };
                    w[2] !? { |r| r.string_(~erroneusMainInsertReadout.value(spec, value)) };
                });
            });
        });
    });
};

~erroneusMainRefresh = {
    ~erroneusMainRefreshInserts.value;
    if(~erroneusMainRows.notNil, {
        4.do({ |t|
            var trackValues;
            trackValues = ~erroneusMainValues[t];
            ~erroneusMainRows[t].do({ |row|
                var value;
                value = trackValues[row[0]];
                // value_ does not trigger slider.action, so a refresh never
                // sends stale values to a Synth.
                if(row[0] == \amp, {
                    row[1].value_(~erroneusLevelPosition.value(value));
                    row[2].string_(~erroneusLevelLabel.value(value));
                }, {
                    row[1].value_(row[3].unmap(value).clip(0.0, 1.0));
                    row[2].string_(value.round(0.001).asString);
                });
            });
        });
        ~erroneusMainRefreshGrainSync.value;
        ~erroneusMainRefreshMute.value;
    });
};

~erroneusOpenMainGUI = {
    var window, colW, colGap, left, topH, rowH, rowsTop, meterY, meterHeight, masterX, insertTop;

    if(~erroneusLevelFader.isNil, {
        "Evaluate erroneus-meter-gui.scd before opening the main panel.".warn;
    }, {
    if(~erroneusTracks.isNil or: { ~erroneusTracks.size != 4 }, {
        "Start erroneus-v0.scd and wait for all four tracks before opening the GUI.".warn;
    }, {
        if(~erroneusMainWindow.notNil, {
            ~erroneusMainWindow.front;
        }, {
            if(~erroneusMainValues.isNil, {
                ~erroneusMainValues = Array.fill(4, { |i|
                    ~erroneusMainMakeDefaults.value(i)
                });
            });
            colW = 272;
            colGap = 8;
            left = 12;
            topH = 52;
            rowH = 22;
            meterY = topH + 116;
            meterHeight = 124;
            rowsTop = meterY + meterHeight + 34;
            masterX = left + (4 * (colW + colGap));
            insertTop = rowsTop + (rowH * 13) + 8;

            window = Window(
                ~erroneusMainTitle.value,
                Rect(60, 45, masterX + 102, insertTop + ~erroneusMainInsertsHeight.value + 56)
            );
            ~erroneusMainWindow = window;

            // Top bar: dialogs, master clock, global actions.
            Button(window, Rect(left, 12, 100, 28))
                .states_([["Samples..."]])
                .action_({ ~erroneusMainOpenDialog.value(~erroneusOpenSampleGUI, "Samples"); });
            Button(window, Rect(left + 104, 12, 100, 28))
                .states_([["Modulation..."]])
                .action_({ ~erroneusMainOpenDialog.value(~erroneusOpenModGUI, "Modulation"); });
            Button(window, Rect(left + 208, 12, 100, 28))
                .states_([["Sequencer..."]])
                .action_({ ~erroneusMainOpenDialog.value(~erroneusOpenSeqGUI, "Sequencer"); });

            StaticText(window, Rect(left + 330, 14, 80, 24)).string_("Master BPM");
            ~erroneusMainTempoBox = NumberBox(window, Rect(left + 412, 14, 70, 24))
                .clipLo_(30).clipHi_(300).step_(0.1).decimals_(1)
                .action_({ |box|
                    ~erroneusSetTempo.value(box.value);
                    ~erroneusMainRefreshTransport.value;
                });
            ~erroneusMainTempoSlider = Slider(window, Rect(left + 490, 16, 170, 20))
                .action_({ |widget|
                    var bpm;
                    bpm = ~erroneusMainTempoSpec.map(widget.value);
                    ~erroneusSetTempo.value(bpm);
                    ~erroneusMainTempoBox.value_(bpm);
                });
            ~erroneusMainTransportButton = Button(window, Rect(left + 670, 12, 110, 28))
                .states_([["Pause clock"], ["Resume clock"]])
                .action_({ |button| ~erroneusSetClockRunning.value(1 - button.value); });
            Button(window, Rect(left + 788, 12, 100, 28))
                .states_([["Reset clock"]])
                .action_({ ~erroneusResetClock.value; });

            // Whole-project files (erroneus-project.scd).
            Button(window, Rect(left + 900, 12, 86, 28))
                .states_([["Open..."]])
                .toolTip_("Open a saved project: samples, settings, markers and sequences")
                .action_({
                    if(~erroneusLoadProject.isNil, {
                        "Project files need erroneus-project.scd: evaluate it once, or re-evaluate erroneus-main-gui.scd from a saved document.".warn;
                    }, {
                        Dialog.openPanel({ |path| ~erroneusLoadProject.value(path); });
                    });
                });
            Button(window, Rect(left + 990, 12, 86, 28))
                .states_([["Save..."]])
                .toolTip_("Save the whole project to a file")
                .action_({
                    if(~erroneusSaveProject.isNil, {
                        "Project files need erroneus-project.scd: evaluate it once, or re-evaluate erroneus-main-gui.scd from a saved document.".warn;
                    }, {
                        Dialog.savePanel({ |path|
                            ~erroneusSaveProject.value(path);
                            ~erroneusMainRefreshTitle.value;
                        });
                    });
                });

            Button(window, Rect(window.bounds.width - left - 130, 12, 130, 28))
                .states_([["SILENCE ALL", Color.white, Color.new255(170, 40, 40)]])
                .action_({
                    4.do({ |i|
                        ~erroneusMainValues[i][\amp] = 0;
                        ~erroneusSetParam.value(i, \amp, 0);
                    });
                    ~erroneusMainRefresh.value;
                });

            ~erroneusMainRows = Array.fill(4, { List.new });
            ~erroneusMainMuteButtons = Array.newClear(4);
            ~erroneusMainMeters = Array.newClear(5);
            ~erroneusMainGrainSyncMenus = Array.newClear(4);
            ~erroneusMainGrainSyncStatus = Array.newClear(4);
            ~erroneusMainInsertBoxes = IdentityDictionary.new;
            ~erroneusMainInsertWidgets = IdentityDictionary.new;
            ~erroneusMainInsertBuiltFor = IdentityDictionary.new;
            ~erroneusInsertKinds.do({ |kind|
                ~erroneusMainInsertBoxes[kind] = Array.newClear(4);
                ~erroneusMainInsertWidgets[kind] = Array.fill(4, { [] });
                ~erroneusMainInsertBuiltFor[kind] = Array.newClear(4);
            });

            4.do({ |t|
                var x, header, syncMenu, syncStatus;
                x = left + (t * (colW + colGap));

                header = StaticText(window, Rect(x, topH + 4, colW, 22));
                header.string_("TRACK " ++ (t + 1));
                header.font_(Font.default.boldVariant);

                syncMenu = PopUpMenu(window, Rect(x, topH + 30, 132, 24));
                syncMenu.items_(["Free (Dust)", "1/4 - quarter", "1/8 - eighth", "1/16 - sixteenth", "1/32", "1/64"]);
                syncMenu.action_({ |menu|
                    ~erroneusSetTrackDivision.value(t, ~erroneusClockDivisions[menu.value]);
                    ~erroneusMainRefreshGrainSync.value;
                });
                syncStatus = StaticText(window, Rect(x + 138, topH + 30, 134, 24));
                syncStatus.font_(Font.default.copy.size_(10));
                ~erroneusMainGrainSyncMenus[t] = syncMenu;
                ~erroneusMainGrainSyncStatus[t] = syncStatus;

                Button(window, Rect(x, topH + 60, 132, 24))
                    .states_([["Reset track"]])
                    .action_({
                        ~erroneusMainValues[t] = ~erroneusMainMakeDefaults.value(t);
                        ~erroneusMainValues[t].keysValuesDo({ |key, value|
                            ~erroneusSetParam.value(t, key, value);
                        });
                        ~erroneusSetTrackDivision.value(t, 0);
                        ~erroneusInsertKinds.do({ |kind| ~erroneusResetInsert.value(kind, t); });
                        ~erroneusMainRefresh.value;
                    });

                ~erroneusMainMuteButtons[t] = Button(window, Rect(x + 140, topH + 60, 132, 24))
                    .states_([["Mute"], ["Muted", Color.white, Color.new255(170, 40, 40)]])
                    .action_({ |button| ~erroneusSetTrackMute.value(t, button.value); });
                ~erroneusMainRows[t].add(~erroneusLevelFader.value(
                    window, x + 58, meterY, meterHeight,
                    { |amp| ~erroneusMainSet.value(t, \amp, amp); }
                ));
                ~erroneusMainMeters[t] = ~erroneusStereoMeter.value(
                    window, x + 132, meterY, meterHeight, "Peak dBFS"
                );

                ~erroneusMainSpecs.copyRange(1, 13).do({ |entry, index|
                    var key, spec, y, slider, readout;
                    key = entry[0];
                    spec = ControlSpec.new(entry[2], entry[3], entry[4]);
                    y = rowsTop + (index * rowH);
                    StaticText(window, Rect(x, y, 92, 22))
                        .string_(entry[1])
                        .font_(Font.default.copy.size_(11));
                    slider = Slider(window, Rect(x + 94, y + 2, 126, 18));
                    readout = StaticText(window, Rect(x + 224, y, 48, 22));
                    readout.font_(Font.default.copy.size_(11));
                    slider.action_({ |widget|
                        var value;
                        value = spec.map(widget.value);
                        ~erroneusMainSet.value(t, key, value);
                        readout.string_(value.round(0.001).asString);
                    });
                    ~erroneusMainRows[t].add([key, slider, readout, spec]);
                });

                {
                    var y = insertTop;
                    ~erroneusInsertKinds.do({ |kind|
                        var look = ~erroneusMainInsertLook[kind];
                        ~erroneusMainInsertBoxes[kind][t] = CompositeView(window, Rect(x, y, colW, look[\height]))
                            .background_(look[\color]);
                        y = y + look[\height] + 6;
                    });
                }.value;
            });

            StaticText(window, Rect(masterX, topH + 4, 98, 22))
                .string_("MASTER").font_(Font.default.boldVariant);
            // Autosave (erroneus-project.scd): open a recovery file, or turn it off.
            Button(window, Rect(masterX, topH + 30, 98, 24))
                .states_([["Recover..."]])
                .toolTip_("Open an autosaved project (crash recovery)")
                .action_({
                    if(~erroneusRecoverAutosave.isNil, {
                        "Autosave needs erroneus-project.scd: evaluate it once, or re-evaluate erroneus-main-gui.scd from a saved document.".warn;
                    }, {
                        File.mkdir(~erroneusAutosaveDir);
                        Dialog.openPanel({ |path| ~erroneusRecoverAutosave.value(path); }, nil, false, ~erroneusAutosaveDir);
                    });
                });
            Button(window, Rect(masterX, topH + 60, 98, 24))
                .states_([["Autosave on"], ["Autosave off", Color.white, Color.new255(170, 40, 40)]])
                .value_((~erroneusAutosaveEnabled == false).binaryValue)
                .toolTip_("Every " ++ (~erroneusAutosaveInterval ? 30) ++ " s, write unsaved changes to a recovery file (never to your project file)")
                .action_({ |button| ~erroneusAutosaveEnabled = button.value == 0; });
            ~erroneusMainMeters[4] = ~erroneusStereoMeter.value(
                window, masterX + 6, meterY, meterHeight, "Peak dBFS"
            );
            ~erroneusSubscribeMeters.value(\main, { |index, peaks|
                ~erroneusUpdateStereoMeter.value(~erroneusMainMeters[index], peaks);
            });

            StaticText(window, Rect(left, insertTop + ~erroneusMainInsertsHeight.value + 2, window.bounds.width - (left * 2), 46))
                .string_(
                    "Position = absolute location in the loaded file. "
                    ++ "Scan Hz 0 holds that position.\n"
                    ++ "SILENCE ALL mutes every track; values here reflect panel changes only."
                );

            window.onClose_({
                ~erroneusUnsubscribeMeters.value(\main);
                ~erroneusMainMeters = nil;
                ~erroneusMainMuteButtons = nil;
                ~erroneusMainWindow = nil;
                ~erroneusMainRows = nil;
                ~erroneusMainTempoBox = nil;
                ~erroneusMainTempoSlider = nil;
                ~erroneusMainTransportButton = nil;
                ~erroneusMainGrainSyncMenus = nil;
                ~erroneusMainGrainSyncStatus = nil;
                ~erroneusMainInsertBoxes = nil;
                ~erroneusMainInsertWidgets = nil;
                ~erroneusMainInsertBuiltFor = nil;
            });
            ~erroneusMainRefresh.value;
            ~erroneusMainRefreshTransport.value;
            window.front;
        });
    });
    });
};

if(~erroneusMainGuiCompileOnly != true, {
    ~erroneusOpenMainGUI.value;
});
)
