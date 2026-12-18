// Headless checks of the command layer (erroneus-control.scd): registry
// consistency with the track SynthDef and the parameter store, normalization,
// dispatch, validation, change notifications, track selection, insert
// parameters, panic and reset track. Placeholder tracks stand in for the
// synths (nil ignores .set), so no server or audio device is needed.
// Run from the repository root: sclang -D tests/control.scd
(
var fail = { |msg| Error(msg).throw };
var near = { |a, b, tol = 1e-4| (a - b).abs <= tol };
var heard = List.new;
var expect = { |what, key, track, value, source|
    if(heard.any({ |n| n[0] == key and: { n[1] == track } and: { n[2] == value } and: { n[3] == source } }).not, {
        fail.(what ++ ": no notification " ++ [key, track, value, source] ++ " in " ++ heard)
    });
};

~erroneusCompileOnly = true;
thisProcess.interpreter.executeFile("erroneus-v0.scd");
thisProcess.interpreter.executeFile("erroneus-sequence.scd");
try({
    var controls, storeKeys, defaults;
    if(~erroneusDispatch.isNil or: { ~erroneusParams.isNil }, { fail.("command layer was not loaded") });

    // Registry: every parameter-store entry is registered and is a track
    // synth control (level lives on the output strip); defaults are valid.
    controls = ~erroneusMakeTrackDef.value.allControlNames.collect(_.name);
    defaults = ~erroneusDefaultParams.value(2);
    storeKeys = defaults.keys;
    storeKeys.do({ |key|
        var info = ~erroneusParams[key];
        if(info.isNil or: { info[\scope] != \track }, { fail.("store key " ++ key ++ " is not registered") });
        if(key != \amp and: { controls.includes(key).not }, { fail.(key ++ " is not a track synth control") });
    });
    ~erroneusParamOrder.do({ |key|
        var info = ~erroneusParams[key], d;
        [\scope, \label, \kind, \get, \set, \default].do({ |f| if(info[f].isNil, { fail.(key ++ " lacks " ++ f) }) });
        4.do({ |t|
            d = ~erroneusParamDefault.value(key, if(info[\scope] == \track, t));
            if(~erroneusParamConstrain.value(info, d, t) != d, { fail.(key ++ " default " ++ d ++ " is not a valid value") });
        });
        if(info[\names].notNil and: { info[\names].size != info[\steps].size }, { fail.(key ++ " names do not match steps") });
    });
    ~erroneusParamKeys.do({ |key|
        var info = ~erroneusParams[key];
        if(~erroneusParamRanges[key] != [info[\lo], info[\hi]], { fail.(key ++ " project range differs from registry") });
    });
    // Smoothing: each track synth control's lag is its glide time.
    ~erroneusMakeTrackDef.value.allControlNames.do({ |c|
        var want = ~erroneusParamLag.value(c.name);
        if((c.lag ? 0) != want, { fail.("control " ++ c.name ++ " lag " ++ c.lag ++ ", expected " ++ want) });
    });
    if(~erroneusParamLag.value(\drive) != 0.05 or: { ~erroneusParamLag.value(\position) != 0 }
        or: { ~erroneusParamLag.value(\mod2Depth) != 0.05 } or: { ~erroneusParamLag.value(\mod2Target) != 0 }, {
        fail.("continuous controls are smoothed; position and discrete controls are not") });
    // The glide is configurable, globally and per parameter, for the next engine start.
    ~erroneusSmoothTime = 0.12;
    ~erroneusSmoothOverrides[\pitch] = 0;
    {
        var lags = ();
        ~erroneusMakeTrackDef.value.allControlNames.do({ |c| lags[c.name] = c.lag ? 0 });
        if(lags[\drive] != 0.12 or: { lags[\pitch] != 0 } or: { lags[\position] != 0 }, {
            fail.("smoothing settings must reach the SynthDef: " ++ [lags[\drive], lags[\pitch]]) });
    }.value;
    ~erroneusSmoothTime = 0.05;
    ~erroneusSmoothOverrides.clear;
    if(~erroneusParams[\pitch][\modTarget] != 4 or: { ~erroneusParams[\amp][\modTarget].notNil }, {
        fail.("modulation destination IDs") });

    // Normalization: positions map back onto the same value.
    ~erroneusParamOrder.do({ |key|
        var info = ~erroneusParams[key], t = if(info[\scope] == \track, 1);
        var v = ~erroneusParamDefault.value(key, t), n = ~erroneusParamToNormal.value(info, v, t);
        var back = ~erroneusParamFromNormal.value(info, n, t);
        if(n.isNumber.not or: { n < 0 } or: { n > 1 }, { fail.(key ++ " normalized " ++ n) });
        if(if(back.isNumber, { near.(back, v, 1e-3 * (v.abs.max(1))).not }, { back != v }), {
            fail.(key ++ " round trip " ++ v ++ " -> " ++ n ++ " -> " ++ back) });
    });
    if(near.(~erroneusParamFromNormal.value(~erroneusParams[\grainDur], 0.5), (0.018 * 1.3).sqrt).not, {
        fail.("grain length must use its exponential warp") });
    if(~erroneusParamFromNormal.value(~erroneusParams[\grainDivision], 0.6) != 4, { fail.("stepped normalization") });
    if(~erroneusParamToNormal.value(~erroneusParams[\env1Attack], 1, 0) != (6 / 10), {
        fail.("synced envelope times step through beat lengths") });

    // Placeholder engine state.
    ~erroneusTracks = Array.fill(4, nil);
    ~erroneusTrackDivisions = Array.fill(4, 0);
    ~erroneusTrackMutes = Array.fill(4, 0);
    ~erroneusSubscribe.value(\test, { |key, track, value, source| heard.add([key, track, value, source]) });

    // Set, clamp, notify with the source.
    if(~erroneusDispatch.value(\set, [0, \grainDur, 0.5], \test).not, { fail.("set failed") });
    if(~erroneusGet.value(\grainDur, 0) != 0.5 or: { ~erroneusTrackParams[0][\grainDur] != 0.5 }, { fail.("store not updated") });
    expect.("set", \grainDur, 0, 0.5, \test);
    ~erroneusDispatch.value(\set, [0, \grainDur, 99], \test);
    if(~erroneusGet.value(\grainDur, 0) != 1.3, { fail.("out-of-range value must clamp") });
    ~erroneusDispatch.value(\set, [3, \mod2Wave, 2.7], \test);
    if(~erroneusGet.value(\mod2Wave, 3) != 3, { fail.("stepped value must snap") });
    // Rejections leave the store alone.
    if(~erroneusDispatch.value(\set, [0, \nonsense, 1], \test), { fail.("unknown parameter accepted") });
    if(~erroneusDispatch.value(\set, [0, \grainDur, "x"], \test), { fail.("non-number accepted") });
    if(~erroneusDispatch.value(\set, [7, \grainDur, 0.3], \test), { fail.("invalid track accepted") });
    if(~erroneusDispatch.value(\set, [0, \grainDur], \test), { fail.("wrong argument count accepted") });
    if(~erroneusDispatch.value(\explode, [], \test), { fail.("unknown command accepted") });
    if(~erroneusGet.value(\grainDur, 0) != 1.3, { fail.("a rejected command changed the store") });

    // Normalized set.
    ~erroneusDispatch.value(\setNormalized, [1, \root, 0.5], \mpd32);
    if(near.(~erroneusGet.value(\root, 1), (40 * 1000).sqrt, 0.01).not, { fail.("normalized set") });
    if(near.(~erroneusGetNormalized.value(\root, 1), 0.5).not, { fail.("normalized read") });
    expect.("normalized set", \root, 1, ~erroneusGet.value(\root, 1), \mpd32);

    // Direct engine calls notify too, as \api; the source does not leak.
    heard.clear;
    ~erroneusSetParam.value(2, \space, 0.4);
    expect.("direct set", \space, 2, 0.4, \api);
    ~erroneusSetTempo.value(97);
    expect.("tempo", \bpm, nil, 97, \api);
    if(~erroneusGet.value(\bpm) != 97, { fail.("global read") });

    // Selected track.
    heard.clear;
    ~erroneusDispatch.value(\selectTrack, [2], \keyboard);
    expect.("select", \selectedTrack, nil, 2, \keyboard);
    ~erroneusDispatch.value(\set, [\selected, \pitch, -2], \keyboard);
    if(~erroneusGet.value(\pitch, 2) != -2 or: { ~erroneusGet.value(\pitch, \selected) != -2 }, { fail.("selected track target") });
    if(~erroneusDispatch.value(\selectTrack, [4], \keyboard) or: { ~erroneusSelectedTrack != 2 }, { fail.("track 5 selected") });

    // A failing subscriber does not stop the others.
    ~erroneusSubscribe.value(\broken, { Error("boom").throw });
    heard.clear;
    ~erroneusDispatch.value(\set, [0, \drive, 0.3], \test);
    expect.("after a failing subscriber", \drive, 0, 0.3, \test);
    ~erroneusUnsubscribe.value(\broken);

    // Insert parameters address the slot's current module.
    heard.clear;
    if(~erroneusGet.value('filter.cutoff', 1) != 20000, { fail.("filter cutoff default") });
    ~erroneusDispatch.value(\set, [1, 'filter.cutoff', 800], \test);
    if(~erroneusInsertStates[\filter][1][\settings][\multimode][\cutoff] != 800, { fail.("insert parameter not stored") });
    expect.("insert parameter", 'filter.cutoff', 1, 800, \test);
    ~erroneusDispatch.value(\set, [1, \filter, \ladder], \test);
    expect.("insert module", \filter, 1, \ladder, \test);
    if(~erroneusGet.value('filter.cutoff', 1) != 20000, { fail.("insert address must follow the current module") });
    if(~erroneusDispatch.value(\set, [1, \filter, \nonexistent], \test), { fail.("unknown module accepted") });
    if(~erroneusDispatch.value(\set, [1, 'filter.nonsense', 1], \test), { fail.("unknown insert parameter accepted") });

    // Panic: muted, levels kept, sequencers stopped, clock paused.
    ~erroneusSetClockRunning.value(1);
    ~erroneusSetParam.value(0, \amp, 0.6);
    ~erroneusSeqFor.value(1)[\playing] = true;
    heard.clear;
    if(~erroneusDispatch.value(\panic, [], \keyboard).not, { fail.("panic failed") });
    if(~erroneusTrackMutes != [1, 1, 1, 1], { fail.("panic must mute every track") });
    if(~erroneusGet.value(\amp, 0) != 0.6, { fail.("panic must keep levels") });
    if(~erroneusSequences[1][\playing], { fail.("panic must stop sequencers") });
    if(~erroneusClockRunning != 0, { fail.("panic must pause the clock") });
    expect.("panic", \running, nil, 0, \keyboard);
    expect.("panic", \mute, 3, 1, \keyboard);

    // Reset track: main parameters, grain sync and inserts; modulators kept.
    ~erroneusDispatch.value(\set, [1, \grainDivision, 8], \test);
    ~erroneusDispatch.value(\set, [1, \mod1Depth, 0.7], \test);
    ~erroneusDispatch.value(\resetTrack, [1], \test);
    if(~erroneusGet.value(\root, 1) != 80.0 or: { ~erroneusGet.value(\grainDivision, 1) != 0 }, { fail.("reset track parameters") });
    if(~erroneusGet.value(\filter, 1) != \multimode or: { ~erroneusGet.value('filter.cutoff', 1) != 20000 }, { fail.("reset track inserts") });
    if(~erroneusGet.value(\mod1Depth, 1) != 0.7, { fail.("reset track must keep modulators") });

    // Onset snap belongs to the engine: stored position stays raw.
    ~erroneusDispatch.value(\set, [3, \snap, 1], \test);
    if(~erroneusSnapOnsets[3].not or: { ~erroneusGet.value(\snap, 3) != 1 }, { fail.("snap on") });
    ~erroneusDispatch.value(\set, [3, \position, 0.42], \test);
    if(~erroneusGet.value(\position, 3) != 0.42, { fail.("position must be stored raw") });
    ~erroneusDispatch.value(\set, [3, \snap, false], \test);
    if(~erroneusSnapOnsets[3], { fail.("snap off") });

    // Performance keys.
    4.do({ |t| ~erroneusSetTrackMute.value(t, 0) });
    ~erroneusSetClockRunning.value(1);
    heard.clear;
    if(~erroneusPerformanceKey.value($2, 0, 50, 50).not or: { ~erroneusSelectedTrack != 1 }, { fail.("key 2 selects track 2") });
    expect.("key", \selectedTrack, nil, 1, \keyboard);
    ~erroneusPerformanceKey.value($M, 0, 77, 77);
    if(~erroneusTrackMutes != [0, 1, 0, 0], { fail.("M mutes the selected track") });
    ~erroneusPerformanceKey.value($m, 0, 109, 77);
    if(~erroneusTrackMutes != [0, 0, 0, 0], { fail.("M again unmutes it") });
    ~erroneusPerformanceKey.value($p, 0, 112, 80);
    if(~erroneusClockRunning != 0, { fail.("P pauses") });
    ~erroneusPerformanceKey.value($p, 0, 112, 80);
    if(~erroneusClockRunning != 1, { fail.("P resumes") });
    if(~erroneusPerformanceKey.value($3, ~erroneusCommandModifiers, 51, 51) or: { ~erroneusSelectedTrack != 1 }, {
        fail.("modified keys are not performance keys") });
    if(~erroneusPerformanceKey.value($x, 0, 120, 88), { fail.("x is not a performance key") });
    ~erroneusPerformanceKey.value(27.asAscii, 0, 27, 16777216);
    if(~erroneusTrackMutes != [1, 1, 1, 1] or: { ~erroneusClockRunning != 0 }, { fail.("Esc panics") });

    // Region banks: a selection change writes the bank the track is not
    // playing and points the track at it; while a switch is pending it
    // rewrites the pending bank, never the one playing.
    {
        var writes = List.new, sets = List.new, valid = ~erroneusSampleValidTrack, spansOf = ~erroneusWaveformSelectedSpans;
        var table = { |bank| IdentityDictionary(know: true).put(\setn, { |self, at, values| writes.add(bank) }) };
        ~erroneusSampleValidTrack = { true };
        ~erroneusWaveformSelectedSpans = { [[0, 100]] };
        ~erroneusRegionBuffers = Array.fill(4, { [table.(0), table.(1)] });
        ~erroneusRegionCumBuffers = Array.fill(4, { [table.(0), table.(1)] });
        ~erroneusRegionCounts = Array.fill(4, 0);
        ~erroneusTracks = Array.fill(4, { IdentityDictionary(know: true).put(\set, { |self ...args| sets.add(args) }) });
        ~erroneusRegionResetBanks.value;
        ~erroneusRegionPush.value(1);
        if(writes.asArray != [1, 1] or: { sets.last != [\regionCount1, 1, \regionBank, 1] }, {
            fail.("the first change writes bank 1: " ++ [writes, sets]) });
        ~erroneusRegionPush.value(1);
        if(writes.asArray != [1, 1, 1, 1], { fail.("a pending bank is rewritten, not the playing one: " ++ writes) });
        ~erroneusRegionActiveBank[1] = 1;  // the track reports the switch
        ~erroneusRegionPush.value(1);
        if(writes.last != 0 or: { sets.last != [\regionCount, 1, \regionBank, 0] }, {
            fail.("after the switch bank 0 is written: " ++ [writes, sets]) });
        if(~erroneusRegionTable.value([[0, 100]]).size != 128 or: { ~erroneusRegionTable.value([[0, 100]])[2] != ~erroneusRegionPad }, {
            fail.("region tables are padded past the last pair") });
        ~erroneusSampleValidTrack = valid;
        ~erroneusWaveformSelectedSpans = spansOf;
        ~erroneusTracks = Array.fill(4, nil);
    }.value;

    // Rate limit: a stand-in synth records what reaches the server.
    Routine({
        var sent = List.new, node = IdentityDictionary(know: true).put(\set, { |self ...args| sent.add(args) });
        try({
            ~erroneusResetParamSends.value;
            ~erroneusTracks = [nil, node, nil, nil];
            ~erroneusSetParam.value(1, \drive, 0.1);
            if(sent.size != 1, { fail.("the first value is sent at once") });
            [0.2, 0.3, 0.4, 0.5].do({ |v| ~erroneusSetParam.value(1, \drive, v) });
            if(~erroneusGet.value(\drive, 1) != 0.5, { fail.("the store takes every value at once") });
            if(sent.size != 1, { fail.("values within the interval wait: " ++ sent) });
            ~erroneusSetParam.value(1, \space, 0.7);
            if(sent.size != 2, { fail.("each parameter has its own interval") });
            0.1.wait;
            if(sent.asArray != [[\drive, 0.1], [\space, 0.7], [\drive, 0.5]], {
                fail.("after the interval only the last value is sent: " ++ sent) });
            ~erroneusSetParam.value(1, \drive, 0.6);
            if(sent.size != 4, { fail.("a value after a quiet interval is sent at once: " ++ sent) });
            "ERRONEUS_CONTROL_TEST_OK".postln;
        }, { |e| e.errorString.postln; e.dumpBackTrace; "ERROR: control test failed".postln; });
        0.exit;
    }).play(SystemClock);
}, { |e| e.errorString.postln; e.dumpBackTrace; "ERROR: control test failed".postln; 0.exit; });
)
