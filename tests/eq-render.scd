// Render the 550 EQ module offline and check what it does to steady sines:
// left 1 kHz, right 40 Hz, both at 0.25, written to a track bus that the EQ
// processes in place, as in the engine.
(
var rate = 48000, dir = Platform.defaultTempDir;
var scorePath = dir +/+ "erroneus-eq.osc", outPath = dir +/+ "erroneus-eq.wav";
var file, data, events, result, peak, db, checks;
var fail = { |message| Error(message).throw };

try({
    ~erroneusCompileOnly = true;
    thisProcess.interpreter.executeFile("erroneus-v0.scd");
    if(~erroneusInsertModule.value(\eq, \eq550).isNil, { fail.value("550 EQ module was not registered") });

    events = List[
        [0.0, [\d_recv, SynthDef(\eqTestSource, { |bus = 0|
            Out.ar(bus, [SinOsc.ar(1000), SinOsc.ar(40)] * 0.25)
        }).asBytes]],
        [0.0, [\d_recv, SynthDef(\eqTestTap, { |bus = 0| Out.ar(0, In.ar(bus, 2)) }).asBytes]],
        [0.0, [\d_recv, ~erroneusInsertModule.value(\eq, \eq550)[\makeDef].value.asBytes]],
        [0.0, [\s_new, \eqTestSource, 1000, 1, 0, \bus, 30]],
        [0.0, [\s_new, \erroneusEq550, 1001, 3, 1000, \bus, 30]],
        [0.0, [\s_new, \eqTestTap, 1002, 3, 1001, \bus, 30]],
        [0.5, [\n_set, 1001, \lmfFreq, 1000, \lmfGain, 12]],
        [1.0, [\n_set, 1001, \on, 0]],
        [1.5, [\n_set, 1001, \on, 1, \lmfGain, -12]],
        [2.0, [\n_set, 1001, \lmfGain, 0, \lfFreq, 200, \lfGain, 12]],
        [2.5, [\n_set, 1001, \lfShelf, 1]],
        [3.0, [\c_set, 0, 0]]
    ];
    Score(events.asArray).writeOSCFile(scorePath);
    result = ("scsynth -N" + scorePath.quote + "_" + outPath.quote + rate
        + "WAV float -i 0 -o 2 > /dev/null 2>&1").systemCmd;
    if(result != 0, { fail.value("scsynth EQ render failed: " ++ result) });
    file = SoundFile.openRead(outPath);
    data = FloatArray.newClear(file.numFrames * 2);
    file.readData(data);
    file.close;
    data = data.unlace(2);

    // Level change in dB against the 0.25 input, measured after the
    // parameter glides settle (0.15-0.45 s into each half second).
    peak = { |segment, channel|
        var first = ((segment * 0.5 + 0.15) * rate).asInteger, last = ((segment * 0.5 + 0.45) * rate).asInteger;
        data[channel].copyRange(first, last).abs.maxItem
    };
    db = { |segment, channel| (peak.value(segment, channel) / 0.25).ampdb };
    checks = [
        ["flat EQ is transparent at 1 kHz", db.(0, 0), -0.1, 0.1],
        ["flat EQ is transparent at 40 Hz", db.(0, 1), -0.1, 0.1],
        ["LMF +12 dB at 1 kHz", db.(1, 0), 11.5, 12.5],
        ["LMF boost leaves 40 Hz alone", db.(1, 1), -0.3, 0.3],
        ["EQ out bypasses", db.(2, 0), -0.1, 0.1],
        ["LMF -12 dB at 1 kHz", db.(3, 0), -12.5, -11.5],
        ["LF peak at 200 Hz barely touches 40 Hz", db.(4, 1), 0, 4],
        ["LF shelf at 200 Hz lifts 40 Hz by about 12 dB", db.(5, 1), 10.5, 13.5]
    ];
    checks.do({ |c|
        (c[0] ++ ": " ++ c[1].round(0.01) ++ " dB").postln;
        if(c[1] < c[2] or: { c[1] > c[3] }, { fail.value(c[0] ++ " out of range: " ++ c[1]) });
    });

    // Snapping to the module's steps.
    {
        var gain = ~erroneusInsertParamSpec.value(\eq, \eq550, \lmfGain), f = ~erroneusInsertParamSpec.value(\eq, \eq550, \lfFreq);
        if(~erroneusInsertSnap.value(gain, 7.4) != 6 or: { ~erroneusInsertSnap.value(gain, 99) != 12 }, { fail.value("gain snap") });
        if(~erroneusInsertSnap.value(f, 120) != 100 or: { ~erroneusInsertSnap.value(f, "x") != 100 }, { fail.value("frequency snap") });
    }.value;
    "ERRONEUS_EQ_RENDER_OK".postln;
    0.exit;
}, { |error| error.reportError; 1.exit; });
)
