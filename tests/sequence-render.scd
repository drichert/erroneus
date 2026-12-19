// Renders the track synth and its output strip offline (no audio device, scsynth in NRT mode) with a
// sequence and checks when and what it plays. 120 BPM: one beat is 0.5 s.
(
var rate = 48000, fail = { |m| Error(m).throw };
var dir, wavPath, render, rms, zc, seq, snd, table, id, hitsAbove;
try({
    ~erroneusCompileOnly = true;
    thisProcess.interpreter.executeFile("erroneus-v0.scd");
    thisProcess.interpreter.executeFile("erroneus-sequence.scd");
    dir = Platform.defaultTempDir;
    wavPath = dir +/+ "erroneus-seq-src.wav";
    // Mono source, 4 s: 0-1 s 440 Hz, 1-2 s 1000 Hz, 2-4 s silence.
    {
        var data, file;
        data = FloatArray.fill(rate * 4, { |i| var t = i / rate;
            if(t < 1, { sin(2pi * 440 * t) * 0.5 }, { if(t < 2, { sin(2pi * 1000 * t) * 0.5 }, { 0 }) }) });
        file = SoundFile.new.headerFormat_("WAV").sampleFormat_("float").numChannels_(1).sampleRate_(rate);
        file.openWrite(wavPath); file.writeData(data); file.close;
    }.value;

    // Render 4 s of the sequence on one track; returns the left channel.
    // extra: more score commands (e.g. a mid-render table swap).
    render = { |seq, name, extra = #[]|
        var table, padded, score, scorePath, outPath, result, file, data, left;
        table = ~erroneusSeqTable.value(seq, rate * 4);
        padded = ~erroneusSeqPadded.value(table);
        scorePath = dir +/+ ("erroneus-seq-" ++ name ++ ".osc");
        outPath = dir +/+ ("erroneus-seq-" ++ name ++ ".wav");
        score = Score([
            [0.0, [\d_recv, ~erroneusMakeClockDef.value.asBytes]],
            [0.0, [\d_load, { // too large for one OSC message: load it from a file
                ~erroneusMakeTrackDef.value.writeDefFile(dir); dir +/+ "erroneusTrack.scsyndef" }.value]],
            [0.0, [\d_recv, ~erroneusMakeTrackOutDef.value.asBytes]],
            [0.0, [\b_allocRead, 0, wavPath]],
            [0.0, [\b_alloc, 1, 1024]],
            [0.0, [\b_alloc, 2, 1024 * 8]],
            [0.0, [\b_alloc, 3, rate * 2]],
            [0.0, [\b_setn, 1, 0, 1024] ++ padded[0]],
            [0.0, [\b_setn, 2, 0, 1024 * 8] ++ padded[1]],
            [0.0, [\g_new, 1]],
            // Phase bus 10 is private (outputs 0-1, inputs 2-3).
            [0.0, [\s_new, \erroneusClock, 1000, 0, 1, \phaseBus, 10, \bpm, 120]],
            [0.01, [\s_new, \erroneusTrackOut, 1002, 1, 1, \in, 20, \out, 0, \amp, 0.5]],
            [0.01, [\s_new, \erroneusTrack, 1001, 2, 1002, \out, 20, \clockPhaseBus, 10,
                \sampleBuf, 0, \sampleRightBuf, 0, \loaded, 1, \grainMix, 0, \ringMix, 0,
                \drive, 0, \space, 0,
                \seqOn, 1, \seqTimeBuf, 1, \seqParamBuf, 2, \seqBeats, table[\beats], \bpm, 120]],
            [4.0, [\c_set, 0, 0]]
        ] ++ extra);
        score.writeOSCFile(scorePath);
        result = ("scsynth -N" + scorePath.quote + "_" + outPath.quote + rate
            + "WAV int16 -i 2 -o 2 -m 131072 > /dev/null 2>&1").systemCmd;
        if(result != 0 or: { File.exists(outPath).not }, { fail.value("scsynth NRT render failed (" ++ result ++ ")") });
        file = SoundFile.openRead(outPath);
        data = FloatArray.newClear(file.numFrames * 2);
        file.readData(data);
        file.close;
        left = FloatArray.fill(file.numFrames, { |i| data[i * 2] });
        left
    };
    rms = { |snd, t0, t1|
        var sum = 0.0, n = 0;
        (t0 * rate).asInteger.to((t1 * rate).asInteger - 1).do({ |i| sum = sum + (snd[i] ** 2); n = n + 1; });
        (sum / n).sqrt
    };
    zc = { |snd, t0, t1|
        var n = 0, last = 0.0;
        (t0 * rate).asInteger.to((t1 * rate).asInteger - 1).do({ |i|
            if((last <= 0) and: { snd[i] > 0 }, { n = n + 1; });
            last = snd[i];
        });
        n / (t1 - t0)
    };

    // 1. A, rest, B (one beat each) loops every 1.5 s.
    seq = ~erroneusSeqNew.value;
    ~erroneusSeqSetStepDiv.value(seq, 1);
    ~erroneusSeqSync.value(seq, [[0, rate], [rate, rate * 2]]);
    ~erroneusSeqInsertRest.value(seq, 1);
    if(~erroneusSeqTable.value(seq, rate * 4)[\hits] != 2, { fail.value("expected 2 hits") });
    snd = render.value(seq, "abr");
    if(rms.value(snd, 0.05, 0.45) < 0.05, { fail.value("step A silent") });
    if((zc.value(snd, 0.05, 0.45) - 440).abs > 30, { fail.value("step A pitch " ++ zc.value(snd, 0.05, 0.45)) });
    if(rms.value(snd, 0.55, 0.95) > 0.002, { fail.value("rest not silent: " ++ rms.value(snd, 0.55, 0.95)) });
    if(rms.value(snd, 1.05, 1.45) < 0.05, { fail.value("step B silent") });
    if((zc.value(snd, 1.05, 1.45) - 1000).abs > 60, { fail.value("step B pitch " ++ zc.value(snd, 1.05, 1.45)) });
    if(rms.value(snd, 1.55, 1.95) < 0.05, { fail.value("sequence did not loop") });
    if((zc.value(snd, 1.55, 1.95) - 440).abs > 30, { fail.value("loop restarted on wrong step") });
    if(rms.value(snd, 2.05, 2.45) > 0.002, { fail.value("second rest not silent") });

    // 2. A 0.25 s region in a 0.5 s step: stops at the region end, or plays
    //    on for the tail when one is set. (Source keeps sounding to 1 s.)
    seq = ~erroneusSeqNew.value;
    ~erroneusSeqSetStepDiv.value(seq, 1);
    ~erroneusSeqSync.value(seq, [[0, rate div: 4]]);
    ~erroneusSeqInsertRest.value(seq);
    ~erroneusSeqInsertRest.value(seq);
    snd = render.value(seq, "notail");
    if(rms.value(snd, 0.05, 0.2) < 0.05, { fail.value("short region silent") });
    if(rms.value(snd, 0.3, 0.45) > 0.002, { fail.value("region must stop at its end without a tail") });
    id = seq[\steps][0][\id];
    ~erroneusSeqSetTail.value(seq, id, 1);          // one step = 0.5 s past the region end
    snd = render.value(seq, "tail");
    if(rms.value(snd, 0.3, 0.45) < 0.05, { fail.value("tail not playing past region end") });
    if(rms.value(snd, 0.55, 0.7) < 0.05, { fail.value("tail should run on into the next step") });
    if(rms.value(snd, 0.8, 0.95) > 0.002, { fail.value("tail never ended") });

    // 3. Roll: 4 hits in one 0.5 s step; each hit is 0.125 s (slot-limited) so
    //    the step is a pulse train: gaps between hits are silent after the
    //    region (0.25 s long) is cut to the slot.
    seq = ~erroneusSeqNew.value;
    ~erroneusSeqSetStepDiv.value(seq, 1);
    ~erroneusSeqSync.value(seq, [[0, rate]]);
    ~erroneusSeqInsertRest.value(seq);
    ~erroneusSeqSetRepeat.value(seq, seq[\steps][0][\id], (rate: 4, decay: 0.5));
    table = ~erroneusSeqTable.value(seq, rate * 4);
    if(table[\hits] != 4, { fail.value("roll should make 4 hits") });
    snd = render.value(seq, "roll");
    // Decay 0.5: each hit half as loud as the one before.
    if(rms.value(snd, 0.0, 0.12) < (2 * rms.value(snd, 0.25, 0.37) * 0.9), { fail.value("roll amplitude must fall per hit") });
    if(rms.value(snd, 0.6, 0.9) > 0.002, { fail.value("roll step should be followed by silence") });

    // 4. Adding a step while playing must not sound it at once: it plays when
    //    the sequence reaches it. A, rest, rest, rest is swapped at 0.75 s (mid
    //    step 1) for A, B, B, rest. B at step 1 has passed and stays silent until
    //    the next loop; B at step 2 still plays on time at 1.0 s.
    seq = ~erroneusSeqNew.value;
    ~erroneusSeqSetStepDiv.value(seq, 1);
    ~erroneusSeqSync.value(seq, [[0, rate]]);
    3.do({ ~erroneusSeqInsertRest.value(seq) });
    table = ~erroneusSeqNew.value;
    ~erroneusSeqSetStepDiv.value(table, 1);
    ~erroneusSeqSync.value(table, [[0, rate], [rate, rate * 2], [rate, rate * 2]]);
    ~erroneusSeqInsertRest.value(table);
    if(~erroneusSeqTable.value(table, rate * 4)[\beats] != ~erroneusSeqTable.value(seq, rate * 4)[\beats],
        { fail.value("swap test needs equal lengths") });
    table = ~erroneusSeqPadded.value(~erroneusSeqTable.value(table, rate * 4));
    snd = render.value(seq, "swap", [
        [0.0, [\b_alloc, 4, 1024]],
        [0.0, [\b_alloc, 5, 1024 * 8]],
        [0.0, [\b_setn, 4, 0, 1024] ++ table[0]],
        [0.0, [\b_setn, 5, 0, 1024 * 8] ++ table[1]],
        [0.75, [\n_set, 1001, \seqTimeBuf, 4, \seqParamBuf, 5]]
    ]);
    if(rms.value(snd, 0.05, 0.45) < 0.05, { fail.value("swap: step A silent") });
    if(rms.value(snd, 0.8, 0.95) > 0.002, { fail.value("swap: added step played when entered: " ++ rms.value(snd, 0.8, 0.95)) });
    if(rms.value(snd, 1.05, 1.45) < 0.05, { fail.value("swap: step ahead of the playhead did not play") });
    if((zc.value(snd, 1.05, 1.45) - 1000).abs > 60, { fail.value("swap: wrong region at step 2") });
    if(rms.value(snd, 2.55, 2.95) < 0.05, { fail.value("swap: added step silent on the next loop") });

    "ERRONEUS_SEQUENCE_RENDER_OK".postln;
}, { |e| e.errorString.postln; "ERROR: sequence render test failed".postln; });
0.exit;
)
