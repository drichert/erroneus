// Erroneus: minimal performance testing panel.
// Load erroneus-v0.scd first and wait for the four tracks to start.
// Then evaluate this entire file in SuperCollider IDE.
// For headless parser validation, set ~erroneusGuiCompileOnly = true first.

(
if(~erroneusLevelFader.isNil and: { thisProcess.nowExecutingPath.notNil }, {
    thisProcess.interpreter.executeFile(
        thisProcess.nowExecutingPath.dirname +/+ "erroneus-meter-gui.scd"
    );
});
~erroneusGuiSpecs = [
    // key, label, min, max, warp, initial
    [\amp,       "Level",        0.0,     1.0, \lin, 0.25],
    [\grainMix,  "Grain mix",    0.0,     1.0,  \lin, 0.8],
    [\density,   "Grains / sec", 0.0,    40.0,  \lin, 15.0],
    [\grainDur,  "Grain length", 0.018,   1.3,  \exp, 0.22],
    [\pitch,     "Grain pitch", -4.0,     4.0,  \lin, 1.0],
    [\position,  "Position",     0.0,     1.0,  \lin, 0.35],
    [\scanHz,    "Scan Hz",     -0.20,    0.20, \lin, 0.0],
    [\spray,     "Position drift", 0.0,   0.25, \lin, 0.025],
    [\ringMix,   "Resonance",    0.0,     1.0,  \lin, 0.35],
    [\root,      "Resonator Hz", 40.0, 1000.0,  \exp, 110.0],
    [\ringTime,  "Ring decay",   0.02,    0.8,  \exp, 0.15],
    [\drive,     "Drive",        0.0,     1.0,  \lin, 0.15],
    [\space,     "Reverb",       0.0,     1.0,  \lin, 0.35],
    [\feedback,  "Feedback",     0.0,    0.85,  \lin, 0.2],
    [\evolve,    "Random evolve", 0.0,    1.0,  \lin, 0.25]
];

~erroneusGuiMakeDefaults = { |trackIndex|
    var values;
    values = IdentityDictionary.new;
    ~erroneusGuiSpecs.do({ |entry| values[entry[0]] = entry[5] });
    values[\root] = [55.0, 80.0, 135.0, 220.0][trackIndex];
    values[\density] = [12.0, 16.0, 10.0, 19.0][trackIndex];
    values[\pitch] = [1.0, 0.5, 1.5, -0.75][trackIndex];
    values
};

~erroneusGuiSet = { |key, value|
    var trackIndex;
    trackIndex = ~erroneusGuiSelectedTrack;
    if(~erroneusTracks.notNil and: { ~erroneusTracks.size > trackIndex }, {
        ~erroneusGuiValues[trackIndex][key] = value;
        ~erroneusTracks[trackIndex].set(key, value);
    });
};

~erroneusGuiRefreshTransport = {
    if(~erroneusGuiTempoBox.notNil, {
        ~erroneusGuiTempoBox.value_(~erroneusBPM);
        ~erroneusGuiTransportButton.value_(1 - ~erroneusClockRunning);
    });
};

~erroneusGuiRefreshGrainSync = {
    var division, synced;
    if(~erroneusGuiGrainSyncMenu.notNil and: { ~erroneusTrackDivisions.notNil }, {
        division = ~erroneusTrackDivisions[~erroneusGuiSelectedTrack];
        synced = division > 0;
        ~erroneusGuiGrainSyncMenu.value_(~erroneusClockDivisions.indexOf(division));
        ~erroneusGuiRows.do({ |row| if(row[0] == \density, { row[1].enabled_(synced.not) }) });
        ~erroneusGuiGrainSyncStatus.string_(if(synced, { "Density bypassed: clock controls grain rate" }, { "Density controls random grain rate" }));
    });
};

~erroneusGuiRefreshMute = {
    if(~erroneusGuiMuteButton.notNil, {
        ~erroneusGuiMuteButton.value_(~erroneusTrackMutes[~erroneusGuiSelectedTrack]);
    });
};

~erroneusGuiRefresh = {
    var trackValues;
    trackValues = ~erroneusGuiValues[~erroneusGuiSelectedTrack];

    ~erroneusGuiRows.do({ |row|
        var value;
        value = trackValues[row[0]];
        // value_ does not trigger slider.action. Switching tracks must
        // never send stale values to the newly selected Synth.
        if(row[0] == \amp, {
            row[1].value_(~erroneusLevelPosition.value(value));
            row[2].string_(~erroneusLevelLabel.value(value));
        }, {
            row[1].value_(row[3].unmap(value).clip(0.0, 1.0));
            row[2].string_(value.round(0.001).asString);
        });
    });
    ~erroneusGuiRefreshGrainSync.value;
    ~erroneusGuiRefreshMute.value;
    if(~erroneusGuiMeters.notNil, {
        ~erroneusUpdateStereoMeter.value(~erroneusGuiMeters[0], ~erroneusMeterValues[~erroneusGuiSelectedTrack]);
    });
};

~erroneusOpenGUI = {
    var window, trackSelector, resetButton;
    var silenceButton, title, footer, rows, rowFactory, syncMenu, syncStatus;
    var tempoBox, transportButton;

    if(~erroneusLevelFader.isNil, {
        "Evaluate erroneus-meter-gui.scd before opening the track panel.".warn;
    }, {
    if(~erroneusTracks.isNil or: { ~erroneusTracks.size != 4 }, {
        "Start erroneus-v0.scd and wait for all four tracks before opening the GUI.".warn;
    }, {
        if(~erroneusGuiWindow.notNil, {
            ~erroneusGuiWindow.front;
        }, {
            if(~erroneusGuiValues.isNil, {
                ~erroneusGuiValues = Array.fill(4, { |i|
                    ~erroneusGuiMakeDefaults.value(i)
                });
            });
            ~erroneusGuiSelectedTrack = 0;
            rows = List.new;

            window = Window("Erroneus | Control Fluidity Lab", Rect(160, 45, 790, 750));
            ~erroneusGuiWindow = window;

            title = StaticText(window, Rect(18, 12, 740, 22));
            title.string_("ERRONEUS  |  sound-shaping controls");
            title.font_(Font.default.boldVariant);

            StaticText(window, Rect(18, 42, 125, 24)).string_("Master BPM");
            tempoBox = NumberBox(window, Rect(153, 42, 100, 24));
            tempoBox.clipLo_(30).clipHi_(300).step_(0.1).decimals_(1);
            tempoBox.action_({ |box| ~erroneusSetTempo.value(box.value); });
            transportButton = Button(window, Rect(265, 42, 130, 24));
            transportButton.states_([["Pause clock"], ["Resume clock"]]);
            transportButton.action_({ |button| ~erroneusSetClockRunning.value(1 - button.value); });
            Button(window, Rect(405, 42, 130, 24))
                .states_([["Reset clock"]])
                .action_({ ~erroneusResetClock.value; });
            ~erroneusGuiTempoBox = tempoBox;
            ~erroneusGuiTransportButton = transportButton;

            StaticText(window, Rect(18, 77, 56, 24)).string_("Track");
            trackSelector = PopUpMenu(window, Rect(77, 77, 130, 24));
            trackSelector.items_(["Track 1", "Track 2", "Track 3", "Track 4"]);
            trackSelector.value_(0);

            resetButton = Button(window, Rect(218, 77, 112, 24));
            resetButton.states_([["Reset track"]]);
            resetButton.action_({
                var i;
                i = ~erroneusGuiSelectedTrack;
                ~erroneusGuiValues[i] = ~erroneusGuiMakeDefaults.value(i);
                ~erroneusGuiValues[i].keysValuesDo({ |key, value|
                    ~erroneusTracks[i].set(key, value);
                });
                ~erroneusTracks[i].set(\freeze, 0);
                ~erroneusSetTrackDivision.value(i, 0);
                ~erroneusGuiRefresh.value;
            });

            ~erroneusGuiMuteButton = Button(window, Rect(340, 77, 112, 24))
                .states_([["Mute"], ["Muted", Color.white, Color.new255(170, 40, 40)]])
                .action_({ |button|
                    ~erroneusSetTrackMute.value(~erroneusGuiSelectedTrack, button.value);
                });

            silenceButton = Button(window, Rect(663, 77, 110, 24));
            silenceButton.states_([["SILENCE ALL"]]);
            silenceButton.action_({
                4.do({ |i|
                    ~erroneusGuiValues[i][\amp] = 0;
                    ~erroneusGuiValues[i][\feedback] = 0;
                    ~erroneusTracks[i].set(\amp, 0, \feedback, 0);
                });
                ~erroneusGuiRefresh.value;
            });

            StaticText(window, Rect(18, 108, 125, 24)).string_("Grain sync");
            syncMenu = PopUpMenu(window, Rect(153, 108, 190, 24));
            syncMenu.items_(["Free (Dust)", "1/4 - quarter", "1/8 - eighth", "1/16 - sixteenth", "1/32", "1/64"]);
            syncMenu.action_({ |menu|
                ~erroneusSetTrackDivision.value(~erroneusGuiSelectedTrack, ~erroneusClockDivisions[menu.value]);
                ~erroneusGuiRefreshGrainSync.value;
            });
            syncStatus = StaticText(window, Rect(355, 108, 410, 24));
            ~erroneusGuiGrainSyncMenu = syncMenu;
            ~erroneusGuiGrainSyncStatus = syncStatus;

            rows.add(~erroneusLevelFader.value(window, 18, 174, 190,
                { |amp| ~erroneusGuiSet.value(\amp, amp); }
            ));
            ~erroneusGuiMeters = [
                ~erroneusStereoMeter.value(window, 84, 174, 190, "Peak dBFS"),
                ~erroneusStereoMeter.value(window, 38, 425, 175, "Master dBFS")
            ];
            ~erroneusSubscribeMeters.value(\track, { |index, peaks|
                if(index == 4, {
                    ~erroneusUpdateStereoMeter.value(~erroneusGuiMeters[1], peaks);
                }, {
                    if(index == ~erroneusGuiSelectedTrack, {
                        ~erroneusUpdateStereoMeter.value(~erroneusGuiMeters[0], peaks);
                    });
                });
            });

            rowFactory = { |entry, index|
                var key, spec, y, label, slider, readout;
                key = entry[0];
                spec = ControlSpec.new(entry[2], entry[3], entry[4]);
                y = 150 + (index * 30);
                label = StaticText(window, Rect(178, y, 132, 24));
                label.string_(entry[1]);
                slider = Slider(window, Rect(313, y + 2, 348, 20));
                readout = StaticText(window, Rect(673, y, 95, 24));
                slider.action_({ |widget|
                    var value;
                    value = spec.map(widget.value);
                    ~erroneusGuiSet.value(key, value);
                    readout.string_(value.round(0.001).asString);
                });
                rows.add([key, slider, readout, spec]);
            };
            ~erroneusGuiSpecs.copyRange(1, 14).do({ |entry, index|
                rowFactory.value(entry, index);
            });

            footer = StaticText(window, Rect(18, 661, 755, 61));
            footer.string_(
                "Position = absolute location in the loaded file / capture buffer.\n"
                ++ "Scan Hz 0 holds that position.\n"
                ++ "SILENCE ALL mutes every track; values here reflect panel changes only."
            );

            ~erroneusGuiRows = rows;

            trackSelector.action_({ |widget|
                ~erroneusGuiSelectedTrack = widget.value;
                ~erroneusGuiRefresh.value;
            });
            window.onClose_({
                ~erroneusUnsubscribeMeters.value(\track);
                ~erroneusGuiMeters = nil;
                ~erroneusGuiMuteButton = nil;
                ~erroneusGuiWindow = nil;
                ~erroneusGuiRows = nil;
                ~erroneusGuiTempoBox = nil;
                ~erroneusGuiTransportButton = nil;
                ~erroneusGuiGrainSyncMenu = nil;
                ~erroneusGuiGrainSyncStatus = nil;
            });
            ~erroneusGuiRefresh.value;
            ~erroneusGuiRefreshTransport.value;
            window.front;
        });
    });
    });
};

if(~erroneusGuiCompileOnly != true, {
    ~erroneusOpenGUI.value;
});
)
