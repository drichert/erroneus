// Erroneus: consolidated main panel. All four tracks side by side, with
// master clock on top and buttons that open the Samples and Modulation dialogs.
// Values are read from the engine (~erroneusGet) and changed through the
// dispatcher (erroneus-control.scd); the panel redraws when any of them change.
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

// Every panel change goes through the dispatcher, tagged as this panel's.
~erroneusMainSet = { |trackIndex, key, value|
    ~erroneusDispatch.value(\set, [trackIndex, key, value], \mainPanel);
};

~erroneusMainTempoSpec = ~erroneusParamControlSpec.value(~erroneusParams[\bpm]).step_(0.1);

~erroneusMainRefreshTransport = {
    if(~erroneusMainTempoBox.notNil, {
        ~erroneusMainTempoBox.value_(~erroneusGet.value(\bpm));
        ~erroneusMainTempoSlider.value_(~erroneusMainTempoSpec.unmap(~erroneusGet.value(\bpm)));
        ~erroneusMainTransportButton.value_(1 - ~erroneusGet.value(\running));
    });
};

~erroneusMainRefreshGrainSync = {
    if(~erroneusMainGrainSyncMenus.notNil, {
        4.do({ |t|
            var division, synced;
            division = ~erroneusGet.value(\grainDivision, t);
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
        4.do({ |t| ~erroneusMainMuteButtons[t].value_(~erroneusGet.value(\mute, t)); });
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
            .action_({ |b| ~erroneusMainSet.value(t, ~erroneusInsertAddress.value(kind, spec[\key]), steps[b.value]); });
    }, {
        view = Knob(parent, Rect(rect.left + ((rect.width - 32) / 2), rect.top, 32, 32))
            .action_({ |k|
                var i;
                if(steps.notNil, {
                    i = (k.value * (steps.size - 1)).round.asInteger;
                    k.value_(i / (steps.size - 1));
                    ~erroneusMainSet.value(t, ~erroneusInsertAddress.value(kind, spec[\key]), steps[i]);
                }, {
                    ~erroneusMainSet.value(t, ~erroneusInsertAddress.value(kind, spec[\key]), spec[\spec].map(k.value));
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
        .action_({ |menu| ~erroneusMainSet.value(t, kind, modules[menu.value][\id]); });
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

// value_ does not trigger slider.action, so a refresh never sends stale
// values to a Synth.
~erroneusMainRefreshRow = { |t, row|
    var value = ~erroneusGet.value(row[0], t);
    if(row[0] == \amp, {
        row[1].value_(~erroneusLevelPosition.value(value));
        row[2].string_(~erroneusLevelLabel.value(value));
    }, {
        row[1].value_(row[3].unmap(value).clip(0.0, 1.0));
        row[2].string_(value.round(0.001).asString);
    });
};

~erroneusMainRefresh = {
    ~erroneusMainRefreshInserts.value;
    if(~erroneusMainRows.notNil, {
        4.do({ |t| ~erroneusMainRows[t].do({ |row| ~erroneusMainRefreshRow.value(t, row) }) });
        ~erroneusMainRefreshGrainSync.value;
        ~erroneusMainRefreshMute.value;
    });
};

// Redraw only what a change affects.
~erroneusMainOnChange = { |key, track|
    if(~erroneusMainWindow.notNil, {
        case
        { [\bpm, \running].includes(key) } { ~erroneusMainRefreshTransport.value }
        { key == \mute } { ~erroneusMainRefreshMute.value }
        { key == \grainDivision } { ~erroneusMainRefreshGrainSync.value }
        { ~erroneusInsertKinds.includes(key) or: { key.asString.includes($.) } } { ~erroneusMainRefreshInserts.value }
        { track.notNil and: { ~erroneusParamKeys.includes(key) } } {
            ~erroneusMainRows[track].do({ |row| if(row[0] == key, { ~erroneusMainRefreshRow.value(track, row) }) });
        };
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
                Rect(60, 45, masterX + 102, insertTop + ~erroneusMainInsertsHeight.value + 76)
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
                .action_({ |box| ~erroneusMainSet.value(nil, \bpm, box.value); });
            ~erroneusMainTempoSlider = Slider(window, Rect(left + 490, 16, 170, 20))
                .action_({ |widget| ~erroneusMainSet.value(nil, \bpm, ~erroneusMainTempoSpec.map(widget.value)); });
            ~erroneusMainTransportButton = Button(window, Rect(left + 670, 12, 110, 28))
                .states_([["Pause clock"], ["Resume clock"]])
                .action_({ |button| ~erroneusMainSet.value(nil, \running, 1 - button.value); });
            Button(window, Rect(left + 788, 12, 100, 28))
                .states_([["Reset clock"]])
                .action_({ ~erroneusDispatch.value(\resetClock, [], \mainPanel); });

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

            Button(window, Rect(window.bounds.width - left - 230, 12, 96, 28))
                .states_([["PANIC", Color.white, Color.new255(120, 20, 20)]])
                .toolTip_("Mute every track, stop sequencers and pause the clock (Esc)")
                .action_({ ~erroneusDispatch.value(\panic, [], \mainPanel); });
            Button(window, Rect(window.bounds.width - left - 130, 12, 130, 28))
                .states_([["SILENCE ALL", Color.white, Color.new255(170, 40, 40)]])
                .toolTip_("Set every track's level to zero")
                .action_({ 4.do({ |i| ~erroneusMainSet.value(i, \amp, 0) }); });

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
                syncMenu.action_({ |menu| ~erroneusMainSet.value(t, \grainDivision, ~erroneusClockDivisions[menu.value]); });
                syncStatus = StaticText(window, Rect(x + 138, topH + 30, 134, 24));
                syncStatus.font_(Font.default.copy.size_(10));
                ~erroneusMainGrainSyncMenus[t] = syncMenu;
                ~erroneusMainGrainSyncStatus[t] = syncStatus;

                Button(window, Rect(x, topH + 60, 132, 24))
                    .states_([["Reset track"]])
                    .action_({ ~erroneusDispatch.value(\resetTrack, [t], \mainPanel); });

                ~erroneusMainMuteButtons[t] = Button(window, Rect(x + 140, topH + 60, 132, 24))
                    .states_([["Mute"], ["Muted", Color.white, Color.new255(170, 40, 40)]])
                    .action_({ |button| ~erroneusMainSet.value(t, \mute, button.value); });
                ~erroneusMainRows[t].add(~erroneusLevelFader.value(
                    window, x + 58, meterY, meterHeight,
                    { |amp| ~erroneusMainSet.value(t, \amp, amp); }
                ));
                ~erroneusMainMeters[t] = ~erroneusStereoMeter.value(
                    window, x + 132, meterY, meterHeight, "Peak dBFS"
                );

                ~erroneusTrackParamSpecs.drop(1).do({ |entry, index|
                    var key, spec, y, slider, readout;
                    key = entry[\key];
                    spec = ~erroneusParamControlSpec.value(~erroneusParams[key]);
                    y = rowsTop + (index * rowH);
                    StaticText(window, Rect(x, y, 92, 22))
                        .string_(entry[\label])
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
                    ++ "PANIC mutes every track, stops sequencers and pauses the clock; SILENCE ALL sets every level to zero.\n"
                    ++ ~erroneusKeyHelp ++ "."
                );
            // MIDI controller and the controls waiting for pickup.
            ~erroneusMainMidiStatus = StaticText(window,
                Rect(left, insertTop + ~erroneusMainInsertsHeight.value + 50, window.bounds.width - (left * 2), 20));
            ~erroneusMidiStatusAction = { |text|
                ~erroneusMainMidiStatus !? { |view| if(view.isClosed.not, { view.string_(text) }) }
            };
            ~erroneusMainMidiStatus.string_(~erroneusMidiStatusText !? { |f| f.value } ? "");

            // Follow every change, from this panel or anywhere else: at once
            // in the GUI thread, otherwise once per AppClock tick per value.
            ~erroneusSubscribe.value(\mainPanel, { |key, track|
                var update = { ~erroneusMainOnChange.value(key, track) };
                if(update.canCallOS, update, { ~erroneusRefreshLater.value([\mainPanel, key, track], update) });
            });
            window.view.keyDownAction_({ |view, char, mods, unicode, keycode, key|
                if(~erroneusPerformanceKey.value(char, mods, unicode, key, \keyboard), { true }, { nil })
            });
            window.onClose_({
                ~erroneusUnsubscribe.value(\mainPanel);
                ~erroneusMidiStatusAction = nil;
                ~erroneusMidiStatusLast = nil;
                ~erroneusMainMidiStatus = nil;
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
