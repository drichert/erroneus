// Headless checks of the MIDI adapter (erroneus-midi.scd): the MPD32 map
// against the registry and the preset, pickup (catch and jump), release on
// changes from elsewhere and on track selection, presses and named actions,
// MMC transport, ignored messages, selection morph, pads and the rate limit. No
// device or server: messages go straight to ~erroneusMidiHandle, and a
// stand-in clock replaces time.
// Run from the repository root: sclang -D tests/midi.scd
(
var fail = { |msg| Error(msg).throw };
var near = { |a, b, tol = 1e-3| (a - b).abs <= tol };
var cc = { |num, value| ~erroneusMidiHandle.value(\cc, 0, num, value) };
var now = 0, pending = List.new;
var advance = { |dt|
    now = now + dt;
    pending.copy.do({ |p| if(p[0] <= now, { pending.remove(p); p[1].value }) });
};

~erroneusCompileOnly = true;
thisProcess.interpreter.executeFile("erroneus-v0.scd");
thisProcess.interpreter.executeFile("erroneus-waveform.scd");
try({
    var map, heard = List.new, entry;
    if(~erroneusMidiHandle.isNil, { fail.("MIDI adapter was not loaded") });
    ~erroneusMidiNow = { now };
    ~erroneusMidiClock = (sched: { |self, delta, func| pending.add([now + delta, func]) });
    ~erroneusMidiMaxHz = 0;

    // The map: every parameter binding names a registered parameter, every
    // command exists, and its CC numbers are the Erroneus preset's control bank A
    // (and knob bank B) on channel 1, each used once.
    map = ~erroneusMidiMaps[\mpd32];
    map[\bindings].do({ |b|
        case
        { b[\param].notNil } {
            if(~erroneusParams[b[\param]].isNil and: { ~erroneusInsertParamInfo.value(b[\param], 0).isNil }, {
                fail.(b[\label] ++ " binds unknown parameter " ++ b[\param]) });
        }
        { b[\command].notNil } {
            var c = ~erroneusCommands[b[\command]];
            // velocity: true appends the press value.
            if(c.isNil or: { c[\args].size != ((b[\args] ? []).size + (b[\velocity] == true).binaryValue) }, {
                fail.(b[\label] ++ " has a bad command") });
        }
        { b[\action].notNil } { if(~erroneusMidiActions[b[\action]].isNil, { fail.(b[\label] ++ " has no action") }) }
        { fail.(b[\label] ++ " has no target") };
    });
    {
        var ccs = map[\bindings].select({ |b| b[\msg] == \cc });
        var allowed = (20..27) ++ [3, 9] ++ (14..19) ++ [52, 53, 54, 55, 57, 58, 59, 60] ++ [28, 29, 30, 31, 35, 41, 46, 47];
        if(ccs.any({ |b| b[\chan] != 0 or: { allowed.includes(b[\num]).not } }), { fail.("CC outside the preset") });
        if(ccs.collect(_[\num]).asSet.size != ccs.size, { fail.("a CC is bound twice") });
        if(map[\bindings].select({ |b| b[\param] == \amp }).collect(_[\num]) != [20, 22, 24, 26], {
            fail.("faders 1, 3, 5, 7 are track levels") });
        if(map[\bindings].select({ |b| b[\param] == \selectionMorph }).collect(_[\track]) != [0, 1, 2, 3], {
            fail.("faders 2, 4, 6, 8 morph tracks 1-4") });
        // Pads: notes 36-99 on channel 1, 16 per bank, bank = track.
        {
            var pads = map[\bindings].select({ |b| b[\msg] == \note });
            if(pads.collect(_[\num]) != (36..99) or: { pads.any({ |b| b[\chan] != 0 }) }, { fail.("pads are notes 36-99") });
            if(pads.collect({ |b| b[\args] }) != (0..63).collect({ |i| [i div: 16, i % 16] }), {
                fail.("pad bank A-D is track 1-4, pads 1-16 in order") });
            if(pads.any({ |b| b[\command] != \pad or: { b[\velocity] != true } }), { fail.("pads hit with velocity") });
        }.value;
    }.value;

    // Placeholder engine state.
    ~erroneusTracks = Array.fill(4, nil);
    ~erroneusTrackDivisions = Array.fill(4, 0);
    ~erroneusTrackMutes = Array.fill(4, 0);
    ~erroneusClockRunning = 1;
    ~erroneusSubscribe.value(\test, { |key, track, value, source| heard.add([key, track, value, source]) });
    ~erroneusMidiUse.value(\mpd32);

    // Level faders are linear in dB, as in the main window: 0.25 (-12 dB) sits at 0.8.
    if(near.(~erroneusGetNormalized.value(\amp, 0), 0.8).not or: { ~erroneusParamFromNormal.value(~erroneusParams[\amp], 0) != 0 }, {
        fail.("level uses the -60 to 0 dB fader curve, silent at the bottom") });
    // Catch: fader 1 (track 1 level) is ignored until it reaches the value.
    cc.(20, 60);
    if(~erroneusGet.value(\amp, 0) != 0.25, { fail.("an uncaught fader must not jump") });
    if(~erroneusMidiWaiting.value.any({ |w| w[1] == \amp and: { w[2] == 0 } and: { w[3] == \up } }).not, {
        fail.("waiting controls are listed with their direction: " ++ ~erroneusMidiWaiting.value) });
    ~erroneusMidiEndpoint = (device: "test");
    if(~erroneusMidiStatusText.value != "MIDI: Akai MPD32. Pickup: Fader 1 Level T1 up", {
        fail.("status names the waiting control: " ++ ~erroneusMidiStatusText.value) });
    ~erroneusMidiEndpoint = nil;
    cc.(20, 80);
    if(~erroneusGet.value(\amp, 0) != 0.25, { fail.("still below the value") });
    // Moving past the value catches it, and the position applies.
    cc.(20, 115);
    if(near.(~erroneusGet.value(\amp, 0), ~erroneusLevelAmp.value(115 / 127)).not, { fail.("crossing the value must catch it") });
    if(heard.last != [\amp, 0, ~erroneusLevelAmp.value(115 / 127), \mpd32], { fail.("MIDI changes carry the source \\mpd32: " ++ heard.last) });
    cc.(20, 120);
    if(near.(~erroneusGet.value(\amp, 0), ~erroneusLevelAmp.value(120 / 127)).not, { fail.("a caught fader follows") });
    // A change from elsewhere releases it.
    ~erroneusDispatch.value(\set, [0, \amp, 0.9], \mainPanel);
    if(~erroneusMidiWaiting.value.notEmpty, { fail.("a released control is not waiting until it moves") });
    cc.(20, 121);
    if(~erroneusGet.value(\amp, 0) != 0.9, { fail.("a change from a window releases the fader") });
    // Arriving within the tolerance catches it too.
    cc.(20, 125);
    if(near.(~erroneusGet.value(\amp, 0), ~erroneusLevelAmp.value(125 / 127)).not, { fail.("reaching the value catches it") });
    // A change without a notification is noticed on the next move.
    ~erroneusTrackParams[0][\amp] = 0.1;
    cc.(20, 126);
    if(~erroneusTrackParams[0][\amp] != 0.1, { fail.("an unannounced change releases the fader") });

    // Selected-track knobs: knob A1 is density of the selected track.
    ~erroneusDispatch.value(\selectTrack, [0], \test);
    {
        var n = ~erroneusGetNormalized.value(\density, 0), v = (n * 127).round;
        cc.(3, v);
        cc.(3, v + 10);
        if(near.(~erroneusGetNormalized.value(\density, 0), (v + 10) / 127).not, { fail.("knob A1 controls density") });
        // Selecting another track releases selected-track bindings but not the faders.
        cc.(20, 84); cc.(20, 86);
        ~erroneusDispatch.value(\selectTrack, [2], \keyboard);
        cc.(3, 127);
        if(~erroneusGet.value(\density, 2) != ~erroneusParamDefault.value(\density, 2), {
            fail.("after a selection change the knob picks up again") });
        cc.(20, 90);
        if(near.(~erroneusGet.value(\amp, 0), ~erroneusLevelAmp.value(90 / 127)).not, { fail.("fixed-track faders stay caught") });
    }.value;

    // Knob A1 sets the grain division while the selected track's grains are
    // synced (density does nothing then), and density again when they are free.
    {
        var setDiv = ~erroneusSetTrackDivision, sel = ~erroneusGet.value(\selectedTrack), d;
        // Placeholder for the engine-side setter, which needs a running track.
        ~erroneusSetTrackDivision = { |t, v|
            ~erroneusTrackDivisions[t] = v;
            ~erroneusNotifyChange.value(\grainDivision, t, v);
        };
        ~erroneusDispatch.value(\selectTrack, [1], \keyboard);
        ~erroneusDispatch.value(\set, [1, \grainDivision, 4], \mainPanel);
        d = ~erroneusGet.value(\density, 1);
        // 1/16 is the middle of 1/4 ... 1/64, so the knob catches at 64.
        cc.(3, 64);
        cc.(3, 127);
        if(~erroneusGet.value(\grainDivision, 1) != 16, { fail.("knob A1 sets the grain division when synced") });
        if(~erroneusGet.value(\density, 1) != d, { fail.("density is left alone when synced") });
        if(heard.last[3] != \mpd32, { fail.("the division change carries the MIDI source") });
        cc.(3, 0);
        if(~erroneusGet.value(\grainDivision, 1) != 1, { fail.("the bottom of knob A1 is 1/4, not Free") });
        // Switching to Free elsewhere releases the knob; it then picks up density.
        // (Density sits higher than 20 / 127; moving to 20 does not cross it.)
        ~erroneusDispatch.value(\set, [1, \grainDivision, 0], \mainPanel);
        cc.(3, 20);
        if(~erroneusGet.value(\grainDivision, 1) != 0 or: { ~erroneusGet.value(\density, 1) != d }, {
            fail.("after switching to Free the knob waits to pick up density") });
        cc.(3, 127);
        if(near.(~erroneusGetNormalized.value(\density, 1), 1).not, { fail.("then crossing density catches it") });
        ~erroneusSetTrackDivision = setDiv;
        ~erroneusDispatch.value(\selectTrack, [sel], \keyboard);
    }.value;

    // Jump bindings apply at once.
    ~erroneusMidiMaps[\jumpTest] = (pickup: \jump, bindings: [(msg: \cc, chan: nil, num: 90, param: \drive, track: 1)]);
    ~erroneusMidiUse.value(\jumpTest);
    ~erroneusMidiHandle.value(\cc, 5, 90, 127);
    if(~erroneusGet.value(\drive, 1) != 1, { fail.("jump pickup applies at once, on any channel when chan is nil") });
    ~erroneusMidiUse.value(\mpd32);

    // Insert parameters follow the module: filter.res exists for Multimode,
    // not for Comb, where the knob is skipped quietly.
    ~erroneusInsertStates[\filter][2][\module] = \comb;
    if(~erroneusMidiHandle.value(\cc, 0, 53, 64).not, { fail.("knob B2 is bound") });
    ~erroneusInsertStates[\filter][2][\module] = \multimode;
    // A module change releases the slot's knobs.
    ~erroneusMidiBindings.detect({ |b| b[\param] == 'filter.res' })[\caught] = true;
    ~erroneusMidiOnChange.value(\filter, 2, \ladder, \mainPanel);
    if(~erroneusMidiBindings.detect({ |b| b[\param] == 'filter.res' })[\caught], { fail.("a module change releases") });

    // Switches: presses act, releases do not.
    cc.(29, 127); cc.(29, 0);
    if(~erroneusSelectedTrack != 1, { fail.("S2 selects track 2") });
    cc.(35, 127);
    if(~erroneusTrackMutes[1] != 1, { fail.("S5 mutes the selected track") });
    cc.(35, 0);
    if(~erroneusTrackMutes[1] != 1, { fail.("a release does nothing") });
    cc.(35, 127);
    if(~erroneusTrackMutes[1] != 0, { fail.("S5 again unmutes") });
    ~erroneusDispatch.value(\set, [1, \grainDur, 1], \test);
    cc.(41, 127);
    if(~erroneusGet.value(\grainDur, 1) != ~erroneusParamDefault.value(\grainDur, 1), { fail.("S6 resets the selected track") });
    cc.(47, 127);
    if(~erroneusTrackMutes != [1, 1, 1, 1] or: { ~erroneusClockRunning != 0 }, { fail.("S8 panics") });

    // Transport through MMC only: play, stop, stop again resets.
    ~erroneusMidiSysex.value(Int8Array[-16, 127, 127, 6, 2, -9]);
    if(~erroneusClockRunning != 1, { fail.("MMC play resumes the clock") });
    ~erroneusMidiSysex.value([0xF0, 0x7F, 0x7F, 0x06, 0x01, 0xF7]);
    if(~erroneusClockRunning != 0, { fail.("MMC stop pauses the clock") });
    heard.clear;
    {
        var resets = 0;
        ~erroneusResetClock = { resets = resets + 1 };
        ~erroneusMidiSysex.value([0xF0, 0x7F, 0x7F, 0x06, 0x01, 0xF7]);
        ~erroneusMidiSysex.value([0xF0, 0x7F, 0x7F, 0x06, 0x05, 0xF7]);
        if(resets != 2 or: { ~erroneusClockRunning != 0 }, { fail.("a second stop and rewind go to bar 1") });
    }.value;
    // Other SysEx, unbound controls, notes and record are ignored.
    if(~erroneusMidiSysex.value([0xF0, 0x47, 0x00, 0x6C, 0x10, 0xF7]), { fail.("non-MMC SysEx is ignored") });
    if(~erroneusMidiSysex.value([0xF0, 0x7F, 0x7F, 0x06, 0x06, 0xF7]), { fail.("record is unbound") });
    if(cc.(1, 64) or: { ~erroneusMidiHandle.value(\cc, 3, 20, 64) }, { fail.("unbound CCs and channels are ignored") });

    // Selection morph is a registered track parameter, set through MIDI like
    // any other, and announced.
    entry = (status: \ready, frames: 1000, onsets: (1..9) * 100, detected: (1..9) * 100, selected: [0, 1, 2, 3]);
    ~erroneusWaveformSetsInit.value(entry);
    ~erroneusWaveformSetSave.value(entry);
    entry[\selected] = [6, 7, 8, 9];
    ~erroneusWaveformSetSave.value(entry);
    ~erroneusWaveformSetSlot.value(entry, \a, 0);
    ~erroneusWaveformSetSlot.value(entry, \b, 1);
    ~erroneusWaveforms = [nil, nil, entry, nil];
    if(~erroneusGet.value(\selectionMorph, 2) != 0 or: { entry[\selected] != [0, 1, 2, 3] }, { fail.("morph starts at A") });
    if(~erroneusGet.value(\selectionMorph, 0) != 0, { fail.("without a waveform the morph reads 0") });
    if(~erroneusDispatch.value(\set, [0, \selectionMorph, 0.5], \test).not, { fail.("setting it without a waveform is harmless") });
    cc.(25, 0); cc.(25, 127);
    if(~erroneusGet.value(\selectionMorph, 2) != 1 or: { entry[\selected] != [6, 7, 8, 9] }, {
        fail.("fader 6 morphs track 3 to B: " ++ entry[\selected]) });
    if(heard.any({ |h| h == [\selectionMorph, 2, 1, \mpd32] }).not, { fail.("the morph is announced") });

    // Pads. Track 3 has the waveform above (regions every 100 frames), with
    // R0-R3 selected; a stand-in synth records the jumps.
    {
        var jumps = List.new, gainAt = { |v| ~erroneusPadVelocityGain.value(v / 127) };
        var jumpTo = { |s, e, g| [\jumpStart, s, \jumpEnd, e, \jumpGain, g, \t_jump, 1] };
        ~erroneusTracks = Array.fill(4, { IdentityDictionary(know: true).put(\set, { |self ...args| jumps.add(args) }) });
        entry[\selected] = [0, 1, 2, 3];
        heard.clear;
        // Bank C pad 2 (note 69): track 3's second selected region, R1, at full gain.
        if(~erroneusMidiHandle.value(\note, 0, 69, 127).not, { fail.("pad C2 is bound") });
        if(jumps.last != jumpTo.(100, 200, 1), { fail.("pad C2 jumps to R1 at full gain: " ++ jumps.last) });
        if(near.(~erroneusGet.value(\position, 2), 0.1).not, { fail.("a pad moves Position to the region start") });
        if(heard.any({ |h| h[0] == \position and: { h[3] == \mpd32 } }).not, { fail.("a pad hit is announced with the source \\mpd32") });
        // A soft hit plays its region quieter, down to the velocity range; Level is untouched.
        {
            var level = ~erroneusGet.value(\amp, 2);
            ~erroneusMidiHandle.value(\note, 0, 68, 1);
            if(jumps.last[0..3] != [\jumpStart, 0, \jumpEnd, 100] or: { near.(jumps.last[5], gainAt.(1)).not }, {
                fail.("pad C1 jumps to R0 at the velocity's gain: " ++ jumps.last) });
            if(near.(gainAt.(1).ampdb, ~erroneusPadVelocityRangeDb.neg, 0.3).not, {
                fail.("the softest hit is about the velocity range below full") });
            if(~erroneusGet.value(\amp, 2) != level, { fail.("a pad hit leaves Level alone") });
        }.value;
        // A note off (velocity 0) does nothing.
        jumps.clear;
        ~erroneusMidiHandle.value(\note, 0, 68, 0);
        if(jumps.notEmpty, { fail.("a release does nothing") });
        // Pad 5 with four regions selected has no region: nothing happens.
        ~erroneusMidiHandle.value(\note, 0, 72, 100);
        if(jumps.notEmpty, { fail.("a pad past the selected regions does nothing") });
        // With nothing selected, pad N is the file's Nth region.
        entry[\selected] = [];
        ~erroneusMidiHandle.value(\note, 0, 72, 127);
        if(jumps.last != jumpTo.(400, 500, 1), { fail.("pad C5 jumps to the file's R4: " ++ jumps.last) });
        // A track without a ready waveform has no pad regions.
        jumps.clear;
        ~erroneusMidiHandle.value(\note, 0, 36, 100);
        if(jumps.notEmpty, { fail.("a pad on a track without regions does nothing") });
        // The command checks its arguments.
        if(~erroneusDispatch.value(\pad, [2, 16, 1], \test) or: { ~erroneusDispatch.value(\pad, [5, 0, 1], \test) }, {
            fail.("pads 0-15 on tracks 0-3 only") });
        // Pad timing is a track parameter: now (0) or next boundary (1).
        ~erroneusPadTimings = Array.fill(4, 0);
        if(~erroneusDispatch.value(\set, [2, \padTiming, 1], \test).not or: { ~erroneusGet.value(\padTiming, 2) != 1 }
            or: { jumps.last != [\padTiming, 1] }, { fail.("pad timing is set per track") });
        ~erroneusTracks = Array.fill(4, nil);
    }.value;

    // Rate limit: at most ~erroneusMidiMaxHz dispatches per binding; the
    // latest held value follows when the interval ends.
    ~erroneusMidiMaxHz = 50;
    heard.clear;
    {
        var levels = { heard.select({ |h| h[0] == \amp and: { h[1] == 3 } }).collect(_[2]) };
        ~erroneusDispatch.value(\set, [3, \amp, 0], \test);
        heard.clear;
        cc.(26, 0);
        [10, 20, 30].do({ |v| cc.(26, v) });
        if(levels.value.size != 1, { fail.("values within the interval are held: " ++ levels.value) });
        advance.(0.019);
        if(levels.value.size != 1, { fail.("nothing before the interval ends") });
        advance.(0.002);
        if(levels.value.size != 2 or: { near.(levels.value.last, ~erroneusLevelAmp.value(30 / 127)).not }, {
            fail.("the latest value follows: " ++ levels.value) });
        advance.(0.1);
        cc.(26, 40);
        if(levels.value.size != 3, { fail.("a value after a quiet interval is sent at once") });
    }.value;

    "ERRONEUS_MIDI_TEST_OK".postln;
}, { |e| e.errorString.postln; e.dumpBackTrace; "ERROR: MIDI test failed".postln; });
0.exit;
)
