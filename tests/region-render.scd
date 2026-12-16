// Renders the track synth and its output strip offline (scsynth NRT, no audio device) with playback
// regions (#19) and checks what Free, Sync, Retrigger and Sync All (#41) play. 120 BPM: one
// beat is 0.5 s. The strip's limiter delays output by 2 x 10 ms lookahead.
(
var rate = 48000, lat = 0.02, fail = { |m| Error(m).throw };
var dir, wavPath, render, rms, zc, peak, snd, a, b, hard, soft, joint, body, start, end;
try({
    ~erroneusCompileOnly = true;
    thisProcess.interpreter.executeFile("erroneus-v0.scd");
    dir = Platform.defaultTempDir;
    wavPath = dir +/+ "erroneus-region-src.wav";
    // Mono source, 4 s: 0-1 s 440 Hz, 1-2 s 1000 Hz, 2-4 s silence.
    {
        var data, file;
        data = FloatArray.fill(rate * 4, { |i| var t = i / rate;
            if(t < 1, { sin(2pi * 440 * t) * 0.5 }, { if(t < 2, { sin(2pi * 1000 * t) * 0.5 }, { 0 }) }) });
        file = SoundFile.new.headerFormat_("WAV").sampleFormat_("float").numChannels_(1).sampleRate_(rate);
        file.openWrite(wavPath); file.writeData(data); file.close;
    }.value;
    a = [0, rate div: 4];                 // 0-0.25 s, 440 Hz
    b = [rate, rate + (rate div: 4)];     // 1-1.25 s, 1000 Hz

    // Render 2 s of one track; regions are [start, end] frame pairs.
    render = { |name, regions, args|
        var score, scorePath, outPath, result, file, data;
        scorePath = dir +/+ ("erroneus-region-" ++ name ++ ".osc");
        outPath = dir +/+ ("erroneus-region-" ++ name ++ ".wav");
        score = Score([
            [0.0, [\d_recv, ~erroneusMakeClockDef.value.asBytes]],
            [0.0, [\d_recv, ~erroneusMakeTrackDef.value.asBytes]],
            [0.0, [\d_recv, ~erroneusMakeTrackOutDef.value.asBytes]],
            [0.0, [\b_allocRead, 0, wavPath]],
            [0.0, [\b_alloc, 1, 1024]],
            [0.0, [\b_alloc, 2, 1024 * 8]],
            [0.0, [\b_alloc, 4, 128]],
            [0.0, [\b_setn, 4, 0, regions.size * 2] ++ regions.flatten],
            [0.0, [\b_alloc, 5, 65]],
            [0.0, [\b_setn, 5, 0, 65] ++ ~erroneusRegionCumulative.value(regions)],
            [0.0, [\g_new, 1]],
            [0.0, [\s_new, \erroneusClock, 1000, 0, 1, \phaseBus, 10, \bpm, 120]],
            [0.01, [\s_new, \erroneusTrackOut, 1002, 1, 1, \in, 20, \out, 0, \amp, 0.5]],
            [0.01, [\s_new, \erroneusTrack, 1001, 2, 1002, \out, 20, \clockPhaseBus, 10,
                \sampleBuf, 0, \sampleRightBuf, 0, \loaded, 1, \grainMix, 0, \ringMix, 0,
                \drive, 0, \space, 0, \seqTimeBuf, 1, \seqParamBuf, 2, \bpm, 120,
                \regionBuf, 4, \regionCumBuf, 5, \regionCount, regions.size] ++ args],
            [2.0, [\c_set, 0, 0]]
        ]);
        score.writeOSCFile(scorePath);
        result = ("scsynth -N" + scorePath.quote + "_" + outPath.quote + rate
            + "WAV float -i 2 -o 2 -m 131072 > /dev/null 2>&1").systemCmd;
        if(result != 0 or: { File.exists(outPath).not }, { fail.value("scsynth NRT render failed (" ++ result ++ ")") });
        file = SoundFile.openRead(outPath);
        data = FloatArray.newClear(file.numFrames * 2);
        file.readData(data);
        file.close;
        FloatArray.fill(file.numFrames, { |i| data[i * 2] })
    };
    rms = { |snd, t0, t1|
        var sum = 0.0, n = 0;
        ((t0 + lat) * rate).asInteger.to(((t1 + lat) * rate).asInteger - 1).do({ |i| sum = sum + (snd[i] ** 2); n = n + 1; });
        (sum / n).sqrt
    };
    zc = { |snd, t0, t1|
        var n = 0, last = 0.0;
        ((t0 + lat) * rate).asInteger.to(((t1 + lat) * rate).asInteger - 1).do({ |i|
            if((last <= 0) and: { snd[i] > 0 }, { n = n + 1; });
            last = snd[i];
        });
        n / (t1 - t0)
    };
    peak = { |snd, t0, t1|
        ((t0 + lat) * rate).asInteger.to(((t1 + lat) * rate).asInteger - 1).collect({ |i| snd[i].abs }).maxItem
    };

    // 1. Retrigger cycles the regions, one per 0.25 s loop: B, A, B from 0.25 s.
    snd = render.value("cycle", [a, b], [\samplePlayback, 2, \sampleBeats, 0.5]);
    if((zc.value(snd, 0.3, 0.45) - 1000).abs > 60, { fail.value("loop 2 should play region B, got " ++ zc.value(snd, 0.3, 0.45)) });
    if((zc.value(snd, 0.55, 0.7) - 440).abs > 30, { fail.value("loop 3 should play region A, got " ++ zc.value(snd, 0.55, 0.7)) });
    if((zc.value(snd, 0.8, 0.95) - 1000).abs > 60, { fail.value("loop 4 should play region B, got " ++ zc.value(snd, 0.8, 0.95)) });

    // 2. A region shorter than the loop stops at its end.
    snd = render.value("short", [a], [\samplePlayback, 2, \sampleBeats, 1]);
    if(rms.value(snd, 0.55, 0.7) < 0.05, { fail.value("retriggered region silent") });
    if(rms.value(snd, 0.8, 0.95) > 0.002, { fail.value("retrigger must stop at the region end: " ++ rms.value(snd, 0.8, 0.95)) });

    // 3. Negative rate plays the region backwards from its end.
    snd = render.value("reverse", [[rate * 3 div: 4, rate * 5 div: 4]], [\samplePlayback, 2, \sampleBeats, 1, \directRate, -1]);
    if((zc.value(snd, 0.55, 0.7) - 1000).abs > 60, { fail.value("reverse should start in the 1000 Hz half, got " ++ zc.value(snd, 0.55, 0.7)) });
    if((zc.value(snd, 0.8, 0.95) - 440).abs > 30, { fail.value("reverse should end in the 440 Hz half, got " ++ zc.value(snd, 0.8, 0.95)) });

    // 4. Free loops from the first region's start to the last region's end
    //    (0-1.25 s), so at 1.3 s it has wrapped back into the 440 Hz part.
    snd = render.value("free", [a, b], [\samplePlayback, 0]);
    if((zc.value(snd, 0.2, 0.4) - 440).abs > 30, { fail.value("free should start at the first region") });
    if((zc.value(snd, 1.3, 1.45) - 440).abs > 30, { fail.value("free must wrap at the last region end, got " ++ zc.value(snd, 1.3, 1.45)) });

    // 5. Sync resamples the region to fill the loop: a 0.25 s region in a
    //    0.5 s loop plays at half speed (1000 Hz -> 500 Hz).
    snd = render.value("sync", [b], [\samplePlayback, 1, \sampleBeats, 1]);
    if((zc.value(snd, 0.55, 0.9) - 500).abs > 40, { fail.value("sync should stretch region B to 500 Hz, got " ++ zc.value(snd, 0.55, 0.9)) });

    // 6. Edge fade: a 20 ms fade is much quieter just after the cut than none.
    hard = peak.value(render.value("hard", [b], [\samplePlayback, 2, \sampleBeats, 0.5, \fadeInMs, 0, \fadeOutMs, 0]), 0.5015, 0.504);
    soft = peak.value(render.value("soft", [b], [\samplePlayback, 2, \sampleBeats, 0.5, \fadeInMs, 20, \fadeOutMs, 20]), 0.5015, 0.504);
    if(hard < 0.02, { fail.value("hard cut should sound immediately, peak " ++ hard) });
    if(soft > (hard * 0.4), { fail.value("20 ms fade should soften the cut: " ++ soft ++ " vs " ++ hard) });

    // 6b. Fade in and fade out are independent: each only softens its own edge.
    //     Region B fills the 0.25 s loop, so its end is at the 0.75 s boundary.
    start = { |snd| peak.value(snd, 0.5015, 0.504) };
    end = { |snd| peak.value(snd, 0.746, 0.7485) };
    snd = render.value("inonly", [b], [\samplePlayback, 2, \sampleBeats, 0.5, \fadeInMs, 20, \fadeOutMs, 0]);
    if(start.value(snd) > (hard * 0.4), { fail.value("fade in should soften the start: " ++ start.value(snd)) });
    if(end.value(snd) < (hard * 0.8), { fail.value("fade in only must leave the end hard: " ++ end.value(snd)) });
    snd = render.value("outonly", [b], [\samplePlayback, 2, \sampleBeats, 0.5, \fadeInMs, 0, \fadeOutMs, 20]);
    if(start.value(snd) < (hard * 0.8), { fail.value("fade out only must leave the start hard: " ++ start.value(snd)) });
    if(end.value(snd) > (hard * 0.4), { fail.value("fade out should soften the end: " ++ end.value(snd)) });
    // Reversed, the fade in is still at the start of what is heard.
    snd = render.value("inrev", [b], [\samplePlayback, 2, \sampleBeats, 0.5, \fadeInMs, 20, \fadeOutMs, 0, \directRate, -1]);
    if(start.value(snd) > (hard * 0.4), { fail.value("reversed fade in should soften the heard start: " ++ start.value(snd)) });
    if(end.value(snd) < (hard * 0.8), { fail.value("reversed fade in only must leave the heard end hard: " ++ end.value(snd)) });

    // 7. Sync All plays every region in each loop, stretched together: A and B
    //    (0.25 s each) in a 1 s loop play at half speed, A then B.
    snd = render.value("syncall", [a, b], [\samplePlayback, 4, \sampleBeats, 2]);
    if((zc.value(snd, 1.05, 1.45) - 220).abs > 25, { fail.value("sync all should play A at 220 Hz first, got " ++ zc.value(snd, 1.05, 1.45)) });
    if((zc.value(snd, 1.55, 1.95) - 500).abs > 40, { fail.value("sync all should play B at 500 Hz second, got " ++ zc.value(snd, 1.55, 1.95)) });

    // 8. Reversed, Sync All runs the sequence backwards: B first, then A.
    snd = render.value("syncallrev", [a, b], [\samplePlayback, 4, \sampleBeats, 1, \directRate, -1]);
    if((zc.value(snd, 0.55, 0.7) - 1000).abs > 60, { fail.value("reversed sync all should start in B, got " ++ zc.value(snd, 0.55, 0.7)) });
    if((zc.value(snd, 0.8, 0.95) - 440).abs > 30, { fail.value("reversed sync all should end in A, got " ++ zc.value(snd, 0.8, 0.95)) });

    // 9. Adjacent regions play through with no fade at their junction
    //    (0.625 s: halfway through a native-speed 0.25 s loop).
    snd = render.value("syncalljoin", [[0, rate div: 8], [rate div: 8, rate div: 4]],
        [\samplePlayback, 4, \sampleBeats, 0.5, \fadeInMs, 20, \fadeOutMs, 20]);
    body = peak.value(snd, 0.56, 0.59);
    joint = peak.value(snd, 0.622, 0.6248);
    if(joint < (body * 0.8), { fail.value("adjacent regions must not fade out before the junction: " ++ joint ++ " vs " ++ body) });
    joint = peak.value(snd, 0.6252, 0.628);
    if(joint < (body * 0.8), { fail.value("adjacent regions must not fade in after the junction: " ++ joint ++ " vs " ++ body) });

    "ERRONEUS_REGION_RENDER_OK".postln;
}, { |e| e.errorString.postln; "ERROR: region render test failed".postln; });
0.exit;
)
