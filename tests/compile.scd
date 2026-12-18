// Headless SynthDef validation. Run from repository root with:
// sclang -D tests/compile.scd
(
var exitCode = 0;
~erroneusCompileOnly = true;
try({
    thisProcess.interpreter.executeFile("erroneus-v0.scd");
    if(~erroneusMakeTrackDef.isNil, {
        Error("Erroneus track SynthDef factory was not loaded").throw;
    });
    ~erroneusMakeTrackDef.value.asBytes;
    "ERRONEUS_COMPILE_OK".postln;
    if(~erroneusMakeClockDef.isNil, {
        Error("Shared server clock SynthDef factory was not loaded").throw;
    });
    ~erroneusMakeClockDef.value.asBytes;
    ~erroneusMakeMetronomeDef.value.asBytes;
    ~erroneusMakeMasterDef.value.asBytes;
    ~erroneusMakeTrackOutDef.value.asBytes;
    // Every registered insert module compiles, and its metadata is consistent.
    if(~erroneusInsertKinds != [\filter, \eq], { Error("Insert chain must be filter then EQ").throw; });
    [[\eq, \eq550], [\filter, \multimode]].do({ |pair|
        if(~erroneusInsertModule.value(*pair).isNil or: { ~erroneusInsertDefaultModuleId.value(pair[0]) != pair[1] }, {
            Error(pair[1] ++ " must be registered and the " ++ pair[0] ++ " default").throw;
        });
    });
    [\multimode, \ladder, \comb].do({ |id|
        if(~erroneusInsertModule.value(\filter, id).isNil, { Error("Filter model " ++ id ++ " missing").throw; });
    });
    ~erroneusInsertSlots.do({ |slot|
        slot[\modules].do({ |m|
            var def = m[\makeDef] !? { |make| make.value };
            var keys = m[\params].collect(_[\key]);
            var tag = slot[\kind] ++ "." ++ m[\id];
            if(def.notNil, {
                def.asBytes;
                if(def.allControlNames.collect(_.name).includes(\bus).not, { Error(tag ++ " needs a bus control").throw; });
                (slot[\modControls] ? []).do({ |k|
                    if(def.allControlNames.collect(_.name).includes(k).not, { Error(tag ++ " lacks modulation control " ++ k).throw; });
                });
                keys.do({ |k| if(def.allControlNames.collect(_.name).includes(k).not, { Error(tag ++ " lacks control " ++ k).throw; }); });
            });
            (m[\bands].collect(_[\keys]).flatten ++ m[\switches]).do({ |k|
                if(keys.includes(k).not, { Error(tag ++ " lays out unknown param " ++ k).throw; });
            });
            m[\params].do({ |p|
                if(p[\steps].notNil, {
                    if(p[\steps].includes(p[\default]).not or: { p[\steps] != p[\steps].copy.sort }, {
                        Error(tag ++ "." ++ p[\key] ++ " needs ascending steps holding its default").throw;
                    });
                }, {
                    if(p[\spec].isKindOf(ControlSpec).not or: { p[\spec].constrain(p[\default]) != p[\default] } or: { p[\names].notNil }, {
                        Error(tag ++ "." ++ p[\key] ++ " needs steps, or a ControlSpec holding its default").throw;
                    });
                });
            });
        });
    });
    if(~erroneusLoopBeats != [0.25, 0.5, 1, 2, 4, 8, 16, 32, 64], { Error("Invalid loop lengths").throw; });
    // Region cycling and loop phase both assume each length divides the 64-beat cycle.
    if(~erroneusLoopBeats.any({ |b| ((64 / b) - (64 / b).round).abs > 1e-9 }), {
        Error("Loop lengths must divide the 64-beat cycle").throw;
    });
    if(~erroneusRegionPush.isNil or: { ~erroneusSetDirectRate.isNil } or: { ~erroneusSetEdgeFade.isNil }, {
        Error("Playback region API was not installed").throw;
    });
    if(~erroneusSetSamplePlayback.isNil or: { ~erroneusSetMetronome.isNil }, { Error("Missing playback API").throw; });
    ~erroneusLoopBeats.do({ |n| if((64 % n) != 0, { Error("Loop does not divide master cycle").throw; }); });
    if(~erroneusClockDivisions != [0, 1, 2, 4, 8, 16], {
        Error("Shared clock division options changed").throw;
    });
    if(~erroneusModSyncDivisions != [0, 1, 2, 4, 8, 16], {
        Error("Shared modulation sync divisions changed").throw;
    });
    if(~erroneusResetClock.isNil or: { ~erroneusSetModSyncDivision.isNil }, {
        Error("Clock reset or modulation sync setter missing").throw;
    });
    // Envelopes: every field is a track control with a default in the store,
    // every clock interval divides the 64-beat cycle, and envelopes start disconnected.
    {
        var controls = ~erroneusMakeTrackDef.value.allControlNames.collect(_.name);
        var defaults = ~erroneusDefaultParams.value(0);
        4.do({ |env|
            ~erroneusEnvParamFields.do({ |field|
                var name = ~erroneusEnvParamName.value(env, field);
                if(controls.includes(name).not or: { defaults[name].isNil }, { Error("Envelope control " ++ name ++ " missing").throw; });
                if(~erroneusEnvNormalize.value(field, defaults[name], defaults[~erroneusEnvParamName.value(env, \sync)]) != defaults[name], {
                    Error("Envelope default " ++ name ++ " is not a valid value").throw;
                });
            });
            if(defaults[~erroneusEnvParamName.value(env, \target)] != 0, { Error("Envelopes must start disconnected").throw; });
        });
        // Every destination has a range control whose default is a valid value.
        if(~erroneusModDestinations.size != ~erroneusModTargetMax, { Error("One range entry per destination").throw; });
        ~erroneusModDestinations.do({ |d, i|
            var name = ~erroneusModRangeName.value(i + 1);
            if(controls.includes(name).not or: { defaults[name] != d[\range] }
                or: { ~erroneusModRangeNormalize.value(i + 1, d[\range]) != d[\range] }, {
                Error("Modulation range " ++ name ++ " missing or invalid").throw;
            });
        });
        ~erroneusEnvDivisions.do({ |d| if((64 % (4 / d)) != 0, { Error("Envelope interval does not divide master cycle").throw; }); });
        if(~erroneusEnvNormalize.value(\division, 3) != 4 or: { ~erroneusEnvNormalize.value(\attack, 0.2, 1) != 0.25 }
            or: { ~erroneusEnvNormalize.value(\attack, 0.2, 0) != 0.2 } or: { ~erroneusEnvNormalize.value(\target, 20) != ~erroneusModTargetMax }, {
            Error("Envelope values do not snap or clip").throw;
        });
    }.value;
    // Math-only reference test: 120 BPM, 4 grains/beat, 2.1 seconds
    // at 48 kHz has 16 subdivision boundaries. This does NOT prove
    // scsynth scheduling or audio bus/UGen behavior.
    {
        var beatCount = 0.0, lastGrid = 0.0, grid, ticks = 0;
        ((48000 * 2) + 4800).do({
            beatCount = (beatCount + (120 / (60.0 * 48000))).wrap(0, 4);
            grid = (beatCount.frac * 4).frac;
            if(grid < (lastGrid - 0.1), { ticks = ticks + 1; });
            lastGrid = grid;
        });
        if(ticks != 16, {
            Error("Clock reference model missed subdivision boundaries").throw;
        });
    }.value;
    "ERRONEUS_CLOCK_REFERENCE_OK".postln;
    ~erroneusSetTempo.value(136);
    if(~erroneusBPM != 136, {
        Error("Tempo setter failed to store valid BPM").throw;
    });
    ~erroneusSetTempo.value(999);
    if(~erroneusBPM != 136, {
        Error("Tempo setter must reject out-of-range BPM").throw;
    });
    ~erroneusSetClockRunning.value(0);
    if(~erroneusClockRunning != 0, {
        Error("Clock pause setter failed").throw;
    });
    ~erroneusSetClockRunning.value(1);
    "ERRONEUS_CLOCK_COMPILE_OK".postln;
    ~erroneusGuiCompileOnly = true;
    thisProcess.interpreter.executeFile("erroneus-gui.scd");
    if(~erroneusOpenGUI.isNil, {
        Error("Erroneus GUI function was not loaded").throw;
    });
    "ERRONEUS_GUI_COMPILE_OK".postln;
    ~erroneusMainGuiCompileOnly = true;
    thisProcess.interpreter.executeFile("erroneus-main-gui.scd");
    if(~erroneusOpenMainGUI.isNil, {
        Error("Erroneus main GUI function was not loaded").throw;
    });
    "ERRONEUS_MAIN_GUI_COMPILE_OK".postln;
    ~erroneusModGuiCompileOnly = true;
    thisProcess.interpreter.executeFile("erroneus-mod-gui.scd");
    if(~erroneusOpenModGUI.isNil, {
        Error("Erroneus modulation GUI function was not loaded").throw;
    });
    if(~erroneusModTargetNames.size != (~erroneusModTargetMax + 1) or: { ~erroneusModTargetNames[~erroneusModTargetGrainSync] != "Grain sync" }
        or: { ~erroneusModTargetNames[~erroneusModTargetFilterCutoff] != "Filter cutoff" }, {
        Error("Expected Off plus 14 modulation destinations, ending with Grain sync and Filter cutoff").throw;
    });
    if(~erroneusEnvDivisionNames.size != ~erroneusEnvDivisions.size or: { ~erroneusEnvTriggerNames.size != ~erroneusEnvTriggers.size }, {
        Error("Envelope menus must match the engine's divisions and triggers").throw;
    });
    if(~erroneusModControlName.value(0, \wave) != \mod1Wave, {
        Error("Modulator control naming mismatch").throw;
    });
    if(~erroneusModControlName.value(3, \depth) != \mod4Depth, {
        Error("Fourth modulator control naming mismatch").throw;
    });
    if(~erroneusModStates.every({ |tracks|
        tracks.every({ |slot| (slot[\depth] == 0) and: { slot[\target] == 0 } })
    }).not, {
        Error("Modulators must start disconnected and silent").throw;
    });
    "ERRONEUS_MOD_COMPILE_OK".postln;
    // The sample manager lives in erroneus-v0.scd and uses the same
    // idle placeholder buffers for unloaded tracks.
    if(~erroneusLoadSample.isNil, {
        Error("Sample loading API was not installed").throw;
    });
    if(~erroneusUnloadSample.isNil, {
        Error("Sample buffer lifecycle API was not installed").throw;
    });
    if(~erroneusSampleMaxFrames != 16777216, {
        Error("Unexpected full-file BufRd frame-addressing guard").throw;
    });
    if(~erroneusSampleMemoryBudgetMiB <= 0, {
        Error("Sample memory budget must be positive").throw;
    });
    if(~erroneusSampleReservedBytes != 0, {
        Error("Sample memory reservations must start empty").throw;
    });
    if(~erroneusLaunchStems.isNil or: { ~erroneusSampleCommit.isNil }, {
        Error("Stereo stem launch or paired-buffer commit API missing").throw;
    });
    if(~erroneusSampleValidTrack.value(0), {
        Error("Track access must be disabled before boot").throw;
    });
    thisProcess.interpreter.executeFile("erroneus-waveform.scd");
    if(~erroneusWaveformAnalyze.isNil or: { ~erroneusWaveformSync.isNil }, {
        Error("Waveform analysis did not load").throw;
    });
    ~erroneusSampleGuiCompileOnly = true;
    thisProcess.interpreter.executeFile("erroneus-sample-gui.scd");
    if(~erroneusOpenSampleGUI.isNil or: { ~erroneusSampleRefresh.isNil }, {
        Error("Sample GUI did not load").throw;
    });
    "ERRONEUS_SAMPLE_COMPILE_OK".postln;
}, { |error|
    "ERRONEUS_COMPILE_FAILED".postln;
    error.reportError;
    exitCode = 1;
});
exitCode.exit;
)
