// Opens the real Qt controls in a virtual display, with placeholder tracks.
// No scsynth boot or sound card is required.
(
~erroneusCompileOnly = true;
// Keep the smoke test out of the real autosave folder.
~erroneusAutosaveEnabled = false;
~erroneusAutosaveDir = Platform.defaultTempDir +/+ "erroneus-gui-smoke-autosave";
thisProcess.interpreter.executeFile("erroneus-v0.scd");
~erroneusModGuiCompileOnly = true;
thisProcess.interpreter.executeFile("erroneus-mod-gui.scd");
thisProcess.interpreter.executeFile("erroneus-waveform.scd");
~erroneusSeqGuiCompileOnly = true;
thisProcess.interpreter.executeFile("erroneus-sequence-gui.scd");
~erroneusSampleGuiCompileOnly = true;
thisProcess.interpreter.executeFile("erroneus-sample-gui.scd");
~erroneusMainGuiCompileOnly = true;
thisProcess.interpreter.executeFile("erroneus-main-gui.scd");
if(~erroneusOpenMainGUI.isNil, {
    "ERRONEUS_GUI_SMOKE_FAILED: loader".postln;
    1.exit;
}, {
    ~erroneusTracks = [nil, nil, nil, nil];
    ~erroneusTrackDivisions = [0, 4, 0, 0];
    AppClock.sched(0.1, Routine({
        var status = 0;
        try({
            ~erroneusOpenMainGUI.value;
            if(~erroneusMainWindow.isNil, { Error("Main GUI did not create a window").throw; });
            if(~erroneusParams[\amp][\hi] != 1 or: { ~erroneusParamDefault.value(\amp, 0) != 0.25 }, {
                Error("Track level must reach unity and default to 0.25").throw;
            });
            if(~erroneusParamDefault.value(\scanHz, 0) != 0, {
                Error("Scan must default to 0 for a stationary position").throw;
            });
            if(~erroneusMainRows[0][0][1].orientation != \vertical, {
                Error("Level fader must be vertical").throw;
            });
            ~erroneusMainRows[0][0][1].valueAction_(0.8);
            if((~erroneusGet.value(\amp, 0) - (-12).dbamp).abs > 0.002, {
                Error("Fader must map position to dB-scaled gain").throw;
            });
            ~erroneusMainRows[0][0][1].valueAction_(0);
            if(~erroneusGet.value(\amp, 0) != 0, { Error("Fader bottom must mute").throw; });
            ~erroneusMainRows[0][0][1].valueAction_(1);
            if(~erroneusGet.value(\amp, 0) != 1, { Error("Fader top must reach unity").throw; });
            if(~erroneusMainGrainSyncMenus[0].items.size != 6, {
                Error("Expected free plus five grain sync choices").throw;
            });
            ~erroneusPublishMeter.value(0, [(-12).dbamp, (-24).dbamp]);
            ~erroneusPublishMeter.value(4, [(-6).dbamp, (-3).dbamp]);
            // Qt 3.13 LevelIndicator's value getter is a dummy value.
            // Check the numeric readouts driven by the same peak update.
            if((~erroneusMainMeters[0][\readouts].collect(_.string)) != ["L -12", "R -24"], {
                Error("Stereo track meters must show distinct dBFS values").throw;
            });
            if((~erroneusMainMeters[4][\readouts].collect(_.string)) != ["L -6", "R -3"], {
                Error("Main panel must display master levels").throw;
            });
            if((~erroneusLevelPosition.value((-24).dbamp) - 0.6).abs > 0.001, {
                Error("Meter bars must use dBFS scaling").throw;
            });
            if(~erroneusMainRows.size != 4 or: { ~erroneusMainRows[3].size != 14 }, {
                Error("Main GUI needs four columns of 14 sliders").throw;
            });
            if(~erroneusMainGrainSyncMenus[1].value != 3 or: { ~erroneusMainRows[1][2][1].enabled }, {
                Error("Main GUI synced track must show sixteenths and disable density").throw;
            });
            if(~erroneusMainRows[0][2][1].enabled.not, {
                Error("Main GUI free track must keep density enabled").throw;
            });
            ~erroneusMainMuteButtons[0].valueAction_(1);
            0.05.wait;
            if(~erroneusTrackMutes != [1, 0, 0, 0], { Error("Track mute must be independent per track").throw; });
            if(~erroneusGet.value(\amp, 0) != 1, { Error("Mute must preserve fader levels").throw; });
            // Changes made elsewhere (a controller, the API) reach the panel.
            ~erroneusSetTrackMute.value(0, 0);
            ~erroneusDispatch.value(\set, [3, \grainMix, 0.3], \test);
            0.05.wait;
            if(~erroneusMainMuteButtons[0].value != 0, { Error("Unmute from elsewhere must update the panel").throw; });
            if((~erroneusMainRows[3][1][1].value - 0.3).abs > 0.001 or: { ~erroneusMainRows[3][1][2].string != "0.3" }, {
                Error("A value set elsewhere must move the panel's slider").throw;
            });
            // From outside the GUI thread (as MIDI input arrives), a burst
            // of changes reaches the panel on the next AppClock tick.
            SystemClock.sched(0, {
                [0.1, 0.2, 0.6].do({ |v| ~erroneusDispatch.value(\set, [1, \drive, v], \test) });
                ~erroneusDispatch.value(\set, [1, \mute, 1], \test);
                nil
            });
            0.1.wait;
            if((~erroneusMainRows[1][11][1].value - 0.6).abs > 0.001 or: { ~erroneusMainMuteButtons[1].value != 1 }, {
                Error("Changes from another thread must reach the panel").throw;
            });
            ~erroneusSetTrackMute.value(1, 0);
            ~erroneusMainRows[2][5][1].valueAction_(0.5);
            if((~erroneusGet.value(\position, 2) - 0.5).abs > 0.001, {
                Error("Main GUI slider did not update its own track").throw;
            });
            if((~erroneusGet.value(\position, 0) - 0.35).abs > 0.001, {
                Error("Main GUI slider leaked into another track").throw;
            });
            // Performance keys: select, mute selected, pause/resume, panic.
            ~erroneusMainWindow.view.keyDown($3, 0, 51, 0, 51);
            if(~erroneusSelectedTrack != 2, { Error("Key 3 must select track 3").throw; });
            ~erroneusMainWindow.view.keyDown($1, QKeyModifiers.control, 49, 0, 49);
            if(~erroneusSelectedTrack != 2, { Error("Ctrl+1 is not a performance key").throw; });
            ~erroneusMainWindow.view.keyDown($m, 0, 109, 0, 77);
            if(~erroneusTrackMutes != [0, 0, 1, 0], { Error("M must mute the selected track").throw; });
            ~erroneusMainWindow.view.keyDown($m, 0, 109, 0, 77);
            ~erroneusMainWindow.view.keyDown($p, 0, 112, 0, 80);
            if(~erroneusClockRunning != 0, { Error("P must pause the clock").throw; });
            ~erroneusMainWindow.view.keyDown($p, 0, 112, 0, 80);
            if(~erroneusClockRunning != 1, { Error("P must resume the clock").throw; });
            ~erroneusMainWindow.view.keyDown(27.asAscii, 0, 27, 0, 16777216);
            0.05.wait;
            if(~erroneusTrackMutes != [1, 1, 1, 1] or: { ~erroneusClockRunning != 0 } or: { ~erroneusGet.value(\amp, 0) != 1 }, {
                Error("Esc must panic: every track muted, levels kept, clock paused").throw;
            });
            if(~erroneusMainMuteButtons.any({ |b| b.value != 1 }) or: { ~erroneusMainTransportButton.value != 1 }, {
                Error("The panel must show the panic").throw;
            });
            4.do({ |t| ~erroneusSetTrackMute.value(t, 0) });
            ~erroneusSetClockRunning.value(1);
            ~erroneusDispatch.value(\selectTrack, [0], \test);
            // EQ box: built from the module metadata, writes the engine store,
            // rebuilds when the module changes, and is reset by Reset track.
            if(~erroneusMainInsertBoxes[\eq].size != 4 or: { ~erroneusMainInsertBuiltFor[\eq][1] != \eq550 }, {
                Error("Main GUI needs a 550 EQ box per track").throw;
            });
            {
                var w = ~erroneusMainInsertWidgets[\eq][1].detect({ |w| w[0] == \lmfGain });
                w[1].valueAction_(0.83);
                if(~erroneusInsertStates[\eq][1][\settings][\eq550][\lmfGain] != 6 or: { w[2].string != "+6 dB" }, {
                    Error("EQ gain knob must snap to a step: " ++ ~erroneusInsertStates[\eq][1][\settings][\eq550][\lmfGain]).throw;
                });
                if(~erroneusInsertStates[\eq][0][\settings][\eq550][\lmfGain] != 0, { Error("EQ knob leaked into another track").throw; });
                ~erroneusMainInsertWidgets[\eq][1].detect({ |w| w[0] == \hfShelf })[1].valueAction_(1);
                if(~erroneusInsertStates[\eq][1][\settings][\eq550][\hfShelf] != 1, { Error("EQ shelf button").throw; });
            }.value;
            ~erroneusSetEqModule.value(1, \off);
            0.05.wait;
            if(~erroneusMainInsertBuiltFor[\eq][1] != \off or: { ~erroneusMainInsertWidgets[\eq][1].size != 0 }, {
                Error("EQ box must rebuild for the Off module").throw;
            });
            ~erroneusSetEqModule.value(1, \eq550);
            0.05.wait;
            if(~erroneusInsertStates[\eq][1][\settings][\eq550][\lmfGain] != 6, { Error("Switching modules must keep settings").throw; });
            ~erroneusResetEq.value(1);
            0.05.wait;
            if(~erroneusInsertStates[\eq][1][\settings][\eq550][\lmfGain] != 0
                or: { ~erroneusMainInsertWidgets[\eq][1].detect({ |w| w[0] == \lmfGain })[2].string != "0 dB" }, {
                Error("EQ reset must return to flat and redraw").throw;
            });
            // Filter box: continuous knobs map through the param's ControlSpec,
            // model switches rebuild the box and keep settings.
            if(~erroneusMainInsertBoxes[\filter].size != 4 or: { ~erroneusMainInsertBuiltFor[\filter][2] != \multimode }, {
                Error("Main GUI needs a multimode filter box per track").throw;
            });
            {
                var w = ~erroneusMainInsertWidgets[\filter][2].detect({ |w| w[0] == \cutoff });
                var cut = { ~erroneusInsertStates[\filter][2][\settings][\multimode][\cutoff] };
                w[1].valueAction_(0.5);
                if((cut.value - 632.46).abs > 1 or: { w[2].string != "632" }, {
                    Error("Filter cutoff knob must map exponentially: " ++ cut.value ++ " " ++ w[2].string).throw;
                });
                ~erroneusMainInsertWidgets[\filter][2].detect({ |w| w[0] == \mode })[1].valueAction_(2);
                if(~erroneusInsertStates[\filter][2][\settings][\multimode][\mode] != 2, { Error("Filter mode button").throw; });
                ~erroneusSetFilterModule.value(2, \ladder);
                0.05.wait;
                if(~erroneusMainInsertBuiltFor[\filter][2] != \ladder
                    or: { ~erroneusMainInsertWidgets[\filter][2].detect({ |w| w[0] == \drive }).isNil }, {
                    Error("Filter box must rebuild for the ladder model").throw;
                });
                ~erroneusSetFilterParam.value(2, \cutoff, 1500);
                0.05.wait;
                w = ~erroneusMainInsertWidgets[\filter][2].detect({ |w| w[0] == \cutoff });
                if(w[2].string != "1.5k", { Error("Filter readout must follow the engine: " ++ w[2].string).throw; });
                ~erroneusSetFilterModule.value(2, \multimode);
                0.05.wait;
                if((cut.value - 632.46).abs > 1, { Error("Switching filter models must keep settings").throw; });
                ~erroneusResetFilter.value(2);
                0.05.wait;
                if(cut.value != 20000 or: { ~erroneusInsertStates[\filter][2][\module] != \multimode }, {
                    Error("Filter reset must reopen the default model").throw;
                });
            }.value;
            ~erroneusMainTempoBox.valueAction_(101);
            if(~erroneusBPM != 101, { Error("Main GUI tempo failed").throw; });
            ~erroneusMainTempoSlider.valueAction_(0.5);
            if((~erroneusBPM - 165).abs > 0.2, { Error("Tempo slider did not set BPM").throw; });
            ~erroneusSetTempo.value(80);
            0.05.wait;
            if((~erroneusMainTempoSlider.value - ~erroneusMainTempoSpec.unmap(80)).abs > 0.001, {
                Error("Tempo slider did not follow engine BPM").throw;
            });
            // A new engine session resets the store without notifications;
            // the panel redraws from it.
            ~erroneusTrackParams = Array.fill(4, { |i| ~erroneusDefaultParams.value(i) });
            ~erroneusResetPanelState.value;
            0.05.wait;
            if((~erroneusMainRows[3][1][1].value - 0.8).abs > 0.001, {
                Error("Main GUI kept stale values on a new session").throw;
            });
            if(~erroneusSaveProject.isNil or: { ~erroneusLoadProject.isNil }, {
                Error("Main GUI must load project save/load").throw;
            });
            ~erroneusProjectPath = "/tmp/My song.erroneus";
            ~erroneusMainRefreshTitle.value;
            if(~erroneusMainWindow.name != "Erroneus | Main | My song", {
                Error("Main window title must name the project: " ++ ~erroneusMainWindow.name).throw;
            });
            ~erroneusProjectPath = nil;
            if(~erroneusRecoverAutosave.isNil or: { ~erroneusAutosaveNow.isNil }, { Error("autosave functions not loaded").throw; });
            "ERRONEUS_MAIN_GUI_SMOKE_OK".postln;
            ~erroneusMainWindow.close;
            // Allow the Qt close event to run the subscription cleanup.
            0.05.wait;
            if(~erroneusMeterClients.size != 0 or: { ~erroneusMeterReply.notNil }, {
                Error("Meters must unsubscribe when the main panel closes").throw;
            });
            if(~erroneusStateClients[\mainPanel].notNil, { Error("Main panel must unsubscribe from changes").throw; });
            ~erroneusOpenModGUI.value;
            if(~erroneusModWindow.isNil, {
                Error("Modulation GUI did not create a window").throw;
            });
            if(~erroneusModRows.size != 4, {
                Error("Expected four modulator rows").throw;
            });
            if(~erroneusModRows[0][1].items.size != 15, {
                Error("Expected Off and fourteen modulation destinations").throw;
            });
            // The window follows the shared selected track, and its menu sets it.
            ~erroneusDispatch.value(\selectTrack, [2], \test);
            ~erroneusDispatch.value(\set, [2, \mod3Rate, 15], \test);
            0.05.wait;
            if(~erroneusModTrackMenu.value != 2 or: { ~erroneusModRows[2][4].string != "15.0 Hz" }, {
                Error("Modulation window must follow the selected track: " ++ ~erroneusModRows[2][4].string).throw;
            });
            ~erroneusModRows[0][0].valueAction_(1);
            if(~erroneusGet.value(\mod1Wave, 2) != 1 or: { ~erroneusGet.value(\mod1Wave, 0) != 0 }, {
                Error("Modulation controls must act on the selected track only").throw;
            });
            ~erroneusModTrackMenu.valueAction_(0);
            if(~erroneusSelectedTrack != 0, { Error("The track menu must select the shared track").throw; });
            0.05.wait;
            // The paused note follows the transport.
            ~erroneusSetClockRunning.value(0);
            0.05.wait;
            if(~erroneusModPausedNote.visible.not, {
                Error("Modulation window must note a paused transport").throw;
            });
            ~erroneusSetClockRunning.value(1);
            0.05.wait;
            if(~erroneusModPausedNote.visible, {
                Error("Paused note must hide when the transport resumes").throw;
            });
            // Envelope rows show the engine's store and write through its setters.
            if(~erroneusModEnvRows.size != 4 or: { ~erroneusModEnvRows[0][\target].items.size != 15 }, {
                Error("Expected four envelope rows with every destination").throw;
            });
            ~erroneusModEnvRows[0][\target].valueAction_(~erroneusModTargetGrainSync);
            ~erroneusModEnvRows[0][\times][\attack][0].valueAction_(1);
            if(~erroneusTrackParams[0][\env1Target] != ~erroneusModTargetGrainSync or: { ~erroneusTrackParams[0][\env1Attack] != 16 }, {
                Error("Envelope controls must reach the parameter store").throw;
            });
            ~erroneusModEnvRows[0][\trigger].valueAction_(1);
            0.05.wait;
            if(~erroneusModEnvRows[0][\rate].visible.not or: { ~erroneusModEnvRows[0][\division].visible }, {
                Error("Free trigger shows its rate instead of the bar division").throw;
            });
            ~erroneusModEnvRows[0][\sync].valueAction_(0);
            0.05.wait;
            if(~erroneusTrackParams[0][\env1Sync] != 0 or: { ~erroneusModEnvRows[0][\times][\attack][1].string != ~erroneusEnvFormatTime.value(16 * 60 / ~erroneusBPM, 0) }, {
                Error("Switching to seconds must convert the shown times: " ++ ~erroneusModEnvRows[0][\times][\attack][1].string).throw;
            });
            ~erroneusResetEnv.value(0, 0);
            // Range boxes write through the engine setter, clipped to the destination's limits.
            if(~erroneusModRangeBoxes.size != ~erroneusModTargetMax, { Error("Expected one range box per destination").throw; });
            ~erroneusModRangeBoxes[~erroneusModTargetFilterCutoff - 1].valueAction_(4);
            if(~erroneusTrackParams[0][\modRange14] != 4, { Error("Range box must reach the parameter store").throw; });
            ~erroneusResetModRanges.value(0);
            0.05.wait;
            if(~erroneusModRangeBoxes[~erroneusModTargetFilterCutoff - 1].value != 10, { Error("Range boxes must follow the store").throw; });
            // Sequencer window: build a sequence from injected regions and drive it.
            ~erroneusWaveforms = Array.fill(4, { nil });
            ~erroneusWaveforms[0] = (status: \ready, frames: 40000, onsets: [10000, 20000, 30000], selected: [0, 1, 3]);
            ~erroneusSeqResetSession.value;
            ~erroneusSeqSyncTrack.value(0);
            ~erroneusOpenSeqGUI.value;
            if(~erroneusSeqGuiWindow.isNil, { Error("Sequencer GUI did not open").throw; });
            ~erroneusDispatch.value(\selectTrack, [3], \test);
            0.05.wait;
            if(~erroneusSeqGuiTrackMenu.value != 3, { Error("Sequencer window must follow the selected track").throw; });
            ~erroneusSeqGuiTrackMenu.valueAction_(0);
            0.05.wait;
            if(~erroneusSelectedTrack != 0 or: { ~erroneusModTrackMenu.value != 0 }, {
                Error("The sequencer's track menu must select the shared track").throw;
            });
            if(~erroneusSeqFor.value(0)[\steps].size != 3, { Error("Selected regions did not become steps").throw; });
            ~erroneusSeqGuiSelected = ~erroneusSeqFor.value(0)[\steps][1][\id];
            ~erroneusSeqGuiRefresh.value;
            if(~erroneusSeqGuiTailBox.enabled.not, { Error("Tail box must be enabled for a region step").throw; });
            ~erroneusSeqGuiRollButton.valueAction_(1);
            if(~erroneusSeqFor.value(0)[\steps][1][\repeat].isNil, { Error("Roll button did not set a roll").throw; });
            ~erroneusSeqGuiRollSliders[0].valueAction_(0.9);
            ~erroneusSeqGuiRollSliders[0].valueAction_(0.95);
            if(~erroneusSeqFor.value(0)[\undo].size != 3, { Error("Slider drag must merge into one undo step: " ++ ~erroneusSeqFor.value(0)[\undo].size).throw; });
            ~erroneusSeqGuiDelButton.valueAction_(0);
            if(~erroneusSeqFor.value(0)[\steps].size != 2, { Error("Delete button did not delete").throw; });
            ~erroneusSeqGuiUndoButton.valueAction_(0);
            if(~erroneusSeqFor.value(0)[\steps].size != 3, { Error("Undo button did not restore the step").throw; });
            ~erroneusSeqGuiStrip.refresh;
            if(~erroneusPlayheadClients[\sequencerStrip].isNil, { Error("Sequencer window must subscribe to playheads").throw; });
            ~erroneusPlayheadValues[~erroneusSelectedTrack] = [0, 0, 0, 0, 1, 0.5, 1, SystemClock.seconds];
            if(~erroneusSeqGuiPlayingSlot.value != 2, { Error("Playing step must follow the sequencer position").throw; });
            ~erroneusPlayheadValues[~erroneusSelectedTrack] = [0, 0, 0, 0, 1, 0.5, 0, SystemClock.seconds];
            if(~erroneusSeqGuiPlayingSlot.value.notNil, { Error("No step is playing while the sequencer is off").throw; });
            ~erroneusPlayheadValues[~erroneusSelectedTrack] = [0, 0, 0, 0, 1, 0.5, 1, SystemClock.seconds - 1];
            if(~erroneusSeqGuiPlayingSlot.value.notNil, { Error("Stale reports must not show a playing step").throw; });
            ~erroneusPlayheadValues[~erroneusSelectedTrack] = [0, 0, 0, 0, 1, 0.5, 1, SystemClock.seconds];
            ~erroneusSeqGuiStrip.refresh;
            "ERRONEUS_SEQ_GUI_SMOKE_OK".postln;
            ~erroneusSeqGuiWindow.close;
            ~erroneusWaveforms = Array.fill(4, { nil });
            ~erroneusSeqResetSession.value;
            ~erroneusOpenSampleGUI.value;
            if(~erroneusSampleWindow.isNil, {
                Error("Sample manager GUI failed to open").throw;
            });
            if(~erroneusSampleLabels.size != 4, {
                Error("Expected four sample-control rows").throw;
            });
            if(~erroneusSamplePlaybackMenus[0].items != ["Free", "Retrigger", "Sync Each", "Sync All", "Stem (native)"], {
                Error("Expected Free, Retrigger, Sync Each, Sync All and Stem playback choices").throw;
            });
            // Menu order differs from the engine's mode numbers: each entry must
            // select its own mode, and a refresh must show the mode's entry.
            ~erroneusPlaybackModes = Array.fill(4, { 0 });
            ~erroneusPlaybackBeats = Array.fill(4, { 4 });
            [[1, 2], [2, 1], [3, 4], [4, 3], [0, 0]].do({ |pair|
                ~erroneusSamplePlaybackMenus[0].valueAction_(pair[0]);
                if(~erroneusPlaybackModes[0] != pair[1], {
                    Error("Playback menu entry " ++ pair[0] ++ " should select mode " ++ pair[1] ++ ", got " ++ ~erroneusPlaybackModes[0]).throw;
                });
            });
            ~erroneusPlaybackModes[0] = 4;
            ~erroneusSampleRefresh.value;
            if(~erroneusSamplePlaybackMenus[0].item != "Sync All", { Error("Refresh should show Sync All for mode 4").throw; });
            ~erroneusPlaybackModes[0] = 0;
            // Fade in / fade out are sliders whose labels show the mapped ms.
            if(~erroneusSampleFadeSliders[0].any(_.isNil), { Error("Expected fade in and fade out sliders").throw; });
            ~erroneusEdgeFades = Array.fill(4, { [2, 2] });
            ~erroneusSampleFadeSliders[0][1].valueAction_(1);
            if(~erroneusSampleFadeLabels[0][1].string != "50.0 ms", {
                Error("Fade out slider top should read 50 ms, got " ++ ~erroneusSampleFadeLabels[0][1].string).throw;
            });
            ~erroneusSampleFadeSliders[0][1].valueAction_(0);
            if(~erroneusSampleFadeLabels[0][1].string != "off", { Error("Fade slider bottom should read off").throw; });
            // Rate is a slider with forward / reverse shortcut buttons.
            ~erroneusDirectRates = Array.fill(4, { 1 });
            ~erroneusSampleRateSliders[0].valueAction_(~erroneusRateSpec.unmap(-1.5));
            if(~erroneusDirectRates[0] != -1.5, { Error("Rate slider should set -1.5, got " ++ ~erroneusDirectRates[0]).throw; });
            if(~erroneusSampleRateLabels[0].string != "-1.5x", { Error("Rate label should read -1.5x").throw; });
            ~erroneusSampleRateSliders[0].valueAction_(~erroneusRateSpec.unmap(1));
            if(~erroneusDirectRates[0] != 1, { Error("Rate slider should return to 1").throw; });
            if(~erroneusEdgeFades[0] != [2, 0], { Error("Fade sliders must set fade in and out separately, got " ++ ~erroneusEdgeFades[0]).throw; });
            ~erroneusSampleSnapButtons[1].valueAction_(1);
            if(~erroneusSnapOnsets[1].not or: { ~erroneusGet.value(\snap, 1) != 1 }, { Error("Snap button must turn on onset snap").throw; });
            ~erroneusSampleSnapButtons[1].valueAction_(0);
            // Waveform view: inject a ready analysis (file analysis has its own
            // test) and drive the real mouse handler.
            ~erroneusWaveforms = Array.fill(4, { nil });
            ~erroneusWaveforms[0] = (
                status: \ready, frames: 40000, sampleRate: 40000, channels: 1,
                levels: ~erroneusWaveformBuildLevels.value(
                    FloatArray.fill(1250, -0.5), FloatArray.fill(1250, 0.5)
                ),
                viewStart: 0, viewFrames: 40000, path: "x", hopFrames: 512, novelty: FloatArray.fill(79, 0),
                sensitivity: 0.5, onsets: [10000, 20000, 30000],
                selected: Array.new, key: [0, 0, "x"]
            );
            ~erroneusWaveformRefresh.value(0);
            ~erroneusWaveformViews[0].refresh;
            ~erroneusWaveformMouse.value(0, ~erroneusWaveformViews[0], 100, 0);
            if(~erroneusWaveforms[0][\selected] != [0], { Error("Plain click must select region 0").throw; });
            // Wheel zooms in at the cursor; the click maps through the zoom.
            ~erroneusWaveformWheel.value(0, ~erroneusWaveformViews[0], 462, 0, 0, 120);
            if(~erroneusWaveforms[0][\viewFrames] >= 40000, { Error("Wheel did not zoom in").throw; });
            ~erroneusWaveformViews[0].refresh;
            ~erroneusWaveformRefresh.value(0);
            if(~erroneusWaveformScrolls[0].hi >= 1.0, { Error("Scrollbar must reflect the zoomed view").throw; });
            // Dragging the scrollbar moves the view.
            ~erroneusWaveformScrolls[0].lo_(0.5).hi_(0.75);
            ~erroneusWaveformScrolls[0].action.value(~erroneusWaveformScrolls[0]);
            if((~erroneusWaveforms[0][\viewStart] - 20000).abs > 1, { Error("Scrollbar did not scroll the view").throw; });
            ~erroneusWaveformViewReset.value(~erroneusWaveforms[0]);
            ~erroneusWaveformRefresh.value(0);
            ~erroneusWaveformMouse.value(0, ~erroneusWaveformViews[0], 600, QKeyModifiers.control);
            if(~erroneusWaveforms[0][\selected] != [0, 2], {
                Error("Ctrl-click must add a second, non-adjacent region").throw;
            });
            ~erroneusWaveformMouse.value(0, ~erroneusWaveformViews[0], 900, QKeyModifiers.shift);
            if(~erroneusWaveforms[0][\selected] != [2, 3], {
                Error("Shift-click must extend from the last clicked region").throw;
            });
            if(~erroneusWaveformSelectedSpans.value(0) != [[20000, 30000], [30000, 40000]], {
                Error("Selected spans must be frame ranges").throw;
            });
            ~erroneusWaveformMouse.value(0, ~erroneusWaveformViews[0], 100, 0);
            if(~erroneusWaveforms[0][\selected] != [0], { Error("Plain click must replace selection").throw; });
            ~erroneusWaveformSelectAll.value(~erroneusWaveforms[0]);
            if(~erroneusWaveforms[0][\selected].size != 4, { Error("Select all failed").throw; });
            // Selection sets: save two, put them in A and B, morph with the slider.
            ~erroneusWaveformMouse.value(0, ~erroneusWaveformViews[0], 100, 0);
            ~erroneusRegionPushed = List.new;
            ~erroneusRegionPushSaved = ~erroneusRegionPush;
            ~erroneusRegionPush = { |t| ~erroneusRegionPushed.add(t) };
            ~erroneusSaveSelectionSet.value(0);
            ~erroneusWaveformMouse.value(0, ~erroneusWaveformViews[0], 900, 0);
            ~erroneusSaveSelectionSet.value(0);
            ~erroneusWaveformRefresh.value(0);
            if(~erroneusSampleSetMenus[0].items != ["Set 1", "Set 2"], { Error("Sets menu must list saved sets").throw; });
            if(~erroneusSampleSetSlotMenus[0][0].items != ["-", "Set 1", "Set 2"], { Error("Slot menus must list sets").throw; });
            ~erroneusSampleSetSlotMenus[0][0].valueAction_(1);
            ~erroneusSampleSetSlotMenus[0][1].valueAction_(2);
            if(~erroneusWaveforms[0][\selected] != [0], { Error("Morph at A must select set A").throw; });
            ~erroneusSampleMorphSliders[0].valueAction_(1);
            if(~erroneusWaveforms[0][\selected] != [3], { Error("Morph at B must select set B").throw; });
            if(~erroneusSampleMorphLabels[0].string != "100%", { Error("Morph label should read 100%").throw; });
            if(~erroneusRegionPushed.includes(0).not, { Error("A morph must push the new regions to playback").throw; });
            ~erroneusSampleSetMenus[0].valueAction_(0);
            if(~erroneusWaveforms[0][\selected] != [0], { Error("Choosing a set must recall it").throw; });
            ~erroneusDeleteSelectionSet.value(0, ~erroneusSampleMenuSet.value(0));
            ~erroneusWaveformRefresh.value(0);
            if(~erroneusSampleSetMenus[0].items != ["Set 2"] or: { ~erroneusSampleSetSlotMenus[0][0].value != 0 }, {
                Error("Deleting a set must update the menus and empty its slot").throw;
            });
            ~erroneusRegionPush = ~erroneusRegionPushSaved;
            if(~erroneusPlayheadClients[\sampleWaveforms].isNil, { Error("Sample window must subscribe to playheads").throw; });
            ~erroneusPlayheadValues[0] = [100, 200, 0, 0.5, 1, 0, 0, SystemClock.seconds];
            ~erroneusWaveformViews[0].refresh;
            ~erroneusWaveformEditing[0] = true;
            ~erroneusWaveformMouse.value(0, ~erroneusWaveformViews[0], 1, 0);
            ~erroneusWaveformMouse.value(0, ~erroneusWaveformViews[0], 1, 0);
            ~erroneusWaveformMarkerDrag = nil;
            if(~erroneusWaveforms[0][\added].size != 1, { Error("Edit-mode click must add exactly one marker").throw; });
            ~erroneusWaveformMouse.value(0, ~erroneusWaveformViews[0], 1, QKeyModifiers.control);
            ~erroneusWaveformMarkerDrag = nil;
            if(~erroneusWaveforms[0][\added].size != 0, { Error("Ctrl-click must remove the marker").throw; });
            ~erroneusWaveformEditing[0] = false;
            "ERRONEUS_SAMPLE_GUI_SMOKE_OK".postln;
            ~erroneusSampleWindow.close;
            0.05.wait;
            if(~erroneusPlayheadClients.size != 0 or: { ~erroneusPlayheadReply.notNil }, {
                Error("Playheads must unsubscribe when the sample window closes").throw;
            });
            "ERRONEUS_MOD_GUI_SMOKE_OK".postln;
            ~erroneusModWindow.close;
            0.05.wait;
            // The MIDI adapter stays subscribed: it is not a window.
            if(~erroneusStateClients.keys.reject(_ == \erroneusMidi).size != 0, {
                Error("Closed windows must unsubscribe from changes: " ++ ~erroneusStateClients.keys).throw;
            });
            "ERRONEUS_GUI_SMOKE_OK".postln;
        }, { |error|
            error.reportError;
            "ERRONEUS_GUI_SMOKE_FAILED".postln;
            status = 1;
        });
        status.exit;
        nil;
    }));
});
)
