// Render the filter models offline and check what they do to steady sines:
// left 200 Hz, right 5 kHz, both at 0.25, written to a track bus that the
// filter processes in place, as in the engine. Each model runs in its own
// pass so its state starts clean.
(
var rate = 48000, dir = Platform.defaultTempDir;
var fail = { |message| Error(message).throw };
var render, db, crest, checks, data;

try({
    ~erroneusCompileOnly = true;
    thisProcess.interpreter.executeFile("erroneus-v0.scd");

    // Render one model with timed n_set changes; returns [left, right].
    render = { |id, sets|
        var module = ~erroneusInsertModule.value(\filter, id);
        var scorePath = dir +/+ ("erroneus-filter-" ++ id ++ ".osc"), outPath = dir +/+ ("erroneus-filter-" ++ id ++ ".wav");
        var events, result, file, frames;
        if(module.isNil, { fail.value("filter model " ++ id ++ " was not registered") });
        events = List[
            [0.0, [\d_recv, SynthDef(\filterTestSource, { |bus = 0|
                Out.ar(bus, [SinOsc.ar(200), SinOsc.ar(5000)] * 0.25)
            }).asBytes]],
            [0.0, [\d_recv, SynthDef(\filterTestTap, { |bus = 0| Out.ar(0, In.ar(bus, 2)) }).asBytes]],
            [0.0, [\d_recv, module[\makeDef].value.asBytes]],
            [0.0, [\s_new, \filterTestSource, 1000, 1, 0, \bus, 30]],
            [0.0, [\s_new, module[\defName], 1001, 3, 1000, \bus, 30]
                ++ ~erroneusInsertModuleDefaults.value(\filter, id).asKeyValuePairs],
            [0.0, [\s_new, \filterTestTap, 1002, 3, 1001, \bus, 30]]
        ];
        sets.do({ |pair| events.add([pair[0], [\n_set, 1001] ++ pair[1]]) });
        events.add([(sets.collect(_[0]).maxItem ? 0) + 0.5, [\c_set, 0, 0]]);
        Score(events.asArray).writeOSCFile(scorePath);
        result = ("scsynth -N" + scorePath.quote + "_" + outPath.quote + rate
            + "WAV float -i 0 -o 2 > /dev/null 2>&1").systemCmd;
        if(result != 0, { fail.value("scsynth filter render failed for " ++ id ++ ": " ++ result) });
        file = SoundFile.openRead(outPath);
        frames = FloatArray.newClear(file.numFrames * 2);
        file.readData(frames);
        file.close;
        frames.unlace(2)
    };
    // Level change in dB against the 0.25 input, after the glides settle
    // (0.2-0.45 s into each half second).
    db = { |segment, channel|
        var first = ((segment * 0.5 + 0.2) * rate).asInteger, last = ((segment * 0.5 + 0.45) * rate).asInteger;
        (data[channel].copyRange(first, last).abs.maxItem / 0.25).ampdb
    };
    // RMS over peak: 0.71 for a sine, nearer 1 as it is squared off.
    crest = { |segment, channel|
        var first = ((segment * 0.5 + 0.2) * rate).asInteger, last = ((segment * 0.5 + 0.45) * rate).asInteger;
        var x = data[channel].copyRange(first, last);
        (x.squared.mean.sqrt / x.abs.maxItem).ampdb
    };
    checks = List.new;

    data = render.(\multimode, [
        [0.5, [\cutoff, 1000]],
        [1.0, [\mode, 2]],
        [1.5, [\on, 0]],
        [2.0, [\on, 1, \mode, 1, \cutoff, 200, \res, 0.8]],
        [2.5, [\mode, 3, \res, 0]]
    ]);
    checks.addAll([
        ["multimode default (LP open) is transparent at 200 Hz", db.(0, 0), -0.1, 0.1],
        ["multimode default (LP open) is transparent at 5 kHz", db.(0, 1), -0.3, 0.3],
        ["LP 1 kHz passes 200 Hz", db.(1, 0), -0.5, 0.5],
        ["LP 1 kHz cuts 5 kHz by about 28 dB", db.(1, 1), -32, -24],
        ["HP 1 kHz cuts 200 Hz", db.(2, 0), -32, -24],
        ["HP 1 kHz passes 5 kHz", db.(2, 1), -0.5, 0.5],
        ["filter out bypasses", db.(3, 0), -0.1, 0.1],
        // Like an analog SVF, resonance peaks the band (as it does the lowpass).
        ["resonant BP at 200 Hz boosts 200 Hz", db.(4, 0), 10, 25],
        ["resonant BP at 200 Hz rejects 5 kHz", db.(4, 1), -60, -20],
        ["notch at 200 Hz removes 200 Hz", db.(5, 0), -200, -30],
        ["notch at 200 Hz leaves 5 kHz", db.(5, 1), -0.5, 0.5]
    ]);

    // Fast sweeps: cutoff jumps 20 Hz <-> 20 kHz (as from a fast knob flick)
    // must be no louder than a slow sweep over the same range, which is what
    // resonance alone gives. Direct-form biquads reached 10-650x the input.
    [\multimode, \ladder].do({ |id|
        [[0, 0], [0, 0.7], [2, 0.7]].do({ |c|
            var peakOf = { data.collect({ |ch| ch.abs.maxItem }).maxItem }, fast, slow;
            data = render.(id, [[0.0, [\mode, c[0], \res, c[1], \cutoff, 20]]]
                ++ 12.collect({ |i| [0.1 + (i * 0.08), [\cutoff, if(i.even, 20000, 20)]] }));
            fast = peakOf.value;
            // 20 Hz -> 20 kHz -> 20 Hz in 1 ms steps over 2.4 s.
            data = render.(id, [[0.0, [\mode, c[0], \res, c[1], \cutoff, 20]]]
                ++ 2400.collect({ |i| [0.1 + (i * 0.001), [\cutoff, 20 * (1000 ** (1 - ((i - 1200).abs / 1200)))]] }));
            slow = peakOf.value;
            checks.add([id ++ " mode " ++ c[0] ++ " res " ++ c[1] ++ ": fast sweep vs slow sweep",
                (fast / slow).ampdb, -60, 3]);
        });
    });

    data = render.(\ladder, [
        [0.5, [\cutoff, 1000]],
        [1.0, [\cutoff, 200, \res, 0.9]],
        [1.5, [\cutoff, 20000, \res, 0, \drive, 1]]
    ]);
    checks.addAll([
        ["ladder default is transparent at 200 Hz", db.(0, 0), -0.1, 0.1],
        ["ladder default is nearly transparent at 5 kHz", db.(0, 1), -0.5, 0.1],
        ["ladder 1 kHz cuts 5 kHz by more than 24 dB", db.(1, 1), -200, -24],
        ["ladder resonance lifts its cutoff", db.(2, 0), 3, 20],
        ["drive keeps the level near unity", db.(3, 0), -3, 3],
        ["drive squares off the sine (crest vs -3 dB for a sine)", crest.(3, 0), -1.5, 0],
        ["no drive leaves the sine's crest", crest.(0, 0), -3.1, -2.9]
    ]);

    data = render.(\comb, [
        [0.5, [\freq, 200, \feedback, 0.9, \mix, 1]],
        [1.0, [\mix, 0]]
    ]);
    checks.addAll([
        ["comb at 200 Hz rings 200 Hz", db.(1, 0), 3, 20],
        ["comb mix 0 is dry", db.(2, 0), -0.1, 0.1],
        ["comb mix 0 is dry at 5 kHz", db.(2, 1), -0.1, 0.1]
    ]);

    checks.do({ |c|
        (c[0] ++ ": " ++ c[1].round(0.01) ++ " dB").postln;
        if(c[1] < c[2] or: { c[1] > c[3] }, { fail.value(c[0] ++ " out of range: " ++ c[1]) });
    });

    // Continuous parameters clip to their range; stepped ones snap.
    {
        var cut = ~erroneusInsertParamSpec.value(\filter, \multimode, \cutoff);
        var mode = ~erroneusInsertParamSpec.value(\filter, \multimode, \mode);
        if(~erroneusInsertSnap.value(cut, 99999) != 20000 or: { ~erroneusInsertSnap.value(cut, 1234.5) != 1234.5 }
            or: { ~erroneusInsertSnap.value(cut, "x") != 20000 }, { fail.value("cutoff clip") });
        if(~erroneusInsertSnap.value(mode, 2.4) != 2, { fail.value("mode snap") });
    }.value;
    "ERRONEUS_FILTER_RENDER_OK".postln;
    0.exit;
}, { |error| error.reportError; 1.exit; });
)
