// Exercise the real track, output strip, insert and master SynthDefs
// without an audio device. Each track writes its own bus (30 + 2i), the
// default filter (open) and EQ (flat) inserts process it in place, and its
// strip writes the mix (20).
(
var rate = 48000, dir = Platform.defaultTempDir;
var srcPath = dir +/+ "erroneus-gain-src.wav";
var scorePath = dir +/+ "erroneus-gain.osc";
var outPath = dir +/+ "erroneus-gain.wav";
var file, data, events, score, peak, defaultPeak, unityPeak, mixPeak, result;
var fail = { |message| Error(message).throw };

try({
    ~erroneusCompileOnly = true;
    thisProcess.interpreter.executeFile("erroneus-v0.scd");
    // Capture the first track's actual meter tap on a separate stereo output
    // in NRT, where OSC meter replies have no real-time client.
    ~erroneusMeterSignal = { |signal, enabled, id|
        if(id.isNumber.not, { Out.ar(2, signal * (id < 0.5)); });
    };

    // A steady signal makes the gain comparisons independent of musical content.
    file = SoundFile.new.headerFormat_("WAV").sampleFormat_("float")
        .numChannels_(1).sampleRate_(rate);
    file.openWrite(srcPath);
    file.writeData(FloatArray.fill(rate, { |i| sin(2pi * 440 * i / rate) * 0.5 }));
    file.close;

    events = List[
        [0.0, [\d_recv, ~erroneusMakeClockDef.value.asBytes]],
        [0.0, [\d_load, { // too large for one OSC message: load it from a file
                ~erroneusMakeTrackDef.value.writeDefFile(dir); dir +/+ "erroneusTrack.scsyndef" }.value]],
        [0.0, [\d_recv, ~erroneusMakeTrackOutDef.value.asBytes]],
        [0.0, [\d_recv, ~erroneusInsertModule.value(\filter, \multimode)[\makeDef].value.asBytes]],
        [0.0, [\d_recv, ~erroneusInsertModule.value(\eq, \eq550)[\makeDef].value.asBytes]],
        [0.0, [\d_recv, ~erroneusMakeMasterDef.value.asBytes]],
        [0.0, [\b_allocRead, 0, srcPath]],
        [0.0, [\b_alloc, 1, 1024]],
        [0.0, [\b_alloc, 2, 8192]],
        [0.0, [\b_alloc, 3, rate]],
        [0.0, [\g_new, 1]],
        [0.0, [\s_new, \erroneusClock, 1000, 0, 1, \phaseBus, 10]]
    ];
    4.do({ |i|
        var args = [
            \out, 30 + (2 * i), \clockPhaseBus, 10, \voice, i,
            \sampleBuf, 0, \sampleRightBuf, 0, \loaded, 1,
            \grainMix, 0, \ringMix, 0, \drive, 0, \space, 0,
            \seqTimeBuf, 1, \seqParamBuf, 2
        ];
        events.add([0.01, [\s_new, \erroneusTrack, 1101 + i, 1, 1] ++ args]);
        events.add([0.01, [\s_new, \erroneusFilterMultimode, 1301 + i, 3, 1101 + i, \bus, 30 + (2 * i)]]);
        events.add([0.01, [\s_new, \erroneusEq550, 1201 + i, 3, 1301 + i, \bus, 30 + (2 * i)]]);
    });
    // Strips, addressed as 1001-1004, follow every track and insert.
    // Track 1 uses the SynthDef default level; the other tracks start at 0.
    4.do({ |i|
        events.add([0.01, [\s_new, \erroneusTrackOut, 1001 + i, 1, 1, \in, 30 + (2 * i), \out, 20, \voice, i]
            ++ if(i > 0, { [\amp, 0] }, { [] })]);
    });
    events.add([0.01, [\s_new, \erroneusMaster, 1010, 1, 1, \mixBus, 20]]);
    events.add([0.5, [\n_set, 1001, \amp, 1]]);
    3.do({ |i| events.add([1.0, [\n_set, 1002 + i, \amp, 1]]) });
    4.do({ |i| events.add([1.5, [\n_set, 1001 + i, \mute, 1]]) });
    events.add([2.0, [\n_set, 1001, \mute, 0]]);
    4.do({ |i| events.add([2.5, [\n_set, 1001 + i, \mute, 0, \amp, 0]]) });
    events.add([3.0, [\c_set, 0, 0]]);

    score = Score(events.asArray);
    score.writeOSCFile(scorePath);
    result = ("scsynth -N" + scorePath.quote + "_" + outPath.quote + rate
        + "WAV float -i 2 -o 4 -m 131072 > /dev/null 2>&1").systemCmd;
    if(result != 0, { fail.value("scsynth gain render failed: " ++ result) });
    file = SoundFile.openRead(outPath);
    data = FloatArray.newClear(file.numFrames * 4);
    file.readData(data);
    file.close;

    data = data.unlace(4);
    peak = { |start, end, channel = 0|
        var first = (start * rate).asInteger, last = (end * rate).asInteger - 1;
        data[channel].copyRange(first, last).abs.maxItem.max(
            data[channel + 1].copyRange(first, last).abs.maxItem
        )
    };
    defaultPeak = peak.value(0.1, 0.4);
    unityPeak = peak.value(0.6, 0.9);
    mixPeak = peak.value(1.1, 1.4);
    [defaultPeak, unityPeak, mixPeak].postln;
    if(defaultPeak < 0.10 or: { defaultPeak > 0.14 }, { fail.value("Default track level outside expected range") });
    if((unityPeak / defaultPeak - 4).abs > 0.1, { fail.value("Unity level should be four times the default") });
    if(mixPeak < 0.8 or: { peak.value(0, 3) > 0.951 }, { fail.value("Master mix should limit overlapping tracks") });
    if(peak.value(1.7, 1.9) > 0.001, { fail.value("Track mute must silence the mix") });
    if((peak.value(1.7, 1.9, 2) - unityPeak).abs > 0.005, {
        fail.value("Muted track must retain its post-fader meter signal")
    });
    if((peak.value(2.1, 2.4) - unityPeak).abs > 0.005, {
        fail.value("Unmuting one track must restore its previous level")
    });
    if(peak.value(2.7, 2.9) > 0.001, { fail.value("Zero track levels must mute the mix") });
    "ERRONEUS_GAIN_RENDER_OK".postln;
    0.exit;
}, { |error| error.reportError; 1.exit; });
)
