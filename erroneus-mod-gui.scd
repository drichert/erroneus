// Erroneus modulation lab: four modulators and four envelopes per selected track.
// Start erroneus-v0.scd first. Evaluate this file in the IDE to open the GUI.
// For headless syntax checking: ~erroneusModGuiCompileOnly = true.

(
~erroneusModWaveNames = [
    "Sine", "Triangle", "Stepped random", "Smooth random", "Pulse envelope"
];

// Destination names and their range settings come from the engine
// (~erroneusModDestinations in erroneus-v0.scd); ID 0 is Off.
~erroneusModTargetNames = ["Off"] ++ ~erroneusModDestinations.collect(_[\name]);

~erroneusEnvTriggerNames = ["Clock", "Free (Hz)", "Sequence step"];
~erroneusEnvDivisionNames = ["4 bars", "2 bars", "1 bar", "1/2", "1/4", "1/8", "1/16"];
~erroneusEnvShapeNames = [\attack, "Attack", \decay, "Decay", \sustain, "Sustain", \release, "Release", \gate, "Gate"];
~erroneusEnvRateSpec = ControlSpec(0.03, 20, \exp);
~erroneusEnvSecondsSpec = ControlSpec(0.001, 16, \exp);

// Readable envelope values: beats as fractions, seconds as ms or s.
~erroneusEnvFormatTime = { |value, sync|
    if(sync == 1, {
        if(value < 1, { "1/" ++ (1 / value).round.asInteger }, { value.round.asInteger.asString }) ++ " b"
    }, {
        if(value < 1, { (value * 1000).round.asInteger.asString ++ " ms" }, { value.round(0.01).asString ++ " s" })
    })
};
// Time sliders: synced times step through the beat lengths, seconds are exponential.
~erroneusEnvTimeToSlider = { |value, sync|
    if(sync == 1, {
        ~erroneusEnvBeatSteps.indexOf(~erroneusEnvNormalize.value(\attack, value, 1)) / (~erroneusEnvBeatSteps.size - 1)
    }, { ~erroneusEnvSecondsSpec.unmap(value) })
};
~erroneusEnvSliderToTime = { |position, sync|
    if(sync == 1, {
        ~erroneusEnvBeatSteps[(position * (~erroneusEnvBeatSteps.size - 1)).round.asInteger]
    }, { ~erroneusEnvSecondsSpec.map(position) })
};
~erroneusEnvValue = { |track, env, field| ~erroneusTrackParams[track][~erroneusEnvParamName.value(env, field)] };

// The window shows the shared selected track (~erroneusSelectedTrack); its
// track menu selects that track for every window and controller.
// Values come from the engine store and changes go through the dispatcher.
~erroneusModSet = { |key, value|
    ~erroneusDispatch.value(\set, [\selected, key, value], \modPanel);
};
~erroneusModUpdate = { |slot, field, value|
    ~erroneusModSet.value(~erroneusModParamName.value(slot, field), value);
};
~erroneusModValue = { |slot, field| ~erroneusGet.value(~erroneusModParamName.value(slot, field), \selected) };
~erroneusModRateSpec = ~erroneusParamControlSpec.value(~erroneusParams[\mod1Rate]);

~erroneusModRefresh = {
    ~erroneusModTrackMenu !? { |menu| menu.value_(~erroneusSelectedTrack) };
    ~erroneusModEnvRefresh.value;
    ~erroneusModRangeBoxes !? { |boxes|
        boxes.do({ |box, i|
            box.value_(~erroneusGet.value(~erroneusModRangeName.value(i + 1), \selected));
        });
    };
    ~erroneusModRows.do({ |row, slot|
        var get = { |field| ~erroneusModValue.value(slot, field) };
        // value_ intentionally does not call the corresponding action.
        row[0].value_(get.(\wave));
        row[1].value_(get.(\target));
        row[2].value_(row[3].unmap(get.(\rate)).clip(0, 1));
        row[4].string_(get.(\rate).round(0.001).asString ++ " Hz");
        row[5].value_(get.(\depth));
        row[6].string_(get.(\depth).round(0.01).asString);
    });
};

~erroneusModEnvRefresh = {
    var track = ~erroneusSelectedTrack;
    ~erroneusModEnvRows !? { |rows|
        rows.do({ |row, env|
            var get = { |field| ~erroneusEnvValue.value(track, env, field) };
            var sync = get.(\sync), trigger = get.(\trigger);
            row[\target].value_(get.(\target));
            row[\depth].value_(get.(\depth).linlin(-1, 1, 0, 1));
            row[\depthLabel].string_(get.(\depth).round(0.01).asString);
            row[\trigger].value_(trigger);
            row[\division].value_(~erroneusEnvDivisions.indexOf(get.(\division)) ? 2).visible_(trigger == 0);
            row[\rate].value_(~erroneusEnvRateSpec.unmap(get.(\rate))).visible_(trigger == 1);
            row[\rateLabel].string_(get.(\rate).round(0.01).asString ++ " Hz").visible_(trigger == 1);
            row[\sync].value_(sync);
            row[\times].keysValuesDo({ |field, pair|
                if(field == \sustain, {
                    pair[0].value_(get.(field));
                    pair[1].string_(get.(field).round(0.01).asString);
                }, {
                    pair[0].value_(~erroneusEnvTimeToSlider.value(get.(field), sync));
                    pair[1].string_(~erroneusEnvFormatTime.value(get.(field), sync));
                });
            });
        });
    };
};

// Shown only while the transport is paused, since paused clock triggers
// otherwise look like broken envelopes.
~erroneusModRefreshTransport = {
    ~erroneusModPausedNote !? { |text| text.visible_(~erroneusGet.value(\running) == 0) };
};

~erroneusOpenModGUI = {
    var window, trackSelector, resetButton, disableButton;
    var rateSpec, rows, title, note, rowBuilder, envRowBuilder, envRows, envTop;

    if(~erroneusTracks.isNil or: { ~erroneusTracks.size != 4 }, {
        "Start erroneus-v0.scd before opening modulation controls.".warn;
    }, {
        if(~erroneusModWindow.notNil, {
            ~erroneusModWindow.front;
        }, {
            rows = List.new;
            rateSpec = ~erroneusModRateSpec;

            window = Window(
                "Erroneus | Modulation Lab",
                Rect(190, 40, 890, 880)
            );
            ~erroneusModWindow = window;

            title = StaticText(window, Rect(18, 12, 760, 24));
            title.string_("ERRONEUS  |  FOUR MODULATORS + FOUR ENVELOPES / TRACK");
            title.font_(Font.default.boldVariant);

            ~erroneusModPausedNote = StaticText(window, Rect(473, 12, 400, 24))
                .string_("Transport paused: Clock envelopes wait")
                .align_(\right)
                .stringColor_(Color(0.8, 0.2, 0.1))
                .font_(Font.default.boldVariant);

            StaticText(window, Rect(18, 49, 55, 24)).string_("Track");
            trackSelector = PopUpMenu(window, Rect(76, 49, 138, 24));
            trackSelector.items_([
                "Track 1", "Track 2", "Track 3", "Track 4"
            ]);
            trackSelector.value_(~erroneusSelectedTrack);
            ~erroneusModTrackMenu = trackSelector;

            disableButton = Button(window, Rect(548, 49, 131, 24));
            disableButton.states_([["Disable track"]]);
            disableButton.action_({
                4.do({ |i|
                    ~erroneusModUpdate.value(i, \depth, 0);
                    ~erroneusModSet.value(~erroneusEnvParamName.value(i, \depth), 0);
                });
            });

            resetButton = Button(window, Rect(691, 49, 182, 24));
            resetButton.states_([["Reset track modulation"]]);
            // Modulators, envelopes and ranges of the selected track back to their defaults.
            resetButton.action_({
                var defaultKeys = 4.collect({ |slot|
                    [\wave, \target, \rate, \depth].collect({ |f| ~erroneusModParamName.value(slot, f) })
                }).flatten
                    ++ 4.collect({ |env| ~erroneusEnvParamFields.collect({ |f| ~erroneusEnvParamName.value(env, f) }) }).flatten
                    ++ ~erroneusModDestinations.collect({ |d, i| ~erroneusModRangeName.value(i + 1) });
                defaultKeys.do({ |key| ~erroneusModSet.value(key, ~erroneusParamDefault.value(key, \selected)) });
            });

            StaticText(window, Rect(16, 89, 70, 20)).string_("Slot");
            StaticText(window, Rect(92, 89, 146, 20)).string_("Shape");
            StaticText(window, Rect(246, 89, 176, 20)).string_("Destination");
            StaticText(window, Rect(456, 89, 159, 20)).string_("Rate");
            StaticText(window, Rect(679, 89, 152, 20)).string_("Depth");

            rowBuilder = { |slot|
                var y, label, waveMenu, targetMenu, rateSlider, rateLabel;
                var depthSlider, depthLabel;
                y = 117 + (slot * 40);

                label = StaticText(window, Rect(19, y, 65, 24));
                label.string_("MOD " ++ (slot + 1).asString);

                waveMenu = PopUpMenu(window, Rect(92, y, 146, 26));
                waveMenu.items_(~erroneusModWaveNames);
                waveMenu.action_({ |widget|
                    ~erroneusModUpdate.value(slot, \wave, widget.value);
                });

                targetMenu = PopUpMenu(window, Rect(246, y, 176, 26));
                targetMenu.items_(~erroneusModTargetNames);
                targetMenu.action_({ |widget|
                    ~erroneusModUpdate.value(slot, \target, widget.value);
                });

                rateSlider = Slider(window, Rect(456, y + 2, 144, 20));
                rateLabel = StaticText(window, Rect(605, y, 64, 24));
                rateSlider.action_({ |widget|
                    var hz;
                    hz = rateSpec.map(widget.value);
                    ~erroneusModUpdate.value(slot, \rate, hz);
                    rateLabel.string_(hz.round(0.001).asString ++ " Hz");
                });

                depthSlider = Slider(window, Rect(679, y + 2, 109, 20));
                depthLabel = StaticText(window, Rect(798, y, 75, 24));
                depthSlider.action_({ |widget|
                    ~erroneusModUpdate.value(slot, \depth, widget.value);
                    depthLabel.string_(widget.value.round(0.01).asString);
                });

                rows.add([
                    waveMenu, targetMenu, rateSlider, rateSpec,
                    rateLabel, depthSlider, depthLabel
                ]);
            };

            4.do({ |slot| rowBuilder.value(slot); });
            ~erroneusModRows = rows;

            // Envelopes: two lines per envelope. Values live in the engine's
            // parameter store; the setters validate, snap and record them.
            envTop = 320;
            StaticText(window, Rect(16, envTop - 56, 400, 20)).string_("ENVELOPES").font_(Font.default.boldVariant);
            StaticText(window, Rect(92, envTop - 28, 146, 20)).string_("Destination");
            StaticText(window, Rect(246, envTop - 28, 170, 20)).string_("Depth (+/-)");
            StaticText(window, Rect(430, envTop - 28, 110, 20)).string_("Trigger");
            StaticText(window, Rect(548, envTop - 28, 160, 20)).string_("Every / rate");
            envRows = List.new;
            envRowBuilder = { |env|
                var y, row, set, x;
                y = envTop + (env * 84);
                set = { |field, value| ~erroneusModSet.value(~erroneusEnvParamName.value(env, field), value) };
                row = ();
                StaticText(window, Rect(19, y, 65, 24)).string_("ENV " ++ (env + 1).asString);
                row[\target] = PopUpMenu(window, Rect(92, y, 146, 26))
                    .items_(~erroneusModTargetNames)
                    .action_({ |w| set.(\target, w.value) });
                row[\depth] = Slider(window, Rect(246, y + 2, 120, 20))
                    .action_({ |w| set.(\depth, w.value.linlin(0, 1, -1, 1).round(0.01)) });
                row[\depthLabel] = StaticText(window, Rect(372, y, 50, 24));
                row[\trigger] = PopUpMenu(window, Rect(430, y, 110, 26))
                    .items_(~erroneusEnvTriggerNames)
                    .action_({ |w| set.(\trigger, w.value) });
                row[\division] = PopUpMenu(window, Rect(548, y, 100, 26))
                    .items_(~erroneusEnvDivisionNames)
                    .action_({ |w| set.(\division, ~erroneusEnvDivisions[w.value]) });
                row[\rate] = Slider(window, Rect(548, y + 2, 100, 20))
                    .action_({ |w| set.(\rate, ~erroneusEnvRateSpec.map(w.value)) });
                row[\rateLabel] = StaticText(window, Rect(654, y, 64, 24));
                row[\sync] = Button(window, Rect(726, y, 147, 26))
                    .states_([["Times: seconds"], ["Times: beats (sync)"]])
                    .action_({ |w| set.(\sync, w.value) });
                row[\times] = ();
                x = 92;
                ~erroneusEnvShapeNames.pairsDo({ |field, name|
                    var slider;
                    StaticText(window, Rect(x, y + 34, 56, 22)).string_(name);
                    slider = Slider(window, Rect(x + 56, y + 36, 80, 18));
                    slider.action_({ |w|
                        if(field == \sustain, {
                            set.(\sustain, w.value.round(0.01));
                        }, {
                            set.(field, ~erroneusEnvSliderToTime.value(w.value,
                                ~erroneusEnvValue.value(~erroneusSelectedTrack, env, \sync)));
                        });
                    });
                    row[\times][field] = [slider, StaticText(window, Rect(x + 56, y + 52, 80, 18)).align_(\center)];
                    x = x + 156;
                });
                envRows.add(row);
            };
            4.do({ |env| envRowBuilder.value(env) });
            ~erroneusModEnvRows = envRows;

            // Per-destination range: how far full depth moves each parameter,
            // for every modulator and envelope on the selected track.
            StaticText(window, Rect(16, 654, 600, 20))
                .string_("MODULATION RANGE (how far depth 1 moves each destination)")
                .font_(Font.default.boldVariant);
            ~erroneusModRangeBoxes = ~erroneusModDestinations.collect({ |d, i|
                var x = 18 + ((i % 7) * 124), y = 680 + ((i div: 7) * 50);
                StaticText(window, Rect(x, y, 120, 18)).string_(d[\name]);
                StaticText(window, Rect(x + 66, y + 20, 54, 22)).string_(d[\unit]);
                NumberBox(window, Rect(x, y + 20, 62, 22))
                    .clipLo_(d[\lo]).clipHi_(d[\hi])
                    .step_(d[\step]).scroll_step_(d[\step])
                    .decimals_(if(d[\step] < 0.1, 2, if(d[\step] < 1, 1, 0)))
                    .action_({ |w| ~erroneusModSet.value(~erroneusModRangeName.value(i + 1), w.value) });
            });

            note = StaticText(window, Rect(18, 786, 846, 90));
            note.string_(
                "Start with a target and low depth (0.1-0.3). Same-target signals combine and clip to +/-1, " ++
                "then scale by the destination's range.\n" ++
                "Sine, triangle and random are bipolar; pulse envelope and the ADSR envelopes are positive " ++
                "(use negative envelope depth to push down).\n" ++
                "Clock triggers wait while the transport is paused. Grain sync acts only on a synced grain grid.\n" ++
                "Modulation runs in the server; the GUI only configures it."
            );

            trackSelector.action_({ |widget| ~erroneusDispatch.value(\selectTrack, [widget.value], \modPanel) });

            ~erroneusSubscribe.value(\modPanel, {
                ~erroneusRefreshLater.value(\modPanel, {
                    if(~erroneusModWindow.notNil, {
                        ~erroneusModRefresh.value;
                        ~erroneusModRefreshTransport.value;
                    });
                });
            });
            window.view.keyDownAction_({ |view, char, mods, unicode, keycode, key|
                if(~erroneusPerformanceKey.value(char, mods, unicode, key, \keyboard), { true }, { nil })
            });
            window.onClose_({
                ~erroneusUnsubscribe.value(\modPanel);
                ~erroneusModTrackMenu = nil;
                ~erroneusModWindow = nil;
                ~erroneusModRows = nil;
                ~erroneusModEnvRows = nil;
                ~erroneusModRangeBoxes = nil;
                ~erroneusModPausedNote = nil;
            });
            ~erroneusModRefresh.value;
            ~erroneusModRefreshTransport.value;
            window.front;
        });
    });
};

if(~erroneusModGuiCompileOnly != true, {
    ~erroneusOpenModGUI.value;
});
)
