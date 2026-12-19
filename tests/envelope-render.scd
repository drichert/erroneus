// Renders the track synth offline (scsynth NRT, no audio device) with envelopes routed to
// destinations and checks what is heard: a clock-synced envelope opening the direct sound on
// the beat grid, a free-running one in seconds, an envelope stepping the grain sync grid, and
// modulators sweeping the filter insert's cutoff over the track's insert modulation bus.
// 120 BPM: one beat is 0.5 s, one bar 2 s.
(
var rate = 48000, fail = { |m| Error(m).throw };
var dir, wavPath, render, rms, onsets, snd, envArgs, rmsOpen;
try({
    ~erroneusCompileOnly = true;
    thisProcess.interpreter.executeFile("erroneus-v0.scd");
    dir = Platform.defaultTempDir;
    wavPath = dir +/+ "erroneus-env-src.wav";
    // A steady 440 Hz sine, 4 s.
    {
        var data, file;
        data = FloatArray.fill(rate * 4, { |i| sin(2pi * 440 * i / rate) * 0.5 });
        file = SoundFile.new.headerFormat_("WAV").sampleFormat_("float").numChannels_(1).sampleRate_(rate);
        file.openWrite(wavPath); file.writeData(data); file.close;
    }.value;

    // Envelope 1's controls from a field dictionary.
    envArgs = { |fields| fields.asKeyValuePairs.clump(2).collect({ |kv| [~erroneusEnvParamName.value(0, kv[0]), kv[1]] }).flatten };

    // Render 4 s of one track with extra synth arguments; returns the left channel.
    render = { |name, args, filter, filterArgs = #[]|
        var score, scorePath, outPath, result, file, data;
        scorePath = dir +/+ ("erroneus-env-" ++ name ++ ".osc");
        outPath = dir +/+ ("erroneus-env-" ++ name ++ ".wav");
        score = Score([
            [0.0, [\d_recv, ~erroneusMakeClockDef.value.asBytes]],
            [0.0, [\d_load, { // too large for one OSC message: load it from a file
                ~erroneusMakeTrackDef.value.writeDefFile(dir); dir +/+ "erroneusTrack.scsyndef" }.value]],
            [0.0, [\d_recv, ~erroneusMakeTrackOutDef.value.asBytes]],
            [0.0, [\d_recv, ~erroneusInsertModule.value(\filter, filter ? \multimode)[\makeDef].value.asBytes]],
            [0.0, [\b_allocRead, 0, wavPath]],
            [0.0, [\g_new, 1]],
            [0.0, [\s_new, \erroneusClock, 1000, 0, 1, \phaseBus, 10, \bpm, 120]],
            [0.01, [\s_new, \erroneusTrackOut, 1002, 1, 1, \in, 20, \out, 0, \amp, 0.5]],
            [0.01, [\s_new, \erroneusTrack, 1001, 2, 1002, \out, 20, \clockPhaseBus, 10,
                \sampleBuf, 0, \sampleRightBuf, 0, \loaded, 1, \ringMix, 0, \drive, 0, \space, 0,
                \bpm, 120, \evolve, 0, \spray, 0, \insertModBus, 5] ++ args]
        ] ++ (filter !? { |id|
            // The engine's insert placement: right after the track, cutoffMod mapped to its bus.
            [[0.01, [\s_new, ~erroneusInsertModule.value(\filter, id)[\defName], 1003, 3, 1001, \bus, 20]
                ++ ~erroneusInsertModuleDefaults.value(\filter, id).asKeyValuePairs ++ filterArgs
                ++ [\cutoffMod, "c5"]]]
        } ? []) ++ [
            [4.0, [\c_set, 0, 0]]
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
        var a = (t0 * rate).asInteger, b = (t1 * rate).asInteger, sum = 0;
        (a..b - 1).do({ |i| sum = sum + snd[i].squared });
        (sum / (b - a)).sqrt
    };
    // Grain bursts starting in t0..t1: sound after at least 5 ms of silence.
    onsets = { |snd, t0, t1|
        var quiet = 0, count = 0, gap = (0.005 * rate).asInteger;
        ((t0 * rate).asInteger..(t1 * rate).asInteger - 1).do({ |i|
            if(snd[i].abs > 0.002, {
                if(quiet >= gap, { count = count + 1 });
                quiet = 0;
            }, { quiet = quiet + 1 });
        });
        count
    };

    // ---- Clock trigger, synced times ----
    // Grain mix 1 with no grains is silent; the envelope (depth -1) pulls the
    // mix toward the direct sound. Every 2 beats it holds for 1 beat, with
    // 1/64-beat attack, decay and release at full sustain.
    snd = render.("clock", [\grainMix, 1, \density, 0] ++ envArgs.((target: 7, depth: -1, trigger: 0, division: 2,
        sync: 1, attack: 1/64, decay: 1/64, sustain: 1, release: 1/64, gate: 1)));
    [1, 2, 3].do({ |t|
        if(rms.(snd, t + 0.03, t + 0.45) < 0.05, { fail.("clock envelope did not open at " ++ t ++ " s: " ++ rms.(snd, t + 0.03, t + 0.45)) });
        if(rms.(snd, t - 0.4, t - 0.05) > 0.001, { fail.("clock envelope did not close before " ++ t ++ " s") });
    });

    // ---- Free trigger, times in seconds ----
    // 2 Hz from synth start, 0.1 s gate.
    snd = render.("free", [\grainMix, 1, \density, 0] ++ envArgs.((target: 7, depth: -1, trigger: 1, rate: 2,
        sync: 0, attack: 0.005, decay: 0.005, sustain: 1, release: 0.005, gate: 0.1)));
    [0.51, 1.01, 2.51].do({ |t|
        if(rms.(snd, t + 0.02, t + 0.08) < 0.05, { fail.("free envelope did not open at " ++ t ++ " s") });
        if(rms.(snd, t + 0.15, t + 0.45) > 0.001, { fail.("free envelope did not release after " ++ t ++ " s") });
    });

    // ---- Disconnected envelope changes nothing ----
    snd = render.("off", [\grainMix, 1, \density, 0] ++ envArgs.((target: 0, depth: -1, trigger: 1, rate: 2)));
    if(rms.(snd, 0.1, 3.9) > 0.001, { fail.("an envelope with target Off must not modulate") });

    // ---- Grain sync destination ----
    // One grain per beat. Once a bar (from 2 s) the envelope holds the grid at
    // +4 steps, 16 grains per beat, for one beat.
    snd = render.("grainsync", [\grainMix, 1, \clockDivision, 1, \grainDur, 0.018, \position, 0.3]
        ++ envArgs.((target: ~erroneusModTargetGrainSync, depth: 1, trigger: 0, division: 1,
            sync: 1, attack: 1/64, decay: 1/64, sustain: 1, release: 1/64, gate: 1)));
    if(onsets.(snd, 0.99, 1.99) != 2, { fail.("1 grain per beat expected before the envelope: " ++ onsets.(snd, 0.99, 1.99)) });
    if(onsets.(snd, 2.04, 2.46).inclusivelyBetween(12, 14).not, {
        fail.("envelope should step the grid to 16 grains per beat: " ++ onsets.(snd, 2.04, 2.46)) });
    if(onsets.(snd, 2.55, 3.95) != 2, { fail.("grid should return to 1 grain per beat: " ++ onsets.(snd, 2.55, 3.95)) });
    // A grain sync range of 1 step: the same envelope only doubles the grid.
    snd = render.("grainsync-range", [\grainMix, 1, \clockDivision, 1, \grainDur, 0.018, \position, 0.3, \modRange13, 1]
        ++ envArgs.((target: ~erroneusModTargetGrainSync, depth: 1, trigger: 0, division: 1,
            sync: 1, attack: 1/64, decay: 1/64, sustain: 1, release: 1/64, gate: 1)));
    if(onsets.(snd, 2.04, 2.46) != 1, { fail.("range 1 should give 2 grains per beat: " ++ onsets.(snd, 2.04, 2.46)) });

    // ---- Grain sync unmodulated, and modulation at depth -1 ----
    snd = render.("grid4", [\grainMix, 1, \clockDivision, 4, \grainDur, 0.018, \position, 0.3]);
    if(onsets.(snd, 0.99, 1.99) != 8, { fail.("4 grains per beat should give 8 per second: " ++ onsets.(snd, 0.99, 1.99)) });
    snd = render.("grid4down", [\grainMix, 1, \clockDivision, 4, \grainDur, 0.018, \position, 0.3]
        ++ envArgs.((target: ~erroneusModTargetGrainSync, depth: -0.5, trigger: 1, rate: 0.25,
            sync: 0, attack: 0.001, decay: 0.001, sustain: 1, release: 0.001, gate: 16)));
    if(onsets.(snd, 0.99, 1.99) != 2, { fail.("depth -0.5 should halve twice, to 1 grain per beat: " ++ onsets.(snd, 0.99, 1.99)) });

    // ---- Filter cutoff destination ----
    // Direct sound (440 Hz) through a 55 Hz lowpass is ~36 dB down. The clock
    // envelope (depth +1, +10 octaves) opens it for one beat in two.
    snd = render.("filter-env", [\grainMix, 0] ++ envArgs.((target: ~erroneusModTargetFilterCutoff, depth: 1, trigger: 0,
        division: 2, sync: 1, attack: 1/64, decay: 1/64, sustain: 1, release: 1/64, gate: 1)),
        \multimode, [\cutoff, 55]);
    [1, 2, 3].do({ |t|
        if(rms.(snd, t + 0.05, t + 0.45) < 0.1, { fail.("envelope did not open the filter at " ++ t ++ " s: " ++ rms.(snd, t + 0.05, t + 0.45)) });
        if(rms.(snd, t - 0.4, t - 0.1) > 0.01, { fail.("filter not closed between envelopes before " ++ t ++ " s: " ++ rms.(snd, t - 0.4, t - 0.1)) });
    });
    // Depth 1 opens the filter fully even from the bottom of its range: the
    // level matches an open, unmodulated filter.
    snd = render.("filter-open", [\grainMix, 0], \multimode, [\cutoff, 20000]);
    rmsOpen = rms.(snd, 1.05, 1.45);
    snd = render.("filter-full", [\grainMix, 0] ++ envArgs.((target: ~erroneusModTargetFilterCutoff, depth: 1, trigger: 0,
        division: 2, sync: 1, attack: 1/64, decay: 1/64, sustain: 1, release: 1/64, gate: 1)),
        \multimode, [\cutoff, 20]);
    if((rms.(snd, 1.05, 1.45) / rmsOpen).inclusivelyBetween(0.97, 1.03).not, {
        fail.("depth 1 from 20 Hz must open the filter fully: " ++ (rms.(snd, 1.05, 1.45) / rmsOpen)) });
    // A smaller range limits the sweep: range 0 leaves the filter closed, and
    // 2 octaves (55 -> 220 Hz) still leaves 440 Hz well down.
    [[0, 0.01], [2, 0.08]].do({ |pair|
        snd = render.("filter-range" ++ pair[0], [\grainMix, 0, \modRange14, pair[0]] ++ envArgs.((target: ~erroneusModTargetFilterCutoff,
            depth: 1, trigger: 0, division: 2, sync: 1, attack: 1/64, decay: 1/64, sustain: 1, release: 1/64, gate: 1)),
            \multimode, [\cutoff, 55]);
        if(rms.(snd, 1.05, 1.45) > pair[1], { fail.("filter range " ++ pair[0] ++ " opened too far: " ++ rms.(snd, 1.05, 1.45)) });
    });
    // An LFO (modulator 1, 0.25 Hz sine, depth 1) on the ladder's cutoff: open
    // near the crest at 1 s, closed near the trough at 3 s.
    snd = render.("filter-lfo", [\grainMix, 0, \mod1Wave, 0, \mod1Rate, 0.25, \mod1Depth, 1,
        \mod1Target, ~erroneusModTargetFilterCutoff], \ladder, [\cutoff, 55]);
    if(rms.(snd, 0.9, 1.1) < 0.1, { fail.("LFO did not open the ladder filter: " ++ rms.(snd, 0.9, 1.1)) });
    if(rms.(snd, 2.9, 3.1) > 0.01, { fail.("LFO did not close the ladder filter: " ++ rms.(snd, 2.9, 3.1)) });
    // With nothing routed, the filter stays where it is set.
    snd = render.("filter-none", [\grainMix, 0, \mod1Wave, 0, \mod1Rate, 0.25, \mod1Depth, 1, \mod1Target, 0],
        \multimode, [\cutoff, 55]);
    if(rms.(snd, 0.5, 3.9) > 0.01, { fail.("unrouted modulation moved the filter") });

    "ERRONEUS_ENVELOPE_RENDER_OK".postln;
}, { |e| e.errorString.postln; "ERROR: envelope render test failed".postln; });
0.exit;
)
