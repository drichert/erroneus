// Renders the track synth and its output strip offline (scsynth NRT, no audio device) with playback
// regions (#19) and checks what Free, Sync, Retrigger and Sync All (#41) play, and pad jumps (#15). 120 BPM: one
// beat is 0.5 s. The strip's limiter delays output by 2 x 10 ms lookahead.
(
var rate = 48000, lat = 0.02, fail = { |m| Error(m).throw };
var pad, padg, full, dir, wavPath, quadPath, render, rms, zc, peak, jump, snd, a, b, hard, soft, joint, body, start, end, q, bank1, steady;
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
    // Second source, 1 s: four 0.25 s tones, 300, 600, 900 and 1200 Hz.
    quadPath = dir +/+ "erroneus-region-quad.wav";
    {
        var data, file;
        data = FloatArray.fill(rate, { |i| var t = i / rate;
            sin(2pi * [300, 600, 900, 1200][(t * 4).floor.asInteger.clip(0, 3)] * t) * 0.5 });
        file = SoundFile.new.headerFormat_("WAV").sampleFormat_("float").numChannels_(1).sampleRate_(rate);
        file.openWrite(quadPath); file.writeData(data); file.close;
    }.value;
    q = (0..3).collect({ |i| [i * (rate div: 4), (i + 1) * (rate div: 4)] });
    a = [0, rate div: 4];                 // 0-0.25 s, 440 Hz
    b = [rate, rate + (rate div: 4)];     // 1-1.25 s, 1000 Hz

    // Render 2 s of one track; regions are [start, end] frame pairs. events:
    // extra timed score entries [time, message]; the track is node 1001 and
    // its second bank of region tables is buffers 6 and 7. src: the file.
    render = { |name, regions, args, events, src|
        var score, scorePath, outPath, result, file, data;
        scorePath = dir +/+ ("erroneus-region-" ++ name ++ ".osc");
        outPath = dir +/+ ("erroneus-region-" ++ name ++ ".wav");
        score = Score([
            [0.0, [\d_recv, ~erroneusMakeClockDef.value.asBytes]],
            [0.0, [\d_load, { // too large for one OSC message: load it from a file
                ~erroneusMakeTrackDef.value.writeDefFile(dir); dir +/+ "erroneusTrack.scsyndef" }.value]],
            [0.0, [\d_recv, ~erroneusMakeTrackOutDef.value.asBytes]],
            [0.0, [\b_allocRead, 0, src ? wavPath]],
            [0.0, [\b_alloc, 1, 1024]],
            [0.0, [\b_alloc, 2, 1024 * 8]],
            [0.0, [\b_alloc, 4, 128]],
            [0.0, [\b_setn, 4, 0, regions.size * 2] ++ regions.flatten],
            [0.0, [\b_alloc, 5, 65]],
            [0.0, [\b_setn, 5, 0, 65] ++ ~erroneusRegionCumulative.value(regions)],
            [0.0, [\b_alloc, 6, 128]],
            [0.0, [\b_alloc, 7, 65]],
            [0.0, [\g_new, 1]],
            [0.0, [\s_new, \erroneusClock, 1000, 0, 1, \phaseBus, 10, \bpm, 120]],
            [0.01, [\s_new, \erroneusTrackOut, 1002, 1, 1, \in, 20, \out, 0, \amp, 0.5]],
            [0.01, [\s_new, \erroneusTrack, 1001, 2, 1002, \out, 20, \clockPhaseBus, 10,
                \sampleBuf, 0, \sampleRightBuf, 0, \loaded, 1, \grainMix, 0, \ringMix, 0,
                \drive, 0, \space, 0, \seqTimeBuf, 1, \seqParamBuf, 2, \bpm, 120,
                \regionBuf, 4, \regionCumBuf, 5, \regionCount, regions.size,
                \regionBuf1, 6, \regionCumBuf1, 7] ++ args],
            [2.0, [\c_set, 0, 0]]
        ] ++ (events ? []));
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

    // Largest step between neighbouring samples: a jump in the waveform.
    jump = { |snd, t0, t1|
        ((t0 + lat) * rate).asInteger.to(((t1 + lat) * rate).asInteger - 1).collect({ |i| (snd[i] - snd[i - 1]).abs }).maxItem
    };
    // The engine's selection change: write bank 1, then point the track at it.
    bank1 = { |t, regions| [
        [t, [\b_setn, 6, 0, 128] ++ ~erroneusRegionTable.value(regions)],
        [t, [\b_setn, 7, 0, 65] ++ ~erroneusRegionCumulative.value(regions)],
        [t, [\n_set, 1001, \regionCount1, regions.size, \regionBank, 1]]
    ] };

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

    // 10. A selection change in Sync (0.25 s loops, one region each) waits
    //     for the region playing to end, then the rotation carries on through
    //     the new selection from the region after it. Selection R0-R3, R2
    //     playing at 0.6 s; the new selection drops R2: R2 finishes, then
    //     R3, R0, R1.
    snd = render.value("rotate", q, [\samplePlayback, 1, \sampleBeats, 0.5], bank1.(0.6, q[[0, 1, 3]]), quadPath);
    steady = jump.value(snd, 0.52, 0.58);
    if(jump.value(snd, 0.58, 0.72) > (steady * 1.5), { fail.value("a selection change must not cut the region playing") });
    [[0.62, 0.74, 900], [0.77, 0.99, 1200], [1.02, 1.24, 300], [1.27, 1.49, 600], [1.52, 1.74, 1200]].do({ |c|
        if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
            fail.value("rotation at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
    });
    // Retrigger rotates the same way.
    snd = render.value("rotateretrig", q, [\samplePlayback, 2, \sampleBeats, 0.5], bank1.(0.6, q[[0, 1, 3]]), quadPath);
    [[0.62, 0.74, 900], [0.77, 0.99, 1200], [1.02, 1.24, 300]].do({ |c|
        if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
            fail.value("retrigger rotation at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
    });
    // Regions added after the one playing come next in file order.
    snd = render.value("rotateadd", q[[0, 3]], [\samplePlayback, 1, \sampleBeats, 0.5], bank1.(0.1, q), quadPath);
    [[0.02, 0.24, 300], [0.27, 0.49, 600], [0.52, 0.74, 900], [0.77, 0.99, 1200]].do({ |c|
        if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
            fail.value("added regions at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
    });

    // 11. Free switches at its wrap: the loop over R0-R3 (from 0.01 s) keeps
    //     playing through 0.5 s when the selection becomes R3 alone, and
    //     from the wrap at 1.01 s it loops R3.
    snd = render.value("freewrap", q, [\samplePlayback, 0], bank1.(0.5, q[[3]]), quadPath);
    // (The source itself steps from 600 to 900 Hz at 0.51 s; compare with 900 Hz.)
    steady = jump.value(snd, 0.52, 0.58);
    if(jump.value(snd, 0.48, 0.52) > (steady * 1.5), { fail.value("a Free selection change must wait for the wrap") });
    [[0.55, 0.7, 900], [1.05, 1.2, 1200], [1.3, 1.45, 1200]].do({ |c|
        if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
            fail.value("Free at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
    });

    // 12. Sync All finishes its loop with the old selection: R0 then R1 in
    //     each 0.5 s loop until 1 s, then R2 then R3.
    snd = render.value("syncallswitch", q[[0, 1]], [\samplePlayback, 4, \sampleBeats, 1], bank1.(0.6, q[[2, 3]]), quadPath);
    [[0.62, 0.74, 300], [0.77, 0.99, 600], [1.02, 1.24, 900], [1.27, 1.49, 1200]].do({ |c|
        if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
            fail.value("Sync All at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
    });

    // 13. A transport reset starts the rotation at the first region.
    snd = render.value("rotatereset", q, [\samplePlayback, 1, \sampleBeats, 0.5],
        [[0.6, [\n_set, 1000, \t_reset, 1]]], quadPath);
    if((zc.value(snd, 0.62, 0.84) - 300).abs > 40, { fail.value("a reset should restart at R0, got " ++ zc.value(snd, 0.62, 0.84)) });

    // 14. Pad jumps (#15). R0-R3 selected, 0.25 s loops; at 0.6125 s (R2
    //     playing, near a 900 Hz peak) a pad jumps to R0. Sync plays R0 from
    //     its start until the loop boundary at 0.75 s, then the rotation goes
    //     on after it: R1, R2. Retrigger does the same.
    pad = { |t, span| [[t, [\n_set, 1001, \jumpStart, span[0], \jumpEnd, span[1], \t_jump, 1]]] };
    [[\padsync, 1], [\padretrig, 2]].do({ |m|
        snd = render.value(m[0], q, [\samplePlayback, m[1], \sampleBeats, 0.5], pad.(0.6125, q[0]), quadPath);
        [[0.63, 0.74, 300], [0.77, 0.99, 600], [1.02, 1.24, 900]].do({ |c|
            if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
                fail.value(m[0] ++ " at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
        });
        // The jump is faded out and in, with no burst from the change of
        // region in between. (Not checked: the boundary after the pad region
        // has the same block-long glitch as every Sync loop boundary.)
        steady = jump.value(snd, 0.52, 0.6);
        if(jump.value(snd, 0.6, 0.63) > (steady * 1.5), {
            fail.value(m[0] ++ ": the jump must not click: " ++ jump.value(snd, 0.6, 0.63) ++ " vs " ++ steady) });
    });

    // A flam (a second hit 3 ms later, inside the fade) jumps once, to the
    // second hit's region: the fade carries on instead of starting again, so
    // the sound stays down until the jump.
    snd = render.value("padflam", q, [\samplePlayback, 1, \sampleBeats, 0.5],
        pad.(0.6125, q[3]) ++ pad.(0.6155, q[0]), quadPath);
    if((zc.value(snd, 0.63, 0.74) - 300).abs > 40, { fail.value("a flam plays the second hit's region, got " ++ zc.value(snd, 0.63, 0.74)) });
    if(jump.value(snd, 0.6, 0.63) > (jump.value(snd, 0.52, 0.6) * 1.5), { fail.value("a flam must not click") });
    if(peak.value(snd, 0.6145, 0.6165) > (peak.value(snd, 0.55, 0.6) * 0.2), {
        fail.value("a flam must not restart the fade: " ++ peak.value(snd, 0.6145, 0.6165)) });

    // 15. Free (loop 0-1 s from 0.01 s) jumps to R3 at 0.3 s and carries on
    //     from there: R3, then the wrap to R0.
    snd = render.value("padfree", q, [\samplePlayback, 0], pad.(0.3, q[3]), quadPath);
    [[0.32, 0.5, 1200], [0.58, 0.78, 300]].do({ |c|
        if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
            fail.value("Free pad at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
    });

    // 16. Sync All (1 s loop, R0-R3 at native speed) jumps to R3 at 0.3 s
    //     and runs on through the sequence from there (R3, R0) until the
    //     boundary at 1 s, where the grid takes over again (R0, R1).
    snd = render.value("padsyncall", q, [\samplePlayback, 4, \sampleBeats, 2], pad.(0.3, q[3]), quadPath);
    [[0.32, 0.52, 1200], [0.57, 0.78, 300], [1.02, 1.22, 300], [1.27, 1.47, 600]].do({ |c|
        if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
            fail.value("Sync All pad at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
    });

    // 17. Stem moves to the pad region's start and plays on.
    snd = render.value("padstem", [], [\samplePlayback, 3], pad.(0.3, q[2]), quadPath);
    [[0.32, 0.52, 900], [0.57, 0.78, 1200]].do({ |c|
        if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
            fail.value("Stem pad at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
    });

    // 18. Velocity gain applies to the pad region only. Sync: R0 at half
    //     gain until the boundary at 0.75 s, then R1 at full level.
    padg = { |t, span, g, timing = 0| [[t, [\n_set, 1001, \jumpStart, span[0], \jumpEnd, span[1], \jumpGain, g,
        \padTiming, timing, \t_jump, 1]]] };
    snd = render.value("padgainsync", q, [\samplePlayback, 1, \sampleBeats, 0.5], padg.(0.6125, q[0], 0.5), quadPath);
    full = render.value("padgainsyncref", q, [\samplePlayback, 1, \sampleBeats, 0.5], padg.(0.6125, q[0], 1), quadPath);
    if((rms.value(snd, 0.63, 0.74) / rms.value(full, 0.63, 0.74) - 0.5).abs > 0.03, {
        fail.value("the pad region plays at its gain: " ++ (rms.value(snd, 0.63, 0.74) / rms.value(full, 0.63, 0.74))) });
    if((rms.value(snd, 0.77, 0.99) / rms.value(full, 0.77, 0.99) - 1).abs > 0.03, {
        fail.value("after the pad region the level is back to normal") });
    //     Free: R1 from 0.3 s at half gain until its end (0.55 s), then R2 at full.
    snd = render.value("padgainfree", q, [\samplePlayback, 0], padg.(0.3, q[1], 0.5), quadPath);
    full = render.value("padgainfreeref", q, [\samplePlayback, 0], padg.(0.3, q[1], 1), quadPath);
    if((rms.value(snd, 0.32, 0.52) / rms.value(full, 0.32, 0.52) - 0.5).abs > 0.03, { fail.value("Free plays the pad region at its gain") });
    if((rms.value(snd, 0.58, 0.78) / rms.value(full, 0.58, 0.78) - 1).abs > 0.03, {
        fail.value("Free is back to normal after the pad region: " ++ (rms.value(snd, 0.58, 0.78) / rms.value(full, 0.58, 0.78))) });

    // 19. Next-boundary timing. Sync and Retrigger: a hit at 0.6125 s lets R2
    //     finish; R0 plays from the boundary at 0.75 s, then R1.
    [[\padnextsync, 1], [\padnextretrig, 2]].do({ |m|
        snd = render.value(m[0], q, [\samplePlayback, m[1], \sampleBeats, 0.5], padg.(0.6125, q[0], 1, 1), quadPath);
        [[0.62, 0.74, 900], [0.77, 0.99, 300], [1.02, 1.24, 600]].do({ |c|
            if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
                fail.value(m[0] ++ " at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
        });
        steady = jump.value(snd, 0.52, 0.6);
        if(jump.value(snd, 0.6, 0.74) > (steady * 1.5), { fail.value(m[0] ++ ": a waiting hit must not touch R2") });
    });
    //     Free (loop 0-1 s from 0.01 s): a hit at 0.3 s for R3 waits for the
    //     wrap at 1.01 s, then plays R3 instead of R0, then wraps to R0.
    snd = render.value("padnextfree", q, [\samplePlayback, 0], padg.(0.3, q[3], 1, 1), quadPath);
    [[0.52, 0.74, 900], [1.03, 1.24, 1200], [1.3, 1.45, 300]].do({ |c|
        if((zc.value(snd, c[0], c[1]) - c[2]).abs > 40, {
            fail.value("Free next-boundary pad at " ++ c[0] ++ " s should play " ++ c[2] ++ " Hz, got " ++ zc.value(snd, c[0], c[1])) });
    });
    //     Stem has no boundary: it jumps at once.
    snd = render.value("padnextstem", [], [\samplePlayback, 3], padg.(0.3, q[2], 1, 1), quadPath);
    if((zc.value(snd, 0.32, 0.52) - 900).abs > 40, { fail.value("Stem jumps at once with next-boundary timing") });

    "ERRONEUS_REGION_RENDER_OK".postln;
}, { |e| e.errorString.postln; "ERROR: region render test failed".postln; });
0.exit;
)
