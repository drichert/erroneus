// Erroneus v0.6: experimental four-track granular sample and stereo-stem instrument.
// Stock SuperCollider only. Start with low output volume.
//
// Evaluate the entire parenthesized block in SuperCollider, or execute this file.
// For headless compilation, set ~erroneusCompileOnly = true before loading.

(
// One server-side transport drives all four tracks. A private five-channel
// audio bus carries beat/bar phase, reset pulse, run gate and 64-beat phase.
~erroneusMakeClockDef = {
    SynthDef(\erroneusClock, {
        |phaseBus = 0, bpm = 120, running = 1, t_reset = 0|
        var beats, beatPhase, barPhase, resetPulse, gate;
        gate = running.clip(0, 1);
        // t_reset is a SuperCollider trigger control: each message generates
        // a single block-aligned reset without needing a delayed /n_set(0).
        beats = Phasor.ar(
            t_reset, (bpm.clip(30, 300) / 60.0) * SampleDur.ir * gate,
            0, 64
        );
        beatPhase = beats.frac;
        barPhase = (beats / 4).frac;
        resetPulse = T2A.ar(t_reset);
        // 0: beat; 1: bar; 2: downbeat on reset; 3: transport gate; 4: 64-beat phase.
        // A reset does not fire paused tracks until the next grid crossing.
        Out.ar(phaseBus, [beatPhase, barPhase, resetPulse, K2A.ar(gate), beats]);
    })
};

// Default free-running grains remain unchanged. Valid synchronized divisions
// are the number of evenly spaced grains per beat on a common 4/4 grid.
~erroneusClockDivisions = [0, 1, 2, 4, 8, 16];
// Cycles per four-beat bar for each modulation slot; zero is unsynced Hz.
~erroneusModSyncDivisions = [0, 1, 2, 4, 8, 16];
// Modulation destinations, shared by modulators and envelopes. 0 is Off; the
// IDs match the panel's menu (~erroneusModTargetNames) and the SynthDef.
~erroneusModTargetMax = 14;
~erroneusModTargetGrainSync = 13;
// Filter cutoff is applied in the filter insert synth, not the track synth:
// the track writes the destination's scaled modulation (octaves) to a control
// bus of its own, and each filter model maps its cutoffMod control to it.
~erroneusModTargetFilterCutoff = 14;
// Destination metadata, in ID order (ID = index + 1). `range` is how far a
// full-depth modulation moves the parameter (in `unit`); it is a per-track
// setting (control \modRange<id>, ~erroneusSetModRange) between `lo` and `hi`.
// The final parameter limits still apply after modulation.
~erroneusModDestinations = [
    (key: \position, name: "Position", unit: "file", range: 0.30, lo: 0, hi: 1, step: 0.01),
    (key: \density, name: "Density", unit: "gr/s", range: 20, lo: 0, hi: 40, step: 1),
    (key: \grainDur, name: "Grain length", unit: "oct", range: 2, lo: 0, hi: 6, step: 0.1),
    (key: \pitch, name: "Grain pitch", unit: "oct", range: 1, lo: 0, hi: 4, step: 0.1),
    (key: \scanHz, name: "Scan speed", unit: "Hz", range: 0.08, lo: 0, hi: 0.25, step: 0.01),
    (key: \spray, name: "Position drift", unit: "file", range: 0.12, lo: 0, hi: 0.35, step: 0.01),
    (key: \grainMix, name: "Grain mix", unit: "", range: 0.5, lo: 0, hi: 1, step: 0.05),
    (key: \ringMix, name: "Resonance mix", unit: "", range: 0.5, lo: 0, hi: 1, step: 0.05),
    (key: \root, name: "Resonator pitch", unit: "oct", range: 1.5, lo: 0, hi: 8, step: 0.1),
    (key: \ringTime, name: "Resonator decay", unit: "oct", range: 2, lo: 0, hi: 6, step: 0.1),
    (key: \drive, name: "Drive", unit: "", range: 0.5, lo: 0, hi: 1, step: 0.05),
    (key: \space, name: "Reverb", unit: "", range: 0.5, lo: 0, hi: 1, step: 0.05),
    (key: \grainSync, name: "Grain sync", unit: "steps", range: 4, lo: 0, hi: 4, step: 1),
    (key: \filterCutoff, name: "Filter cutoff", unit: "oct", range: 10, lo: 0, hi: 10, step: 0.5)
];
~erroneusModRangeName = { |target| ("modRange" ++ target.asString).asSymbol };
// A range value for destination `target` (1-based): clipped, and whole steps
// for grain sync. nil for a non-number or an unknown destination.
~erroneusModRangeNormalize = { |target, value|
    var d = if(target.isInteger and: { target >= 1 }, { ~erroneusModDestinations[target - 1] });
    if(d.isNil or: { value.isNumber.not }, { nil }, {
        if(d[\step] == 1, { value.round.asInteger.clip(d[\lo], d[\hi]) }, { value.asFloat.clip(d[\lo], d[\hi]) })
    })
};
~erroneusSetModRange = { |track, target, value|
    var v = ~erroneusModRangeNormalize.value(target, value);
    if(v.notNil and: { track.isInteger and: { track >= 0 and: { track < 4 } } }, {
        ~erroneusSetParam.value(track, ~erroneusModRangeName.value(target), v);
    }, { ("Choose track 0-3, destination 1-" ++ ~erroneusModTargetMax ++ " and a number").warn; });
};
// All destination ranges of a track back to their defaults.
~erroneusResetModRanges = { |track|
    ~erroneusModDestinations.do({ |d, i| ~erroneusSetModRange.value(track, i + 1, d[\range]) });
};
~erroneusBPM = ~erroneusBPM ? 120;
~erroneusClockRunning = ~erroneusClockRunning ? 1;

~erroneusSetTempo = { |bpm|
    if(bpm.isNumber and: { (bpm >= 30) and: { bpm <= 300 } }, {
        ~erroneusBPM = bpm;
        if(~erroneusClock.notNil, { ~erroneusClock.set(\bpm, bpm); });
        if(~erroneusTracks.notNil, { ~erroneusTracks.do({ |t| t.set(\bpm, bpm); }); });
        ~erroneusNotifyChange.value(\bpm, nil, bpm);
    }, {
        "Erroneus BPM must be between 30 and 300.".warn;
    });
};

~erroneusSetClockRunning = { |running|
    if([0, 1].includes(running), {
        ~erroneusClockRunning = running;
        if(~erroneusClock.notNil, {
            ~erroneusClock.set(\running, running);
        });
        ~erroneusNotifyChange.value(\running, nil, running);
    }, {
        "Clock running must be 0 (pause) or 1 (resume).".warn;
    });
};

~erroneusResetClock = {
    if(~erroneusClock.notNil, {
        ~erroneusClock.set(\t_reset, 1);
    }, {
        "Start Erroneus before resetting the musical clock.".warn;
    });
};

~erroneusSetModSyncDivision = { |track, slot, division|
    if(
        ~erroneusSampleValidTrack.value(track) and: {
            [0, 1, 2, 3].includes(slot)
        } and: { ~erroneusModSyncDivisions.includes(division) },
        {
            ~erroneusSetParam.value(track, ~erroneusModParamName.value(slot, \syncDivision), division);
        }, {
            "Choose track 0-3, mod slot 0-3, and sync division 0, 1, 2, 4, 8 or 16.".warn;
        }
    );
};

~erroneusSetTrackDivision = { |track, division|
    if(
        ~erroneusSampleValidTrack.value(track) and: {
            ~erroneusClockDivisions.includes(division)
        }, {
            ~erroneusTracks[track].set(\clockDivision, division);
            ~erroneusTrackDivisions[track] = division;
            ~erroneusNotifyChange.value(\grainDivision, track, division);
        }, {
            "Choose a running track 0-3 and clock division 0, 1, 2, 4, 8, or 16.".warn;
        }
    );
};

// Track mute is independent of fader level.
~erroneusTrackMutes = Array.fill(4, 0);
~erroneusSetTrackMute = { |track, muted|
    if(~erroneusSampleValidTrack.value(track) and: { [0, 1].includes(muted) }, {
        ~erroneusTrackMutes[track] = muted;
        ~erroneusTrackOuts !? { |a| a[track].set(\mute, muted) };
        ~erroneusNotifyChange.value(\mute, track, muted);
    }, { "Choose a running track 0-3 and mute state 0 or 1.".warn; });
};

// ---- Track parameter store ----
// The last value of every panel parameter sent to each track through
// ~erroneusSetParam, whichever panel sent it, so a saved project holds what
// the synths play. Direct ~erroneusTracks[i].set calls bypass the store.
// The main track parameters, in panel order: the one definition of their
// labels, units, ranges, warps and defaults. A default may differ per track
// (an array of four). smooth: true means the synth glides to new values
// (time: ~erroneusSmoothTime, see erroneus-control.scd); Level is smoothed on
// the output strip, Position is not smoothed so that jumps (and onset snap)
// stay jumps, and Random evolve is left as it was. erroneus-control.scd builds the parameter registry from this table;
// the key lists, ranges and defaults below derive from it.
~erroneusTrackParamSpecs = [
    (key: \amp, label: "Level", unit: "", lo: 0, hi: 1, warp: \lin, default: 0.25),
    (key: \grainMix, label: "Grain mix", unit: "", lo: 0, hi: 1, warp: \lin, default: 0.8, smooth: true),
    (key: \density, label: "Grains / sec", unit: "gr/s", lo: 0, hi: 40, warp: \lin, default: [12.0, 16.0, 10.0, 19.0], smooth: true),
    (key: \grainDur, label: "Grain length", unit: "s", lo: 0.018, hi: 1.3, warp: \exp, default: 0.22, smooth: true),
    (key: \pitch, label: "Grain pitch", unit: "", lo: -4, hi: 4, warp: \lin, default: [1.0, 0.5, 1.5, -0.75], smooth: true),
    (key: \position, label: "Position", unit: "file", lo: 0, hi: 1, warp: \lin, default: 0.35),
    (key: \scanHz, label: "Scan Hz", unit: "Hz", lo: -0.2, hi: 0.2, warp: \lin, default: 0.0, smooth: true),
    (key: \spray, label: "Position drift", unit: "file", lo: 0, hi: 0.25, warp: \lin, default: 0.0, smooth: true),
    (key: \ringMix, label: "Resonance", unit: "", lo: 0, hi: 1, warp: \lin, default: 0.0, smooth: true),
    (key: \root, label: "Resonator Hz", unit: "Hz", lo: 40, hi: 1000, warp: \exp, default: [55.0, 80.0, 135.0, 220.0], smooth: true),
    (key: \ringTime, label: "Ring decay", unit: "s", lo: 0.02, hi: 0.8, warp: \exp, default: 0.15, smooth: true),
    (key: \drive, label: "Drive", unit: "", lo: 0, hi: 1, warp: \lin, default: 0.0, smooth: true),
    (key: \space, label: "Reverb", unit: "", lo: 0, hi: 1, warp: \lin, default: 0.0, smooth: true),
    (key: \evolve, label: "Random evolve", unit: "", lo: 0, hi: 1, warp: \lin, default: 0.0)
];
~erroneusParamKeys = ~erroneusTrackParamSpecs.collect(_[\key]);
// Panel ranges; values restored from a project file are clamped to them.
~erroneusParamRanges = ();
~erroneusTrackParamSpecs.do({ |p| ~erroneusParamRanges[p[\key]] = [p[\lo], p[\hi]] });
// Modulator fields; the synth control is mod<slot+1><Field>, e.g. \mod2Rate.
~erroneusModParamFields = [\wave, \target, \rate, \depth, \syncDivision];
~erroneusModParamName = { |slot, field|
    ("mod" ++ (slot + 1).asString ++ field.asString.copy.put(0, field.asString[0].toUpper)).asSymbol
};
~erroneusDefaultParams = { |track|
    var p = IdentityDictionary.new;
    ~erroneusTrackParamSpecs.do({ |spec|
        p[spec[\key]] = if(spec[\default].isArray, { spec[\default][track] }, { spec[\default] }).asFloat;
    });
    4.do({ |slot|
        p[~erroneusModParamName.value(slot, \wave)] = [0, 2, 3, 4][slot];
        p[~erroneusModParamName.value(slot, \target)] = 0;
        p[~erroneusModParamName.value(slot, \rate)] = [0.12, 0.30, 0.60, 1.00][slot];
        p[~erroneusModParamName.value(slot, \depth)] = 0.0;
        p[~erroneusModParamName.value(slot, \syncDivision)] = 0;
    });
    ~erroneusModDestinations.do({ |d, i| p[~erroneusModRangeName.value(i + 1)] = d[\range] });
    4.do({ |env|
        ~erroneusEnvParamFields.do({ |field|
            p[~erroneusEnvParamName.value(env, field)] = ~erroneusEnvDefaults[field] ?? { ~erroneusEnvDefaultDivisions[env] };
        });
    });
    p
};

// ---- Envelopes ----
// Four ADSR envelopes per track, each routed to one modulation destination
// (the same list as the modulators) with a signed depth. An envelope fires on
// a trigger: the shared clock (every `division`-th of a four-beat bar, so 0.25
// is every four bars), a free-running rate in Hz, or each step the track's
// sequencer plays (rests excluded). The gate is held for `gate`, then the
// envelope releases; a new trigger restarts the attack from the current level.
// With sync on, attack, decay, release and gate are in beats and follow the
// tempo; with sync off they are in seconds. The synth control is
// env<n+1><Field>, e.g. \env2Attack.
~erroneusEnvParamFields = [\target, \depth, \trigger, \division, \rate, \sync, \attack, \decay, \sustain, \release, \gate];
~erroneusEnvTimeFields = [\attack, \decay, \release, \gate];
~erroneusEnvTriggers = [\clock, \free, \sequence];
// Triggers per four-beat bar for the clock trigger: every 4 bars ... 1/16 notes.
~erroneusEnvDivisions = [0.25, 0.5, 1, 2, 4, 8, 16];
// Synced times snap to these beat lengths (1/64 beat to 16 beats).
~erroneusEnvBeatSteps = (-6..4).collect({ |e| 2 ** e });
~erroneusEnvRanges = (
    target: [0, ~erroneusModTargetMax], depth: [-1, 1], trigger: [0, 2], rate: [0.03, 20], sync: [0, 1],
    attack: [0.001, 16], decay: [0.001, 16], sustain: [0, 1], release: [0.001, 16], gate: [0.001, 16]
);
~erroneusEnvDefaults = (
    target: 0, depth: 1.0, trigger: 0, rate: 0.5, sync: 1,
    attack: 0.25, decay: 1.0, sustain: 0.5, release: 1.0, gate: 2.0
);
// One bar, half bar, quarter, two bars: distinct pulses when targets are chosen.
~erroneusEnvDefaultDivisions = [1, 2, 4, 0.5];
~erroneusEnvParamName = { |env, field|
    ("env" ++ (env + 1).asString ++ field.asString.copy.put(0, field.asString[0].toUpper)).asSymbol
};
// The value a field may hold: integers for target, trigger and sync, a listed
// division, others clipped to their range (synced times snap to beat steps).
// Returns nil for a non-number or an unknown field.
~erroneusEnvNormalize = { |field, value, sync = 1|
    case
    { value.isNumber.not } { nil }
    { field == \division } { ~erroneusEnvDivisions.minItem({ |d| (d.log2 - value.max(0.001).log2).abs }) }
    { ~erroneusEnvRanges[field].isNil } { nil }
    { [\target, \trigger, \sync].includes(field) } { value.round.asInteger.clip(*~erroneusEnvRanges[field]) }
    { (sync == 1) and: { ~erroneusEnvTimeFields.includes(field) } } {
        ~erroneusEnvBeatSteps.minItem({ |b| (b.log2 - value.max(0.001).log2).abs })
    }
    { value.asFloat.clip(*~erroneusEnvRanges[field]) }
};
~erroneusEnvValidTrack = { |track, env|
    track.isInteger and: { track >= 0 and: { track < 4 } } and: { env.isInteger and: { env >= 0 and: { env < 4 } } }
};
// Set one envelope field. Times are read in the envelope's current unit.
~erroneusSetEnvParam = { |track, env, field, value|
    var normalized;
    if(~erroneusEnvValidTrack.value(track, env) and: { ~erroneusEnvParamFields.includes(field) }, {
        normalized = ~erroneusEnvNormalize.value(field, value,
            ~erroneusTrackParams[track][~erroneusEnvParamName.value(env, \sync)]);
        if(field == \sync, {
            ~erroneusSetEnvSync.value(track, env, normalized);
        }, {
            if(normalized.notNil, {
                ~erroneusSetParam.value(track, ~erroneusEnvParamName.value(env, field), normalized);
            }, { ("Envelope " ++ field ++ " needs a number").warn; });
        });
    }, { ("Choose track 0-3, envelope 0-3 and one of " ++ ~erroneusEnvParamFields).warn; });
};
// Switch an envelope between beats (1) and seconds (0). Its times are
// converted at the current tempo, so the shape keeps its length; times
// moving to beats snap to the nearest beat step.
~erroneusSetEnvSync = { |track, env, sync|
    var p, from, secsPerBeat;
    if(~erroneusEnvValidTrack.value(track, env) and: { [0, 1].includes(sync) }, {
        p = ~erroneusTrackParams[track];
        from = p[~erroneusEnvParamName.value(env, \sync)];
        if(from != sync, {
            secsPerBeat = 60 / ~erroneusBPM;
            ~erroneusEnvTimeFields.do({ |field|
                var name = ~erroneusEnvParamName.value(env, field);
                var time = if(sync == 1, { p[name] / secsPerBeat }, { p[name] * secsPerBeat });
                ~erroneusSetParam.value(track, name, ~erroneusEnvNormalize.value(field, time, sync));
            });
            ~erroneusSetParam.value(track, ~erroneusEnvParamName.value(env, \sync), sync);
        });
    }, { "Choose track 0-3, envelope 0-3 and sync 0 (seconds) or 1 (beats).".warn; });
};
// Back to the defaults (target Off) for one envelope.
~erroneusResetEnv = { |track, env|
    var defaults;
    if(~erroneusEnvValidTrack.value(track, env), {
        defaults = ~erroneusDefaultParams.value(track);
        ~erroneusEnvParamFields.do({ |field|
            var name = ~erroneusEnvParamName.value(env, field);
            ~erroneusSetParam.value(track, name, defaults[name]);
        });
    });
};

~erroneusTrackParams = Array.fill(4, { |i| ~erroneusDefaultParams.value(i) });
// Every write to the store is announced (see ~erroneusNotifyChange in
// erroneus-control.scd), whoever made it.
~erroneusRecordParam = { |track, key, value|
    if(track.isInteger and: { track >= 0 and: { track < 4 } }, {
        ~erroneusTrackParams[track][key] = value;
        ~erroneusNotifyChange.value(key, track, value);
    });
};
// Level lives on the track's output strip; every other parameter on the track synth.
~erroneusParamNode = { |track, key|
    if(key == \amp, { ~erroneusTrackOuts !? { |a| a[track] } }, { ~erroneusTracks !? { |a| a[track] } })
};
// ---- Rate limit ----
// The store takes every value at once; the server gets at most
// ~erroneusParamSendHz messages per second for each track parameter. A value
// arriving sooner is sent when the interval ends, so the last value always
// reaches the synth, and a burst of controller messages or slider moves
// costs a bounded stream of /n_set messages. The synth then smooths the
// steps (see ~erroneusControlLags). send reads the store when it runs.
~erroneusParamSendHz = ~erroneusParamSendHz ? 60;
// A reset (new engine session) also cancels sends still waiting.
~erroneusResetParamSends = {
    ~erroneusParamSendGeneration = (~erroneusParamSendGeneration ? 0) + 1;
    ~erroneusParamSentAt = Array.fill(4, { IdentityDictionary.new });
    ~erroneusParamSendPending = Array.fill(4, { IdentitySet.new });
};
~erroneusResetParamSends.value;
~erroneusSendLimited = { |track, key, send|
    var now = SystemClock.seconds, wait, generation = ~erroneusParamSendGeneration;
    wait = (~erroneusParamSentAt[track][key] ? -inf) + (1 / ~erroneusParamSendHz) - now;
    case
    { ~erroneusParamSendPending[track].includes(key) } { }
    { wait <= 0 } { ~erroneusParamSentAt[track][key] = now; send.value }
    {
        ~erroneusParamSendPending[track].add(key);
        SystemClock.sched(wait, {
            if(generation == ~erroneusParamSendGeneration, {
                ~erroneusParamSendPending[track].remove(key);
                ~erroneusParamSentAt[track][key] = SystemClock.seconds;
                send.value;
            });
            nil
        });
    };
};

// Position is stored raw; the synth gets it snapped to an onset when the
// track's onset snap is on (~erroneusApplySnap).
~erroneusSetParam = { |track, key, value|
    ~erroneusRecordParam.value(track, key, value);
    if(track.isInteger and: { track >= 0 and: { track < 4 } }, {
        ~erroneusSendLimited.value(track, key, if(key == \position, {
            { ~erroneusApplySnap.value(track) }
        }, {
            { ~erroneusParamNode.value(track, key).set(key, ~erroneusTrackParams[track][key]) }
        }));
    });
};

// ---- Onset snap ----
// With ~erroneusSnapOnsets[t] on and a ready waveform, Position (grains) and
// startOffset (stem/retrigger playback start) land on the nearest onset, and
// Position drift jumps between onsets instead of sliding.
~erroneusSnapOnsets = ~erroneusSnapOnsets ? Array.fill(4, false);
~erroneusSnapReady = { |track|
    var entry = if(~erroneusWaveforms.notNil, { ~erroneusWaveforms[track] });
    if(~erroneusSnapOnsets[track] and: { entry.notNil and: { entry[\status] == \ready } }, entry)
};
~erroneusSnappedFraction = { |track, fraction|
    var entry = ~erroneusSnapReady.value(track), onsets;
    if(entry.notNil, {
        onsets = [0] ++ entry[\onsets];
        (onsets.minItem({ |f| (f - (fraction * entry[\frames])).abs }) / entry[\frames])
    }, { fraction })
};
// Position drift snaps on the server: the track gets the onset table and
// driftSnap while snap is on and the waveform is ready.
~erroneusPushDriftSnap = { |track|
    var entry = ~erroneusSnapReady.value(track), table;
    if(entry.notNil and: { ~erroneusOnsetBuffers.notNil } and: { ~erroneusOnsetTable.notNil }, {
        table = ~erroneusOnsetTable.value(entry[\onsets], entry[\frames]);
        Server.default.makeBundle(nil, {
            ~erroneusOnsetBuffers[track].setn(0, table[1]);
            ~erroneusTracks[track].set(\onsetCount, table[0].size, \driftSnap, 1);
        });
    }, {
        ~erroneusTracks !? { |a| a[track].set(\driftSnap, 0) };
    });
};
// Send the track's stored position, snapped or not, and the drift snap state.
~erroneusApplySnap = { |track|
    var snapped;
    if(~erroneusTracks.notNil and: { ~erroneusTracks.size > track }, {
        snapped = ~erroneusSnappedFraction.value(track, ~erroneusTrackParams[track][\position]);
        ~erroneusTracks[track].set(\position, snapped,
            \startOffset, if(~erroneusSnapOnsets[track], snapped, 0));
        ~erroneusPushDriftSnap.value(track);
    });
};
~erroneusSetSnapOnsets = { |track, on|
    on = (on == true) or: { on == 1 };
    if(track.isInteger and: { track >= 0 and: { track < 4 } }, {
        ~erroneusSnapOnsets[track] = on;
        ~erroneusApplySnap.value(track);
        ~erroneusNotifyChange.value(\snap, track, on.binaryValue);
        ~erroneusSampleNotify.value;
    }, { "Choose track 0-3 for onset snap.".warn; });
};

// ---- Insert slots (filter, EQ) ----
// Each track's chain is: track synth -> private stereo track bus -> filter
// insert -> EQ insert -> output strip (level, limiter, meter, mute) -> mix bus.
// An insert is a module synth that processes the track bus in place. Each slot
// kind has its own module file (erroneus-filter.scd, erroneus-eq.scd) that
// registers modules with ~erroneusInsertRegister; "Off" runs no synth at all.
// The selection and every module's settings are kept per track and slot, so
// switching modules and back restores what was set.
//
// A parameter is either stepped (steps: allowed values, ascending) or
// continuous (spec: a ControlSpec giving range and warp). Continuous
// parameters are the ones meant to become modulation destinations; the spec
// is what maps a normalized modulation amount onto the parameter.
~erroneusInsertOff = { (id: \off, name: "Off", params: [], bands: [], switches: []) };
// Chain order: earlier slots process the track bus first.
~erroneusInsertSlots = [
    // modControls: controls every module of the slot has, mapped to the track's
    // insert modulation bus channels in order (see ~erroneusModTargetFilterCutoff).
    (kind: \filter, label: "Filter", file: "erroneus-filter.scd", defaultId: \multimode, modules: [~erroneusInsertOff.value],
        modControls: [\cutoffMod]),
    (kind: \eq, label: "EQ", file: "erroneus-eq.scd", defaultId: \eq550, modules: [~erroneusInsertOff.value])
];
~erroneusInsertKinds = ~erroneusInsertSlots.collect(_[\kind]);
~erroneusInsertSlot = { |kind| ~erroneusInsertSlots.detect({ |s| s[\kind] == kind }) };
~erroneusInsertRegister = { |kind, module|
    var slot = ~erroneusInsertSlot.value(kind), at;
    if(slot.isNil, { ("Unknown insert slot " ++ kind).warn }, {
        at = slot[\modules].detectIndex({ |m| m[\id] == module[\id] });
        if(at.isNil, { slot[\modules] = slot[\modules].add(module) }, { slot[\modules][at] = module });
    });
};
~erroneusInsertSlots.do({ |slot|
    var path = thisProcess.nowExecutingPath !? { |p| p.dirname +/+ slot[\file] };
    if(path.notNil and: { File.exists(path) }, {
        thisProcess.interpreter.executeFile(path);
    }, {
        (slot[\file] ++ " was not found beside erroneus-v0.scd; only " ++ slot[\label] ++ " Off is available.").warn;
    });
});
~erroneusInsertModules = { |kind| ~erroneusInsertSlot.value(kind) !? { |s| s[\modules] } ? [] };
~erroneusInsertModule = { |kind, id| ~erroneusInsertModules.value(kind).detect({ |m| m[\id] == id }) };
~erroneusInsertParamSpec = { |kind, id, key|
    (~erroneusInsertModule.value(kind, id) !? { |m| m[\params].detect({ |p| p[\key] == key }) })
};
~erroneusInsertDefaultModuleId = { |kind|
    var id = ~erroneusInsertSlot.value(kind) !? { |s| s[\defaultId] };
    if(~erroneusInsertModule.value(kind, id).notNil, id, \off)
};
// A stepped value snaps to the nearest allowed step (the step itself, so
// includes/== work); a continuous one is clipped to its range.
~erroneusInsertSnap = { |param, value|
    if(value.isNumber.not, { param[\default] }, {
        if(param[\steps].notNil, {
            param[\steps].minItem({ |s| (s - value).abs })
        }, {
            param[\spec].constrain(value).asFloat
        })
    })
};
~erroneusInsertModuleDefaults = { |kind, id|
    var d = IdentityDictionary.new;
    (~erroneusInsertModule.value(kind, id) !? { |m| m[\params] } ? []).do({ |p| d[p[\key]] = p[\default] });
    d
};
~erroneusInsertDefaultState = { |kind|
    var settings = IdentityDictionary.new;
    ~erroneusInsertModules.value(kind).do({ |m| settings[m[\id]] = ~erroneusInsertModuleDefaults.value(kind, m[\id]) });
    (module: ~erroneusInsertDefaultModuleId.value(kind), settings: settings)
};
// ~erroneusInsertStates[kind][track] -> (module: id, settings: { id: { key: value } })
~erroneusInsertResetStates = {
    ~erroneusInsertStates = IdentityDictionary.new;
    ~erroneusInsertSynths = IdentityDictionary.new;
    ~erroneusInsertKinds.do({ |kind|
        ~erroneusInsertStates[kind] = Array.fill(4, { ~erroneusInsertDefaultState.value(kind) });
        ~erroneusInsertSynths[kind] = Array.fill(4, nil);
    });
};
~erroneusInsertResetStates.value;

// A module parameter is addressed as <slot kind>.<param key>, e.g.
// \'filter.cutoff', and always means the slot's current module.
~erroneusInsertAddress = { |kind, key| (kind.asString ++ "." ++ key.asString).asSymbol };
// Announce a slot's module and the current module's values.
~erroneusInsertNotifyAll = { |kind, track|
    var state = ~erroneusInsertStates[kind][track];
    ~erroneusNotifyChange.value(kind, track, state[\module]);
    state[\settings][state[\module]] !? { |values|
        values.keysValuesDo({ |key, value| ~erroneusNotifyChange.value(~erroneusInsertAddress.value(kind, key), track, value) });
    };
};

// Replace the track's insert synth with one for the slot's current module.
// Runs only with a live engine. The synth goes right after the nearest
// running insert earlier in the chain, or after the track synth, so slots
// stay in chain order before the track's output strip.
~erroneusInsertRestart = { |kind, track|
    var module, old, settings, before, target;
    if(~erroneusTrackBuses.notNil and: { ~erroneusTracks.notNil } and: { ~erroneusTracks[track].notNil }, {
        module = ~erroneusInsertModule.value(kind, ~erroneusInsertStates[kind][track][\module]);
        settings = ~erroneusInsertStates[kind][track][\settings][module[\id]];
        old = ~erroneusInsertSynths[kind][track];
        before = ~erroneusInsertKinds.copyRange(0, ~erroneusInsertKinds.indexOf(kind) - 1);
        target = before.reverse.collect({ |k| ~erroneusInsertSynths[k][track] }).detect(_.notNil)
            ? ~erroneusTracks[track];
        Server.default.makeBundle(nil, {
            if(old.notNil, { old.free; });
            ~erroneusInsertSynths[kind][track] = module[\defName] !? { |defName|
                Synth.after(target, defName,
                    [\bus, ~erroneusTrackBuses[track].index] ++ settings.asKeyValuePairs
                    ++ ~erroneusInsertModMap.value(kind, track))
            };
        });
    });
};

// Synth arguments mapping a slot's modulation controls to the track's bus
// ("c<index>" maps a control to a control bus when the synth starts).
~erroneusInsertModMap = { |kind, track|
    var controls = ~erroneusInsertSlot.value(kind)[\modControls] ? [];
    if(~erroneusInsertModBuses.isNil, { [] }, {
        controls.collect({ |key, i| [key, "c" ++ (~erroneusInsertModBuses[track].index + i)] }).flatten
    })
};

~erroneusValidInsert = { |kind, track|
    ~erroneusInsertKinds.includes(kind) and: { track.isInteger and: { track >= 0 and: { track < 4 } } }
};

~erroneusSetInsertModule = { |kind, track, id|
    if(~erroneusValidInsert.value(kind, track) and: { ~erroneusInsertModule.value(kind, id).notNil }, {
        if(~erroneusInsertStates[kind][track][\module] != id, {
            ~erroneusInsertStates[kind][track][\module] = id;
            ~erroneusInsertRestart.value(kind, track);
            ~erroneusInsertNotifyAll.value(kind, track);
        });
    }, {
        ("Choose track 0-3 and a " ++ kind ++ " module: " ++ ~erroneusInsertModules.value(kind).collect(_[\id])).warn;
    });
};

// Set one parameter of a module (the slot's current module by default). The
// value snaps to a step or clips to the range. Another module's settings are
// stored for when it is selected.
~erroneusSetInsertParam = { |kind, track, key, value, id|
    var spec;
    if(~erroneusValidInsert.value(kind, track), {
        id = id ? ~erroneusInsertStates[kind][track][\module];
        spec = ~erroneusInsertParamSpec.value(kind, id, key);
    });
    if(spec.notNil, {
        value = ~erroneusInsertSnap.value(spec, value);
        ~erroneusInsertStates[kind][track][\settings][id][key] = value;
        if(id == ~erroneusInsertStates[kind][track][\module], {
            ~erroneusInsertSynths[kind][track] !? { |synth| synth.set(key, value) };
            ~erroneusNotifyChange.value(~erroneusInsertAddress.value(kind, key), track, value);
        });
    }, {
        ("Unknown " ++ kind ++ " parameter " ++ key ++ " for module " ++ id ++ " on track " ++ track).warn;
    });
};

// Back to the slot's default module with every module at its defaults.
~erroneusResetInsert = { |kind, track|
    if(~erroneusValidInsert.value(kind, track), {
        ~erroneusInsertStates[kind][track] = ~erroneusInsertDefaultState.value(kind);
        ~erroneusInsertRestart.value(kind, track);
        ~erroneusInsertNotifyAll.value(kind, track);
    });
};

// Shorthands per slot.
~erroneusSetEqModule = { |track, id| ~erroneusSetInsertModule.value(\eq, track, id) };
~erroneusSetEqParam = { |track, key, value, id| ~erroneusSetInsertParam.value(\eq, track, key, value, id) };
~erroneusResetEq = { |track| ~erroneusResetInsert.value(\eq, track) };
~erroneusSetFilterModule = { |track, id| ~erroneusSetInsertModule.value(\filter, track, id) };
~erroneusSetFilterParam = { |track, key, value, id| ~erroneusSetInsertParam.value(\filter, track, key, value, id) };
~erroneusResetFilter = { |track| ~erroneusResetInsert.value(\filter, track) };

// Loop lengths divide the master 64-beat cycle exactly.
~erroneusLoopBeats = [0.25, 0.5, 1, 2, 4, 8, 16, 32, 64];
// Modes: 0 free, 1 sync, 2 retrigger, 3 stem, 4 sync all.
~erroneusSetSamplePlayback = { |track, mode = 0, beats = 4|
    if(~erroneusSampleValidTrack.value(track) and: {
        [0, 1, 2, 3, 4].includes(mode) and: { ~erroneusLoopBeats.includes(beats) }
    }, {
        ~erroneusTracks[track].set(\samplePlayback, mode, \sampleBeats, beats);
        ~erroneusPlaybackModes[track] = mode;
        ~erroneusPlaybackBeats[track] = beats;
        ~erroneusNotifyChange.value(\playbackMode, track, mode);
        ~erroneusNotifyChange.value(\playbackBeats, track, beats);
        ~erroneusSampleNotify.value;
    }, { "Choose track 0-3, mode 0 free / 1 sync / 2 retrigger / 3 stem / 4 sync all, and 0.25-64 power-of-two beats.".warn; });
};
// ---- Playback regions and direct-playback shape (#19) ----
// The selected waveform regions become the track's direct-playback regions.
// Each track owns a fixed 64-pair table, rewritten in place, so a selection
// change never reallocates. No selection plays the whole file.
// A second table holds each region's start offset in the regions laid end to
// end (regionCount + 1 ascending values, padded with the total) for Sync All.
~erroneusRegionMax = 64;
~erroneusRegionCumulative = { |spans|
    var offsets = [0];
    spans.do({ |span| offsets = offsets.add(offsets.last + (span[1] - span[0])); });
    offsets ++ Array.fill(~erroneusRegionMax + 1 - offsets.size, { offsets.last })
};
// The pairs table, padded past the last pair so a search never reads stale pairs.
~erroneusRegionPad = 1e9;
~erroneusRegionTable = { |spans|
    var flat = spans.flatten;
    flat ++ Array.fill((~erroneusRegionMax * 2) - flat.size, { ~erroneusRegionPad })
};
// Region tables come in two banks per track (see the track SynthDef): the
// track plays one, ~erroneusRegionActiveBank[track] as it last reported, and
// switches at its next boundary to ~erroneusRegionBank[track], the one last
// written. A selection change rewrites the bank not playing: the pending one
// if a switch is still waiting, otherwise the other one.
~erroneusRegionCountKeys = [\regionCount, \regionCount1];
~erroneusRegionResetBanks = {
    ~erroneusRegionBank = Array.fill(4, 0);
    ~erroneusRegionActiveBank = Array.fill(4, 0);
};
~erroneusRegionResetBanks.value;
~erroneusRegionPush = { |track|
    var spans, bank;
    if(~erroneusSampleValidTrack.value(track) and: { ~erroneusRegionBuffers.notNil }
        and: { ~erroneusRegionCumBuffers.notNil }, {
        spans = if(~erroneusWaveformSelectedSpans.notNil, {
            ~erroneusWaveformSelectedSpans.value(track)
        }, { [] });
        spans = spans.sort({ |a, b| a[0] <= b[0] }).keep(~erroneusRegionMax);
        bank = if(~erroneusRegionBank[track] == ~erroneusRegionActiveBank[track], {
            1 - ~erroneusRegionActiveBank[track]
        }, { ~erroneusRegionBank[track] });
        Server.default.makeBundle(nil, {
            ~erroneusRegionBuffers[track][bank].setn(0, ~erroneusRegionTable.value(spans));
            ~erroneusRegionCumBuffers[track][bank].setn(0, ~erroneusRegionCumulative.value(spans));
            ~erroneusTracks[track].set(~erroneusRegionCountKeys[bank], spans.size, \regionBank, bank);
        });
        ~erroneusRegionBank[track] = bank;
        ~erroneusRegionCounts[track] = spans.size;
    });
};

// ---- Pads (#15) ----
// A pad hit jumps a track to a region and keeps playing (the command is in
// erroneus-control.scd). Pad N (0-15) plays the Nth selected region in file
// order or, with nothing selected, the file's Nth region; a pad with no such
// region does nothing. Pad assignments in the Samples window come later.
~erroneusPadCount = 16;
~erroneusPadRegion = { |track, pad|
    var entry = ~erroneusWaveforms !? { |w| w[track] }, spans;
    if(entry.notNil and: { entry[\status] == \ready } and: { pad.isInteger } and: { pad >= 0 }, {
        spans = ~erroneusWaveformSelectedSpans.value(track).sort({ |a, b| a[0] <= b[0] });
        if(spans.isEmpty, {
            if(pad < ~erroneusWaveformRegionCount.value(entry), { ~erroneusWaveformRegion.value(entry, pad) })
        }, { spans[pad] })
    })
};
// Direct playback to the span's start, the pad region playing at gain 0-1
// (see the track SynthDef's pad jumps).
~erroneusPadJump = { |track, span, gain = 1|
    if(~erroneusSampleValidTrack.value(track) and: { span.notNil }, {
        ~erroneusTracks[track].set(\jumpStart, span[0], \jumpEnd, span[1], \jumpGain, gain.clip(0, 1), \t_jump, 1);
        true
    }, { false })
};
// Pad timing per track: 0 jumps at once, 1 at the track's next boundary.
~erroneusPadTimings = Array.fill(4, 0);
~erroneusSetPadTiming = { |track, timing|
    if(~erroneusSampleValidTrack.value(track) and: { [0, 1].includes(timing) }, {
        ~erroneusTracks[track].set(\padTiming, timing);
        ~erroneusPadTimings[track] = timing;
        ~erroneusNotifyChange.value(\padTiming, track, timing);
        ~erroneusSampleNotify.value;
    }, { "Choose track 0-3 and pad timing 0 (at once) or 1 (next boundary).".warn; });
};

// Onset table for drift snap: [0] ++ onsets as buffer fractions, ascending,
// padded with 2 so IndexInBetween never sees a smaller value past the end.
~erroneusOnsetMax = 1024;
~erroneusOnsetTable = { |onsetFrames, frames|
    var fractions;
    fractions = ([0] ++ onsetFrames.collect({ |f| f / frames.max(1) })).keep(~erroneusOnsetMax);
    [fractions, fractions ++ Array.fill(~erroneusOnsetMax - fractions.size, 2)]
};

// rate: signed direct playback rate, -2..2 (negative = reverse). Sync mode
// uses only the sign: it always fills the loop with the region.
~erroneusSetDirectRate = { |track, rate = 1|
    if(~erroneusSampleValidTrack.value(track) and: { rate.isNumber }, {
        rate = rate.clip(-2, 2);
        ~erroneusTracks[track].set(\directRate, rate);
        ~erroneusDirectRates[track] = rate;
        ~erroneusNotifyChange.value(\directRate, track, rate);
        ~erroneusSampleNotify.value;
    }, { "Choose track 0-3 and a rate between -2 and 2.".warn; });
};

// Fade in and fade out at region edges, 0-50 ms each (0 = hard cut). Fade in
// is at the start of what is heard, so it moves to the region end when
// playing backwards. Omit outMs to use the same length for both.
~erroneusSetEdgeFade = { |track, inMs = 2, outMs|
    outMs = outMs ? inMs;
    if(~erroneusSampleValidTrack.value(track) and: { inMs.isNumber and: { outMs.isNumber } }, {
        inMs = inMs.clip(0, 50);
        outMs = outMs.clip(0, 50);
        ~erroneusTracks[track].set(\fadeInMs, inMs, \fadeOutMs, outMs);
        ~erroneusEdgeFades[track] = [inMs, outMs];
        ~erroneusNotifyChange.value(\fadeInMs, track, inMs);
        ~erroneusNotifyChange.value(\fadeOutMs, track, outMs);
        ~erroneusSampleNotify.value;
    }, { "Choose track 0-3 and fades of 0-50 ms.".warn; });
};

~erroneusMetronomeLevel = 0;
~erroneusSetMetronome = { |level = 0|
    if(~erroneusMetronome.notNil and: { level.isNumber and: { level >= 0 and: { level <= 0.15 } } }, {
        ~erroneusMetronome.set(\amp, level);
        ~erroneusMetronomeLevel = level;
        ~erroneusNotifyChange.value(\metronome, nil, level);
        ~erroneusSampleNotify.value;
    }, { "Start engine and choose metronome level 0-0.15.".warn; });
};
~erroneusMakeMetronomeDef = {
    SynthDef(\erroneusMetronome, { |phaseBus = 0, amp = 0, out = 0|
        var c, tick, accent, click;
        c = In.ar(phaseBus, 5);
        tick = ((HPZ1.ar(c[0]) < -0.1) + c[2]).clip(0, 1) * c[3];
        accent = Latch.ar((c[1] < 0.01), tick);
        click = SinOsc.ar(1000 + (accent * 700)) * Decay2.ar(tick, 0.001, 0.035);
        Out.ar(out, Limiter.ar(click * Lag.kr(amp, 0.02), 0.7) ! 2);
    })
};

// Measure sample peaks over reporting intervals. Enable replies only while a
// meter panel is open. A delayed reset leaves the completed peak for SendReply.
~erroneusMeterSignal = { |signal, enabled, id|
    var tick = Impulse.kr(15);
    SendReply.kr(tick * enabled, '/erroneus/levels',
        Peak.kr(signal, Delay1.kr(tick)), id);
};

~erroneusMeterValues = Array.fill(5, { [0, 0] });
~erroneusMeterClients = ~erroneusMeterClients ? IdentityDictionary.new;
~erroneusPublishMeter = { |index, peaks|
    ~erroneusMeterValues[index] = peaks;
    ~erroneusMeterClients.values.do({ |action| action.value(index, peaks); });
};
~erroneusRefreshMetering = {
    var enabled = (~erroneusMeterClients.size > 0).binaryValue;
    if(~erroneusTrackOuts.notNil, {
        ~erroneusTrackOuts.do({ |strip| if(strip.notNil, { strip.set(\meterEnabled, enabled); }); });
    });
    if(~erroneusMaster.notNil, { ~erroneusMaster.set(\meterEnabled, enabled); });
};
~erroneusSubscribeMeters = { |key, action|
    ~erroneusMeterClients[key] = action;
    if(~erroneusMeterReply.isNil, {
        ~erroneusMeterReply = OSCFunc({ |msg|
            var index = msg[2].asInteger, nodeID = msg[1], peaks = msg.copyRange(3, 4);
            {
                var node;
                if(index == 4, { node = ~erroneusMaster; }, {
                    if(~erroneusTrackOuts.notNil and: { index >= 0 and: { index < 4 } }, {
                        node = ~erroneusTrackOuts[index];
                    });
                });
                if(~erroneusMeterClients.size > 0 and: { node.notNil and: { node.nodeID == nodeID } }, {
                    ~erroneusPublishMeter.value(index, peaks);
                });
            }.defer;
        }, '/erroneus/levels', Server.default.addr).permanent_(true);
    });
    ~erroneusRefreshMetering.value;
    5.do({ |index| action.value(index, ~erroneusMeterValues[index]); });
};
~erroneusUnsubscribeMeters = { |key|
    ~erroneusMeterClients.removeAt(key);
    if(~erroneusMeterClients.size == 0, {
        if(~erroneusMeterReply.notNil, {
            ~erroneusMeterReply.free;
            ~erroneusMeterReply = nil;
        });
        ~erroneusMeterValues = Array.fill(5, { [0, 0] });
    });
    ~erroneusRefreshMetering.value;
};

// Playhead reports: [directFrame, grainFrame, playbackMode, grainMix, gate,
// sequencePositionBeats, sequencerActive, receivedAt] per track,
// only while a subscriber (the waveform view) exists.
~erroneusPlayheadValues = Array.fill(4, { nil });
~erroneusPlayheadClients = ~erroneusPlayheadClients ? IdentityDictionary.new;
~erroneusRefreshPlayheads = {
    var enabled = (~erroneusPlayheadClients.size > 0).binaryValue;
    if(~erroneusTracks.notNil, {
        ~erroneusTracks.do({ |track| if(track.notNil, { track.set(\playheadEnabled, enabled); }); });
    });
};
~erroneusSubscribePlayheads = { |key, action|
    ~erroneusPlayheadClients[key] = action;
    if(~erroneusPlayheadReply.isNil, {
        ~erroneusPlayheadReply = OSCFunc({ |msg|
            var index = msg[2].asInteger, nodeID = msg[1], values = msg.copyRange(3, 9) ++ [SystemClock.seconds];
            {
                if(~erroneusPlayheadClients.size > 0 and: { index >= 0 and: { index < 4 } } and: {
                    ~erroneusTracks.notNil and: { ~erroneusTracks[index].notNil and: {
                        ~erroneusTracks[index].nodeID == nodeID
                    } }
                }, {
                    ~erroneusPlayheadValues[index] = values;
                    ~erroneusPlayheadClients.values.do({ |a| a.value(index, values); });
                });
            }.defer;
        }, '/erroneus/playhead', Server.default.addr).permanent_(true);
    });
    ~erroneusRefreshPlayheads.value;
};
~erroneusUnsubscribePlayheads = { |key|
    ~erroneusPlayheadClients.removeAt(key);
    if(~erroneusPlayheadClients.size == 0, {
        if(~erroneusPlayheadReply.notNil, {
            ~erroneusPlayheadReply.free;
            ~erroneusPlayheadReply = nil;
        });
        ~erroneusPlayheadValues = Array.fill(4, { nil });
    });
    ~erroneusRefreshPlayheads.value;
};

// Protect the hardware output from the combined levels of all tracks and click.
// Keep the shared output stage after the track group and use a private mix bus.
~erroneusMakeMasterDef = {
    SynthDef(\erroneusMaster, { |mixBus = 0, out = 0, meterEnabled = 0|
        var signal = Limiter.ar(In.ar(mixBus, 2), 0.95, 0.002);
        ~erroneusMeterSignal.value(signal, meterEnabled, 4);
        Out.ar(out, signal);
    })
};

// A track's output strip, after its EQ insert: level, safety limiter, meter
// tap and mute. Reads the track's private stereo bus, writes the mix bus.
~erroneusMakeTrackOutDef = {
    SynthDef(\erroneusTrackOut, { |in = 0, out = 0, voice = 0, amp = 0.25, mute = 0, meterEnabled = 0|
        var trackLevel, outputSignal;
        trackLevel = Lag.kr(amp.clip(0, 1), 0.02);
        outputSignal = Limiter.ar(LeakDC.ar(In.ar(in, 2) * trackLevel), 0.7);
        // Meter the post-fader signal even when the track is muted.
        ~erroneusMeterSignal.value(outputSignal, meterEnabled, voice);
        Out.ar(out, outputSignal * Lag.kr(1 - mute.clip(0, 1), 0.02));
    })
};

// Continuous controls are smoothed in the synth (a control lag); the times
// come from ~erroneusControlLags when the engine starts.
~erroneusMakeTrackDef = {
    var graph = {
        |out = 0, sampleBuf = 0, sampleRightBuf = 0, loaded = 0, startOffset = 0, clockPhaseBus = 0, clockDivision = 0,
         samplePlayback = 0, sampleBeats = 4,
         voice = 0,
         grainMix = 0.8, density = 15,
         grainDur = 0.22, pitch = 1, position = 0.35,
         scanHz = 0, spray = 0,
         ringMix = 0, root = 110, ringTime = 0.15,
         drive = 0, space = 0,
         evolve = 0,
         mod1Wave = 0, mod1Target = 0, mod1Rate = 0.12, mod1Depth = 0, mod1SyncDivision = 0,
         mod2Wave = 2, mod2Target = 0, mod2Rate = 0.30, mod2Depth = 0, mod2SyncDivision = 0,
         mod3Wave = 3, mod3Target = 0, mod3Rate = 0.60, mod3Depth = 0, mod3SyncDivision = 0,
         mod4Wave = 4, mod4Target = 0, mod4Rate = 1.00, mod4Depth = 0, mod4SyncDivision = 0,
         env1Target = 0, env1Depth = 1, env1Trigger = 0, env1Division = 1, env1Rate = 0.5, env1Sync = 1,
         env1Attack = 0.25, env1Decay = 1, env1Sustain = 0.5, env1Release = 1, env1Gate = 2,
         env2Target = 0, env2Depth = 1, env2Trigger = 0, env2Division = 2, env2Rate = 0.5, env2Sync = 1,
         env2Attack = 0.25, env2Decay = 1, env2Sustain = 0.5, env2Release = 1, env2Gate = 2,
         env3Target = 0, env3Depth = 1, env3Trigger = 0, env3Division = 4, env3Rate = 0.5, env3Sync = 1,
         env3Attack = 0.25, env3Decay = 1, env3Sustain = 0.5, env3Release = 1, env3Gate = 2,
         env4Target = 0, env4Depth = 1, env4Trigger = 0, env4Division = 0.5, env4Rate = 0.5, env4Sync = 1,
         env4Attack = 0.25, env4Decay = 1, env4Sustain = 0.5, env4Release = 1, env4Gate = 2,
         seqOn = 0, seqTimeBuf = 0, seqParamBuf = 0, seqBeats = 4, bpm = 120, playheadEnabled = 0,
         regionBuf = 0, regionCumBuf = 0, regionCount = 0, directRate = 1, fadeInMs = 2, fadeOutMs = 2,
         regionBuf1 = 0, regionCumBuf1 = 0, regionCount1 = 0, regionBank = 0,
         onsetBuf = 0, onsetCount = 0, driftSnap = 0,
         jumpStart = 0, jumpEnd = 0, jumpGain = 1, t_jump = 0, padTiming = 0,
         insertModBus = 0|

        var material, sampleDirect;
        var sampleGrains, stemFrame, readFrame;
        var samplePhase, activeBuf, activeRightBuf, sampleOn, phase, readPos;
        var loopPhase, loopTrigger, syncedFrame, retriggerFrame, retriggerGate, sampleFrames, playbackGate;
        var grainTrigger, freeGrainTrigger, barPhase, gridTrigger;
        var clockSignals, clockReset, clockGate;
        var granular, sound, ring, colored;
        var outputSignal, drift, driftPos, onsetIdx, onsetLo, onsetHi, onsetLoPos, onsetHiPos, snappedPos;
        var waveSignal, modFor, modAmount, m1, m2, m3, m4, envSignal, envs, envSeqTrig, grainSyncDivision, gridTick;
        var effectivePosition, effectiveScan, effectiveSpray, effectiveDensity;
        var effectiveDuration, effectivePitch, effectiveGrainMix;
        var effectiveRingMix, effectiveRoot, effectiveRingTime;
        var effectiveDrive, effectiveSpace;
        var seqActive, seqBeatNow, seqDelta, seqResync, seqPos, seqIdx, seqTrig, seqTableEdit, seqRow, seqRatio;
        var seqElapsed, seqSecsPerBeat, seqRegionSecs, seqGateSecs, seqRawFrame, seqGate;
        var seqEnv, seqFrame, seqGrainRatio;
        var hasRegion, beatCount, loopBeats, regionIdx, regionStart, regionEnd, regionLen;
        var unionStart, unionEnd, rate, reverse, retriggerOffset, edgeGain;
        var readSpeed, lowMs, highMs, lowFrames, highFrames, edgeFor;
        var allTotal, allTarget, allIdx, allStart, allEnd, allFrame, allGain, joinedIn, joinedOut;
        var feedback, stepTrigger, bankTrigger, activeBank, regionTable, regionCumTable, activeCount;
        var nextFrom, nextIdx, currentStart, freeWrap, phaseK;
        // Pad jump signals (#15), kept in one event: a SynthDef function
        // allows at most 255 variables.
        var pad = (), normalStart, loopSecs;

        // All four tracks read a single server-owned phase timeline.
        // Ordered clock node supplies current-block samples on these buses.
        clockSignals = In.ar(clockPhaseBus, 5);
        barPhase = clockSignals[1];
        clockReset = A2K.kr(clockSignals[2]);
        clockGate = A2K.kr(clockSignals[3]);

        // Sample L/R are separate mono file buffers so GrainBuf can read both
        // channels with identical onset and position. For a mono sample the
        // right reader aliases the left buffer. An unloaded track reads a short
        // silent idle buffer, so it stays quiet; loaded gates telemetry and the
        // step sequencer.
        sampleOn = loaded.clip(0, 1);
        activeBuf = sampleBuf;
        activeRightBuf = sampleRightBuf;
        sampleFrames = BufFrames.kr(activeBuf).max(2);
        // Playback regions (#19). A region table holds [startFrame, endFrame]
        // pairs, ascending, padded with a large value; 0 regions means the
        // whole file. Each track has two tables (bank 0: regionBuf,
        // regionCumBuf, regionCount; bank 1: the same with 1). The engine writes
        // the one not playing and points regionBank at it; the track switches
        // only at a boundary, so a table never changes under the playhead: at
        // the next loop in Sync, Retrigger and Sync All, at the loop's wrap in
        // Free, at once in Stem (which reads no regions).
        // Sync and Retrigger play one region per loop: the next region after
        // the one just played, in file order, from the table in force, so a
        // selection change lets the current region finish and the rotation
        // carry on through the new selection. A transport reset starts on the
        // first region. Free loops the span from the first region's start to
        // the last region's end.
        // feedback: [start frame of the region playing (-1: none), Free wrap].
        feedback = LocalIn.kr(2, [-1, 0]);
        beatCount = A2K.kr(clockSignals[4]);
        loopBeats = sampleBeats.clip(0.25, 64);
        stepTrigger = (Changed.kr((beatCount / loopBeats).floor) + clockReset + Impulse.kr(0)).clip(0, 1);
        bankTrigger = Select.kr(samplePlayback.clip(0, 4), [
            feedback[1] + Impulse.kr(0), stepTrigger, stepTrigger, 0, stepTrigger
        ]);
        activeBank = Select.kr((samplePlayback - 3).abs < 0.5, [Latch.kr(regionBank, bankTrigger), regionBank]);
        // Pad jumps (#15): t_jump moves direct playback to the start of the
        // region jumpStart..jumpEnd (frames; its end, reversed), at once
        // (padTiming 0) or at the track's next boundary (padTiming 1: the
        // loop in Sync, Retrigger and Sync All, the wrap in Free; Stem has
        // none and jumps at once). A jump that cuts into what is playing
        // (any jump at once, and Free's at its wrap) fades out over
        // fadeOutMs, jumps (pad[\go]) and fades in over fadeInMs; 0 ms cuts out
        // and in around a gap of about 3 ms. The output stays silent for that
        // jump's own control block: the region bounds are control rate, and
        // the audio-rate read position interpolates between the old and new
        // bounds across that block. At a loop boundary the pad region simply
        // takes the place of the next region. Free and Stem carry on from the
        // new position. Sync, Retrigger and Sync All play the region from its
        // start at the mode's speed until the next loop boundary, fading out
        // before it (pad[\active]); the rotation then continues with the region
        // after it, through the feedback below. jumpGain (the hit's velocity
        // gain) applies to direct playback for the pad region only: until
        // that loop boundary, or in Free and Stem until playback leaves it.
        pad[\isFree] = samplePlayback.abs < 0.5;
        pad[\isStem] = (samplePlayback - 3).abs < 0.5;
        pad[\waitBoundary] = (padTiming > 0.5) * (1 - pad[\isStem]);
        pad[\boundaryTrig] = Select.kr(samplePlayback.clip(0, 4), [feedback[1], stepTrigger, stepTrigger, 0, stepTrigger]);
        pad[\boundaryArmed] = SetResetFF.kr(t_jump * pad[\waitBoundary], pad[\boundaryTrig] * (1 - t_jump));
        pad[\boundaryFire] = pad[\boundaryTrig] * Delay1.kr(pad[\boundaryArmed]);
        pad[\duckStart] = ((t_jump * (1 - pad[\waitBoundary])) + (pad[\boundaryFire] * pad[\isFree])).clip(0, 1);
        pad[\goDuck] = TDelay.kr(pad[\duckStart], (fadeOutMs.clip(0, 50) * 0.001) + (2 * ControlDur.ir));
        pad[\pending] = SetResetFF.kr(pad[\duckStart], pad[\goDuck]);
        pad[\mode] = (((samplePlayback - 1).abs < 0.5) + ((samplePlayback - 2).abs < 0.5)
            + ((samplePlayback - 4).abs < 0.5)).clip(0, 1);
        pad[\syncFire] = pad[\boundaryFire] * pad[\mode];
        pad[\go] = (pad[\goDuck] + pad[\syncFire]).clip(0, 1);
        pad[\start] = Latch.kr(jumpStart, pad[\go]).clip(0, sampleFrames - 2);
        pad[\end] = Latch.kr(jumpEnd, pad[\go]).clip(pad[\start] + 1, sampleFrames);
        pad[\active] = SetResetFF.kr(pad[\go] * pad[\mode],
            (stepTrigger + Changed.kr(samplePlayback)).clip(0, 1) * (1 - pad[\go]));
        pad[\goA] = T2A.ar(pad[\go] * pad[\mode]);
        regionTable = Select.kr(activeBank, [regionBuf, regionBuf1]);
        regionCumTable = Select.kr(activeBank, [regionCumBuf, regionCumBuf1]);
        activeCount = Select.kr(activeBank, [regionCount, regionCount1]);
        hasRegion = activeCount > 0.5;
        // The first region starting after the one playing; past the last, the
        // first. IndexInBetween answers 0 below the first value.
        nextFrom = feedback[0] + 0.5;
        nextIdx = Select.kr(nextFrom < BufRd.kr(1, regionTable, 0, 0, 1), [
            (IndexInBetween.kr(regionTable, nextFrom).floor / 2).floor + 1, 0
        ]);
        nextIdx = nextIdx * (nextIdx < activeCount) * (1 - clockReset.clip(0, 1));
        regionIdx = Latch.kr(nextIdx, stepTrigger);
        // After a mode change the latched region may lie past a newer table's end.
        regionIdx = regionIdx * (regionIdx < activeCount) * hasRegion;
        currentStart = BufRd.kr(1, regionTable, regionIdx * 2, 0, 1);
        normalStart = Select.kr(hasRegion, [
            startOffset.clip(0, 1) * sampleFrames,
            currentStart
        ]).clip(0, sampleFrames - 2);
        regionStart = Select.kr(pad[\active], [normalStart, pad[\start]]);
        regionEnd = Select.kr(pad[\active], [
            Select.kr(hasRegion, [
                sampleFrames,
                BufRd.kr(1, regionTable, (regionIdx * 2) + 1, 0, 1)
            ]).clip(normalStart + 1, sampleFrames),
            pad[\end]
        ]);
        unionStart = Select.kr(hasRegion, [0, BufRd.kr(1, regionTable, 0, 0, 1)]).clip(0, sampleFrames - 2);
        unionEnd = Select.kr(hasRegion, [
            sampleFrames,
            BufRd.kr(1, regionTable, ((activeCount.max(1) - 1) * 2) + 1, 0, 1)
        ]).clip(unionStart + 1, sampleFrames);
        // Signed direct rate: negative plays backwards. Sync uses only its sign.
        rate = directRate.clip(-2, 2);
        rate = Select.kr(rate.abs < 0.01, [rate, 0.01]);
        reverse = rate < 0;
        // A pad jump restarts Free at the pad region's start, inside the loop span.
        pad[\freeReset] = (Changed.kr(unionStart) + Changed.kr(unionEnd) + Changed.kr(reverse)).clip(0, 1);
        pad[\freeJumped] = SetResetFF.kr(pad[\go], pad[\freeReset]);
        samplePhase = Phasor.ar(
            T2A.ar((pad[\freeReset] + pad[\go]).clip(0, 1)),
            BufRateScale.kr(activeBuf) * rate, unionStart, unionEnd,
            Select.kr(pad[\freeJumped], [
                Select.kr(reverse, [unionStart, unionEnd - 1]),
                Select.kr(reverse, [pad[\start], pad[\end] - 1]).clip(unionStart, unionEnd - 1)
            ])
        );
        // Free wraps (the position runs back) switch region tables.
        phaseK = A2K.kr(samplePhase);
        freeWrap = Select.kr(reverse, [HPZ1.kr(phaseK) < 0, HPZ1.kr(phaseK) > 0]);
        // Free's pad region lasts until playback passes its end (its start,
        // reversed) or wraps; a backward jump is not a wrap.
        pad[\freePass] = SetResetFF.kr(pad[\go] * pad[\isFree],
            (Select.kr(reverse, [phaseK >= (pad[\end] - 1), phaseK <= pad[\start]]) + freeWrap).clip(0, 1) * (1 - pad[\go]));
        // A pad region counts as the region playing, so the rotation goes on after it.
        LocalOut.kr([Select.kr(pad[\active], [Select.kr(hasRegion, [-1, currentStart]), pad[\start]]), freeWrap]);
        // Tell the engine which table plays, so it never writes that one.
        SendReply.kr(Changed.kr(activeBank), '/erroneusRegionBank', [voice, activeBank]);
        // Full-file stem mode runs at native speed, independent of the clock's
        // 64-beat grid cycle. A shared reset starts all armed stems at frame 0;
        // transport pause holds their positions, with no truncated loop.
        // A pad jump moves a stem to the pad region's start.
        pad[\stemReset] = (Changed.kr(activeBuf) + Changed.kr(samplePlayback)).clip(0, 1);
        pad[\stemJumped] = SetResetFF.kr(pad[\go], (pad[\stemReset] + clockReset).clip(0, 1));
        stemFrame = Phasor.ar(
            (clockSignals[2] + T2A.ar((pad[\stemReset] + pad[\go]).clip(0, 1))).clip(0, 1),
            BufRateScale.kr(activeBuf) * clockSignals[3], 0, sampleFrames,
            Select.kr(pad[\stemJumped], [startOffset.clip(0, 1) * sampleFrames, pad[\start]])
        );
        pad[\stemPass] = SetResetFF.kr(pad[\go] * pad[\isStem],
            ((A2K.kr(stemFrame) >= (pad[\end] - 1)) + pad[\stemReset] + clockReset).clip(0, 1) * (1 - pad[\go]));
        // Every supported loop length divides the shared 64-beat phase.
        // Sync resamples the region to fill the loop; retrigger reads it at the
        // direct rate from its start (or its end, reversed).
        loopPhase = (clockSignals[4] / loopBeats).frac;
        loopTrigger = ((HPZ1.ar(loopPhase) < -0.1) + clockSignals[2]).clip(0, 1) * clockSignals[3];
        regionLen = regionEnd - regionStart;
        loopSecs = loopBeats * 60 / bpm.clip(30, 300);
        // A pad region starts its own pass at the jump and keeps the loop's
        // speed; it pauses with the transport like the loop does.
        // At a boundary the pad region takes the whole loop, like any region.
        pad[\phase] = (loopPhase - Latch.ar(Select.ar(pad[\syncFire], [loopPhase, DC.ar(0)]), pad[\goA])).clip(0, 1);
        pad[\loopPhase] = Select.ar(pad[\active], [loopPhase, pad[\phase]]);
        syncedFrame = regionStart + (Select.ar(reverse, [pad[\loopPhase], 1 - pad[\loopPhase]]) * regionLen);
        // Sync All (#41): every region plays once per loop, back to back in
        // file order, each taking loop time in proportion to its length; the
        // whole sequence is resampled to fill the loop. regionCumBuf holds the
        // offsets of the regions laid end to end. Reverse runs the sequence
        // backwards. With no regions this is the same as Sync.
        allTotal = BufRd.kr(1, regionCumTable, activeCount.clip(0, 64), 0, 1).max(1);
        // From a pad, the sequence runs on from the pad region's place in it.
        pad[\idx] = (IndexInBetween.kr(regionTable, pad[\start] + 0.5).floor / 2).floor.clip(0, (activeCount - 1).max(0));
        allTarget = Select.ar(pad[\active], [
            Select.ar(reverse, [loopPhase, 1 - loopPhase]) * allTotal,
            Select.ar(reverse, [
                BufRd.kr(1, regionCumTable, pad[\idx], 0, 1) + (pad[\phase] * allTotal),
                (BufRd.kr(1, regionCumTable, pad[\idx] + 1, 0, 1) - 1) - (pad[\phase] * allTotal)
            ]).wrap(0, allTotal)
        ]);
        allIdx = IndexInBetween.ar(regionCumTable, allTarget).floor.clip(0, (activeCount - 1).max(0));
        allStart = BufRd.ar(1, regionTable, allIdx * 2, 0, 1);
        allEnd = BufRd.ar(1, regionTable, (allIdx * 2) + 1, 0, 1).max(allStart + 1);
        allFrame = (allStart + allTarget - BufRd.ar(1, regionCumTable, allIdx, 0, 1))
            .clip(allStart, allEnd - 1);
        // No fade where a region continues straight into its neighbour, so
        // adjacent slices play through without a dip.
        joinedIn = (allIdx > 0.5) * ((BufRd.ar(1, regionTable, (allIdx * 2) - 1, 0, 1) - allStart).abs < 0.5);
        joinedOut = (allIdx < (activeCount - 1.5)) * ((BufRd.ar(1, regionTable, (allIdx * 2) + 2, 0, 1) - allEnd).abs < 0.5);
        retriggerOffset = Sweep.ar((loopTrigger + pad[\goA]).clip(0, 1),
            SampleRate.ir * BufRateScale.kr(activeBuf) * rate.abs * clockSignals[3]);
        retriggerFrame = Select.ar(reverse, [
            regionStart + retriggerOffset,
            (regionEnd - 1) - retriggerOffset
        ]);
        retriggerGate = SetResetFF.ar((loopTrigger + pad[\goA]).clip(0, 1),
            (T2A.ar((Changed.kr(samplePlayback) + Changed.kr(sampleBeats) + Changed.kr(activeBuf) + Changed.kr(sampleOn)).clip(0, 1))
                + (clockSignals[2] * (1 - clockSignals[3]))).clip(0, 1) * (1 - loopTrigger) * (1 - pad[\goA]));
        playbackGate = Select.ar(samplePlayback.clip(0, 4), [
            DC.ar(1), clockSignals[3],
            clockSignals[3] * retriggerGate * (retriggerOffset < regionLen),
            clockSignals[3], // Hold playhead and mute output during pause
            clockSignals[3]
        ]);
        readFrame = Select.ar(samplePlayback.clip(0, 4), [
            samplePhase, syncedFrame, retriggerFrame.clip(regionStart, regionEnd - 1),
            stemFrame, Select.ar(hasRegion, [syncedFrame, allFrame])
        ]);
        // Short linear fades at the playing region's edges remove clicks at cut
        // points without a grain window; 0 ms plays a hard edge. Fade lengths
        // are heard time, converted to source frames at the speed each mode
        // reads the file. Fade in is at the low edge playing forwards and at
        // the high edge in reverse. Stem mode plays the whole file, unfaded.
        readSpeed = Select.kr(samplePlayback.clip(0, 4), [
            SampleRate.ir * BufRateScale.kr(activeBuf) * rate.abs,
            regionLen / loopSecs,
            SampleRate.ir * BufRateScale.kr(activeBuf) * rate.abs,
            1,
            Select.kr(hasRegion, [regionLen, allTotal]) / loopSecs
        ]);
        lowMs = Select.kr(reverse, [fadeInMs, fadeOutMs]).clip(0, 50);
        highMs = Select.kr(reverse, [fadeOutMs, fadeInMs]).clip(0, 50);
        lowFrames = (lowMs * 0.001 * readSpeed).max(1);
        highFrames = (highMs * 0.001 * readSpeed).max(1);
        // Gain for a span lo..hi; a zero-length fade or a joined edge is 1.
        edgeFor = { |lo, hi, joinLo = 0, joinHi = 0|
            min(max((readFrame - lo) / lowFrames, (lowMs <= 0) + joinLo),
                max((hi - readFrame) / highFrames, (highMs <= 0) + joinHi))
        };
        allGain = Select.ar(hasRegion, [
            edgeFor.value(regionStart, regionEnd),
            edgeFor.value(allStart, allEnd, joinedIn, joinedOut)
        ]);
        edgeGain = Select.ar(samplePlayback.clip(0, 4), [
            edgeFor.value(unionStart, unionEnd),
            edgeFor.value(regionStart, regionEnd),
            edgeFor.value(regionStart, regionEnd),
            DC.ar(1),
            allGain
        ]).clip(0, 1);
        // Pad jumps: out, jump (silent for its block), in; a pad region fades
        // out before the loop boundary that ends it.
        pad[\duck] = Sweep.ar(T2A.ar(pad[\goDuck]), 1) - ControlDur.ir;
        pad[\duck] = Select.ar(pad[\pending], [
            Select.ar(fadeInMs > 0, [pad[\duck] >= 0, (pad[\duck] * 1000 / fadeInMs.max(0.01)).clip(0, 1)]),
            // A second hit while a jump is pending (TDelay ignores it, and
            // the jump takes its region) does not restart the fade.
            (1 - Sweep.ar(T2A.ar(pad[\duckStart] * (1 - Delay1.kr(pad[\pending]))), 1000 / fadeOutMs.max(0.01))).clip(0, 1)
        ]);
        pad[\edge] = Select.ar(pad[\active] * (fadeOutMs > 0), [
            DC.ar(1), ((1 - loopPhase) * loopSecs * 1000 / fadeOutMs.max(0.01)).clip(0, 1)
        ]);
        pad[\gain] = Select.kr(Select.kr(samplePlayback.clip(0, 4), [pad[\freePass], pad[\active], pad[\active], pad[\stemPass], pad[\active]]), [
            1, Latch.kr(jumpGain, pad[\go]).clip(0, 1)
        ]);
        playbackGate = playbackGate * edgeGain * pad[\duck] * pad[\edge] * pad[\gain];
        // Step sequencer voice. With ~erroneusSequencerInSynth = false the SynthDef is
        // built without any sequencer UGens (an A/B switch for CPU comparisons).
        // Otherwise seqOn = 0 leaves every path below untouched.
        // seqTimeBuf holds ascending hit times in beats, with row 0 a silent
        // sentinel at -1. seqParamBuf holds 8 floats per row:
        //   0 startFrac  1 endFrac  2 tailBeats  3 amp  4 ratio  5 slotBeats  6 isRegion
        // Position and row lookup run at control rate, so hit timing is block
        // accurate at about 1.3 ms. Only the playhead and envelope are audio rate.
        // The position follows the shared 64-beat phase by its increments, so any
        // sequence length loops cleanly, and pauses and resets with the transport.
        if(~erroneusSequencerInSynth != false, {
            seqActive = seqOn.clip(0, 1) * sampleOn;
            seqBeatNow = A2K.kr(clockSignals[4]);
            seqDelta = (seqBeatNow - Delay1.kr(seqBeatNow)).wrap(-32, 32) * (1 - clockReset);
            // Resync on transport reset, on enable or length change, and at synth start,
            // landing on the grid position the shared clock has already reached.
            seqResync = (clockReset + Impulse.kr(0)
                + Changed.kr(seqOn) + Changed.kr(seqBeats)).clip(0, 1);
            seqPos = Phasor.kr(
                seqResync, seqDelta, 0, seqBeats.max(0.0625),
                seqBeatNow % seqBeats.max(0.0625)
            );
            seqIdx = IndexInBetween.kr(seqTimeBuf, seqPos).floor;
            // A pushed edit swaps the tables (and maybe the length) mid-play. That
            // moves the row index and position without any hit time being reached,
            // so it must not start a hit: new steps sound when the sequence gets there.
            seqTableEdit = (Changed.kr(seqTimeBuf) + Changed.kr(seqBeats)).clip(0, 1);
            // A new hit starts when the row changes, the sequence wraps, or the
            // transport resyncs (reset, enable, synth start).
            seqTrig = (
                ((((seqIdx - Delay1.kr(seqIdx)).abs > 0.5)
                    + ((seqPos - Delay1.kr(seqPos)) < 0)) * (1 - seqTableEdit))
                + clockReset + Impulse.kr(0) + Changed.kr(seqOn)
            ).clip(0, 1);
            // A hit latches its row, so a table swap never changes the sounding hit.
            seqRow = 7.collect({ |k| Latch.kr(BufRd.kr(1, seqParamBuf, (seqIdx * 8) + k, 0, 1), seqTrig) });
            seqRatio = seqRow[4].max(0.01);
            seqElapsed = Sweep.ar(seqTrig, clockSignals[3]);
            seqSecsPerBeat = 60 / bpm.clip(30, 300);
            seqRegionSecs = ((seqRow[1] - seqRow[0]).max(0) * BufDur.kr(activeBuf)) / seqRatio;
            // Without a tail the hit stops at its region end or its slot end,
            // whichever is first; a tail plays on past the region end instead.
            seqGateSecs = Select.kr(seqRow[2] > 0, [
                min(seqRegionSecs, seqRow[5] * seqSecsPerBeat),
                seqRegionSecs + (seqRow[2] * seqSecsPerBeat)
            ]);
            seqRawFrame = (seqRow[0] * sampleFrames)
                + (seqElapsed * SampleRate.ir * BufRateScale.kr(activeBuf) * seqRatio);
            seqGate = (seqElapsed < seqGateSecs) * (seqRow[6] > 0.5) * (seqRawFrame < (sampleFrames - 1));
            seqEnv = Lag.ar(seqGate, 0.002) * seqRow[3];
            seqFrame = seqRawFrame.clip(0, sampleFrames - 1);
            seqGrainRatio = Select.kr(seqActive, [1, seqRatio]);
            // Envelopes on the Sequence trigger fire with each played step, not rests.
            envSeqTrig = seqTrig * seqActive * (seqRow[6] > 0.5);
            readFrame = Select.ar(seqActive, [readFrame, seqFrame]);
            playbackGate = Select.ar(seqActive, [playbackGate, seqEnv * clockSignals[3]]);
        }, {
            seqActive = 0;
            seqPos = DC.kr(0);
            seqEnv = DC.ar(1);
            seqFrame = DC.ar(0);
            seqGrainRatio = 1;
            envSeqTrig = 0;
        });
        // Four modulators per track. Default Hz mode stays unchanged.
        // Sync divisions are cycles per bar: 1=whole, 4=quarter, 16=sixteenth.
        // Grid-derived phase locks periodic waves; random/envelope shapes
        // receive grid-derived triggers. No separate per-track tempo oscillator.
        waveSignal = { |hz, shape, syncDivision|
            var rate, freeEnvelope, freeWave, syncPhase, syncTrigger;
            var stepRandom, syncEnvelope, syncWave;
            rate = hz.clip(0.03, 20);
            freeEnvelope = Decay2.kr(
                Impulse.kr(rate), 0.008, (0.40 / rate).clip(0.015, 2.0)
            ).clip(0, 1);
            freeWave = Select.kr(shape.clip(0, 4), [
                SinOsc.kr(rate), LFTri.kr(rate),
                LFNoise0.kr(rate), LFNoise1.kr(rate),
                freeEnvelope
            ]);
            syncPhase = A2K.kr((barPhase * syncDivision.clip(1, 16)).frac);
            syncTrigger = (
                ((HPZ1.kr(syncPhase) < (-0.1)) + clockReset).clip(0, 1)
                * clockGate
            );
            stepRandom = TRand.kr(-1, 1, syncTrigger);
            syncEnvelope = Decay2.kr(syncTrigger, 0.008, 0.15).clip(0, 1);
            syncWave = Select.kr(shape.clip(0, 4), [
                (syncPhase * 6.283185307179586).sin,
                1 - ((syncPhase * 4) - 2).abs,
                stepRandom,
                Lag.kr(stepRandom, 0.12),
                syncEnvelope
            ]);
            Select.kr(syncDivision > 0, [freeWave, syncWave])
        };

        m1 = waveSignal.value(mod1Rate, mod1Wave, mod1SyncDivision) * mod1Depth.clip(0, 1);
        m2 = waveSignal.value(mod2Rate, mod2Wave, mod2SyncDivision) * mod2Depth.clip(0, 1);
        m3 = waveSignal.value(mod3Rate, mod3Wave, mod3SyncDivision) * mod3Depth.clip(0, 1);
        m4 = waveSignal.value(mod4Rate, mod4Wave, mod4SyncDivision) * mod4Depth.clip(0, 1);

        // Four ADSR envelopes (see ~erroneusEnvParamFields). Clock triggers
        // come from the shared 64-beat phase, so they line up across tracks,
        // stop while paused and land on the downbeat after a reset; every
        // supported interval divides 64 beats. Synced times are beats,
        // scaled to seconds at the current tempo.
        envSignal = { |trigger, division, hz, sync, attack, decay, sustain, release, gateLen|
            var clockIndex, trig, scale, gate;
            clockIndex = (A2K.kr(clockSignals[4]) * division.clip(0.25, 16) / 4).floor;
            trig = Select.kr(trigger.clip(0, 2).round, [
                (Changed.kr(clockIndex) + clockReset).clip(0, 1) * clockGate,
                Impulse.kr(hz.clip(0.03, 20)),
                envSeqTrig
            ]);
            scale = Select.kr(sync > 0.5, [1, 60 / bpm.clip(30, 300)]);
            // The gate is held for gateLen after each trigger. It drops for the
            // trigger's own block so a trigger arriving while the gate is still
            // held restarts the attack (from the current level, no click).
            gate = (Sweep.kr(trig) < (gateLen.clip(0.001, 16) * scale))
                * (PulseCount.kr(trig) > 0) * (1 - trig);
            EnvGen.kr(
                Env.adsr(attack.clip(0.001, 16), decay.clip(0.001, 16), sustain.clip(0, 1), release.clip(0.001, 16)),
                gate, timeScale: scale
            )
        };
        envs = [
            [env1Target, env1Depth, env1Trigger, env1Division, env1Rate, env1Sync, env1Attack, env1Decay, env1Sustain, env1Release, env1Gate],
            [env2Target, env2Depth, env2Trigger, env2Division, env2Rate, env2Sync, env2Attack, env2Decay, env2Sustain, env2Release, env2Gate],
            [env3Target, env3Depth, env3Trigger, env3Division, env3Rate, env3Sync, env3Attack, env3Decay, env3Sustain, env3Release, env3Gate],
            [env4Target, env4Depth, env4Trigger, env4Division, env4Rate, env4Sync, env4Attack, env4Decay, env4Sustain, env4Release, env4Gate]
        ].collect({ |e|
            [e[0], envSignal.value(*e[2..]) * e[1].clip(-1, 1)]
        });

        // Each modulator and envelope routes to exactly one destination;
        // several may share a destination, and sums are bounded.
        // A target of zero disables routing. Modulator depth defaults to zero.
        modFor = { |destination|
            (
                (m1 * ((mod1Target - destination).abs < 0.5))
                + (m2 * ((mod2Target - destination).abs < 0.5))
                + (m3 * ((mod3Target - destination).abs < 0.5))
                + (m4 * ((mod4Target - destination).abs < 0.5))
                + envs.sum({ |e| e[1] * ((e[0] - destination).abs < 0.5) })
            ).clip(-1, 1)
        };

        // Target IDs match the GUI. Audio-safe domains are retained.
        // Frequencies/time/rate use multiplicative octave scaling.
        // modAmount: the destination's summed modulation (-1..1) times its
        // per-track full-depth range (\modRange<id>, see ~erroneusModDestinations).
        modAmount = { |destination|
            var d = ~erroneusModDestinations[destination - 1];
            modFor.value(destination)
                * ~erroneusModRangeName.value(destination).kr(d[\range]).clip(d[\lo], d[\hi])
        };
        effectivePosition = (position + modAmount.value(1)).wrap(0, 1);
        effectiveDensity = (density + modAmount.value(2)).clip(0, 40);
        effectiveDuration = (grainDur * (2 ** modAmount.value(3))).clip(0.018, 1.3);
        effectivePitch = (pitch * (2 ** modAmount.value(4))).clip(-4, 4);
        effectiveScan = (scanHz + modAmount.value(5)).clip(-0.25, 0.25);
        effectiveSpray = (spray + modAmount.value(6)).clip(0, 0.35);
        effectiveGrainMix = (grainMix + modAmount.value(7)).clip(0, 1);
        effectiveRingMix = (ringMix + modAmount.value(8)).clip(0, 1);
        effectiveRoot = (root * (2 ** modAmount.value(9))).clip(40, 12000);
        effectiveRingTime = (ringTime * (2 ** modAmount.value(10))).clip(0.02, 0.8);
        effectiveDrive = (drive + modAmount.value(11)).clip(0, 1);
        effectiveSpace = (space + modAmount.value(12)).clip(0, 1);
        // Grain sync moves the synced grid by up to four doublings or halvings
        // (1 <-> 16 grains per beat) in whole steps. Free grains (division 0)
        // stay free: modulation cannot switch the grain clock on or off.
        grainSyncDivision = 2 ** (clockDivision.clip(1, 16).log2
            + modAmount.value(~erroneusModTargetGrainSync).round).clip(0, 4);
        // Destinations applied in insert synths, which run after this synth in
        // the same block. The engine always passes its own bus here.
        Out.kr(insertModBus, [modAmount.value(~erroneusModTargetFilterCutoff)]);

        // Stereo direct playback is not a doubled first channel.
        // Both buffers share one frame cursor and the original rate correction.
        sampleDirect = [
            BufRd.ar(1, activeBuf, readFrame, 1, 4),
            BufRd.ar(1, activeRightBuf, readFrame, 1, 4)
        ] * Lag.ar(playbackGate, 0.003);
        material = sampleDirect;

        // Scan and drift offset the absolute buffer position.
        phase = Phasor.kr(0, effectiveScan / ControlRate.ir, 0, 1);
        drift = LFNoise1.kr(0.2 + (evolve * 2)).range(effectiveSpray.neg, effectiveSpray);
        // With onset snap on, the drifted position lands on the nearest onset.
        // onsetBuf holds onsetCount ascending fractions, padded above 1.
        driftPos = (effectivePosition + drift).wrap(0, 1);
        onsetIdx = IndexInBetween.kr(onsetBuf, driftPos).clip(0, (onsetCount - 1).max(0));
        onsetLo = onsetIdx.floor;
        onsetHi = (onsetLo + 1).min((onsetCount - 1).max(0));
        onsetLoPos = BufRd.kr(1, onsetBuf, onsetLo, 0, 1);
        onsetHiPos = BufRd.kr(1, onsetBuf, onsetHi, 0, 1);
        snappedPos = Select.kr((onsetHiPos - driftPos).abs < (driftPos - onsetLoPos).abs, [onsetLoPos, onsetHiPos]);
        driftPos = Select.kr((driftSnap > 0.5) * (onsetCount > 0.5), [driftPos, snappedPos.max(0.002)]);
        readPos = (phase + driftPos).wrap(0.002, 0.998);
        // A sequence hit scans the file from its region start, at its own rate.
        readPos = Select.kr(seqActive, [
            readPos,
            ((A2K.kr(seqFrame) / sampleFrames) + drift).clip(0.002, 0.998)
        ]);

        // Shared phase from the clock Synth preceding every track in the
        // same node group. Audio-rate grid triggers align across all tracks.
        // Division = 0 keeps the original probabilistic free-running grains.
        // The grid counts sixteenth-beat ticks of the 64-beat phase and fires
        // on the ticks the current division lands on. Divisions are nested
        // powers of two, so a change (by hand or by modulation) moves to the
        // new grid at the next tick without an extra or a lost trigger.
        gridTick = (clockSignals[4] * 16).floor;
        gridTrigger = (
            ((Changed.ar(gridTick) * ((gridTick % (16 / grainSyncDivision)) < 0.5)) + clockSignals[2]).clip(0, 1)
            * clockSignals[3]
        );
        freeGrainTrigger = Dust.kr(
            effectiveDensity *
            (1 + (LFNoise1.kr(0.4) * evolve)).clip(0.1, 1.9)
        );
        grainTrigger = Select.ar(
            (clockDivision > 0),
            [K2A.ar(freeGrainTrigger), gridTrigger]
        );
        // GrainBuf reads mono sources; sample L and R use two synchronized
        // mono readers. Unloaded tracks trigger nothing.
        sampleGrains = [
            GrainBuf.ar(1, grainTrigger * sampleOn, effectiveDuration, activeBuf,
                effectivePitch * seqGrainRatio * BufRateScale.kr(activeBuf),
                readPos, 2, 0, -1, 32),
            GrainBuf.ar(1, grainTrigger * sampleOn, effectiveDuration, activeRightBuf,
                effectivePitch * seqGrainRatio * BufRateScale.kr(activeRightBuf),
                readPos, 2, 0, -1, 32)
        ];
        granular = sampleGrains * 0.65
            * Select.ar(seqActive, [DC.ar(1), seqEnv * clockSignals[3]]);
        sound = XFade2.ar(
            material, granular, effectiveGrainMix.linlin(0, 1, -1, 1)
        );

        // Report where the file is being read, only while a waveform view is open:
        // direct playhead frame and granular read frame, with the sample-mode flag.
        SendReply.kr(Impulse.kr(30) * playheadEnabled * sampleOn, '/erroneus/playhead',
            [A2K.kr(readFrame), readPos * sampleFrames, samplePlayback.clip(0, 4), grainMix, A2K.kr(playbackGate),
                seqPos, seqActive], voice);

        // Eight prototype resonator modes per channel.
        ring = Mix.fill(8, { |i|
            Ringz.ar(
                sound * 0.07, (effectiveRoot * (1.31 ** i)).clip(40, 12000),
                effectiveRingTime
            )
        });
        colored = XFade2.ar(
            sound, ring.tanh, effectiveRingMix.linlin(0, 1, -1, 1)
        );
        colored = (colored * (1 + (effectiveDrive * 10))).tanh;
        colored = LeakDC.ar(colored);

        outputSignal = FreeVerb2.ar(
            colored[0], colored[1], effectiveSpace, 0.72, 0.4
        );
        // Pre-fader, to the track bus: EQ insert and output strip follow.
        Out.ar(out, outputSignal);
    };
    SynthDef(\erroneusTrack, graph, ~erroneusControlLags.value(graph))
};

// A GUI may install ~erroneusSampleRefresh. Refresh only on AppClock.
~erroneusSampleNotify = {
    if(~erroneusSampleRefresh.notNil, {
        { ~erroneusSampleRefresh.value; }.defer;
    });
};

~erroneusSampleValidTrack = { |track|
    ~erroneusTracks.notNil and: {
        track.isInteger and: { (track >= 0) and: { track < 4 } }
    }
};

// OSC ordering matters: release buffers only after their last Synth reader
// has received the replacement ID. Account for in-flight and retiring buffers
// in the configurable in-memory sample budget, not just active files.
~erroneusSampleMemoryBudgetMiB = ~erroneusSampleMemoryBudgetMiB ? 768;
~erroneusSampleMaxFrames = 16777216; // BufRd's 24-bit frame-addressing limit
~erroneusSampleReservedBytes = ~erroneusSampleReservedBytes ? 0;

// Seconds to wait for the server to finish reading one channel of a sample.
~erroneusSampleReadTimeout = ~erroneusSampleReadTimeout ? 60;

// Server replies travel over UDP. While sclang is busy (normalize scans,
// waveform analysis) meter and playhead replies fill its receive queue, and
// the kernel drops what does not fit, including a one-off /synced or /b_info.
// A wait that hangs on one reply would then never end, so these helpers ask
// again until they are answered.

// Like Server.sync, but resends /sync every second until it is answered.
// After maxWait seconds it gives up and returns false: the earlier commands
// have run by then. Call it inside a Routine.
~erroneusSync = { |server, maxWait = 10|
    var id, answered = false, responder, start, sent;
    server = server ? Server.default;
    id = UniqueID.next;
    responder = OSCFunc({ answered = true; }, '/synced', server.addr, argTemplate: [id]);
    start = Main.elapsedTime;
    while({ answered.not and: { (Main.elapsedTime - start) < maxWait } }, {
        server.sendMsg(\sync, id);
        sent = Main.elapsedTime;
        while({ answered.not and: { (Main.elapsedTime - sent) < 1 } }, { 0.02.wait; });
    });
    responder.free;
    answered
};

// Read one channel of a file into a new Buffer. done receives the buffer once
// the server holds the whole read, or nil if the read is not in after
// ~erroneusSampleReadTimeout seconds or the engine restarted (the buffer is
// then freed). The buffer is queried again every second, so a lost completion
// reply only delays done.
~erroneusSampleReadChannel = { |path, frames, channel, session, done|
    var buffer, finished = false, check, start;
    // A query answered before the read is installed reports 0 frames.
    check = { |buf|
        if(finished.not and: { buf.numFrames == frames }, {
            finished = true;
            done.value(buf);
        });
    };
    buffer = Buffer.readChannel(s, path, numFrames: frames, channels: [channel], action: check);
    start = Main.elapsedTime;
    Routine({
        1.wait;
        while({ finished.not }, {
            if((session != ~erroneusSampleSession)
                or: { (Main.elapsedTime - start) > ~erroneusSampleReadTimeout }, {
                finished = true;
                if(session == ~erroneusSampleSession, {
                    ("Sample read did not finish in " ++ ~erroneusSampleReadTimeout
                        ++ " s: " ++ path).warn;
                });
                if(buffer.bufnum.notNil, { buffer.free; });
                done.value(nil);
            }, {
                buffer.doOnInfo = check;
                s.sendMsg(\b_query, buffer.bufnum);
                1.wait;
            });
        });
    }).play(SystemClock);
};

// Deferred releases still waiting for the server; a project load waits for
// them so retired buffers leave the memory budget first. With no left buffer
// only the reserved bytes are released.
~erroneusSampleFreesPending = 0;
~erroneusSampleFreeLater = { |left, right, bytes = 0, session|
    if(left.isNil, {
        if(session == ~erroneusSampleSession, {
            ~erroneusSampleReservedBytes = (~erroneusSampleReservedBytes - bytes).max(0);
        });
    }, {
        ~erroneusSampleFreesPending = ~erroneusSampleFreesPending + 1;
        Routine({
            ~erroneusSync.value(left.server);
            left.free;
            if(right.notNil, { right.free; });
            if(session == ~erroneusSampleSession, {
                ~erroneusSampleReservedBytes =
                    (~erroneusSampleReservedBytes - bytes).max(0);
            });
            ~erroneusSampleFreesPending = (~erroneusSampleFreesPending - 1).max(0);
        }).play(SystemClock);
    });
};

~erroneusSampleLoadCurrent = { |track, generation, session|
    (~erroneusSampleSession == session) and: {
        ~erroneusSampleGeneration.notNil and: {
            ~erroneusSampleGeneration[track] == generation
        }
    } and: { ~erroneusSampleValidTrack.value(track) }
};

~erroneusUnloadSample = { |track|
    var old, oldRight, oldBytes;
    if(~erroneusSampleValidTrack.value(track), {
        ~erroneusSampleGeneration[track] = ~erroneusSampleGeneration[track] + 1;
        old = ~erroneusSampleBuffers[track];
        oldRight = ~erroneusSampleRightBuffers[track];
        oldBytes = ~erroneusSampleBytes[track];
        ~erroneusSampleBuffers[track] = nil;
        ~erroneusSampleRightBuffers[track] = nil;
        ~erroneusSampleBytes[track] = 0;
        ~erroneusSamplePaths[track] = nil;
        ~erroneusSampleNormalized[track] = true;
        ~erroneusSampleStatus[track] = "No sample loaded";
        // Restore valid buffer IDs before any asynchronous release.
        ~erroneusTracks[track].set(
            \loaded, 0, \regionCount, 0, \regionCount1, 0, \onsetCount, 0,
            \sampleBuf, ~erroneusIdleBuffers[track].bufnum,
            \sampleRightBuf, ~erroneusIdleBuffers[track].bufnum
        );
        ~erroneusSampleNotify.value;
        ~erroneusSampleFreeLater.value(
            old, oldRight, oldBytes, ~erroneusSampleSession
        );
    });
};

// Both channels must finish reading before a new stereo source becomes
// visible to the Synth. A stale request releases both newly read buffers.
~erroneusSampleCommit = {
    |track, path, generation, session, left, right, bytes, peaks, action|
    var old, oldRight, oldBytes, joint;
    if(~erroneusSampleLoadCurrent.value(track, generation, session), {
        ~erroneusSampleNormalized[track] = peaks.notNil;
        // Normalize the loaded audio. One joint gain keeps stereo balance:
        // each channel is scaled so the louder one peaks at 1.0. The server
        // runs b_gen in order, so it lands before the synth switches buffers.
        if(peaks.notNil, {
            joint = peaks.maxItem;
            if(joint > 1e-4, {
                if(peaks[0] > 0, { left.normalize(peaks[0] / joint); });
                if(right.notNil and: { peaks[1] > 0 }, { right.normalize(peaks[1] / joint); });
            });
        });
        old = ~erroneusSampleBuffers[track];
        oldRight = ~erroneusSampleRightBuffers[track];
        oldBytes = ~erroneusSampleBytes[track];
        ~erroneusSampleBuffers[track] = left;
        ~erroneusSampleRightBuffers[track] = right;
        ~erroneusSampleBytes[track] = bytes;
        ~erroneusSamplePaths[track] = path;
        ~erroneusSampleStatus[track] = "Sample: "
            ++ PathName.new(path).fileName
            ++ " (" ++ left.duration.round(0.1).asString
            ++ " sec, " ++ (if(right.notNil, { "stereo" }, { "mono" })) ++ ")";
        ~erroneusTracks[track].set(
            \sampleBuf, left.bufnum,
            \sampleRightBuf, (right ? left).bufnum,
            \loaded, 1,
            // Old regions describe the previous file; the selection is cleared
            // when the new file's analysis replaces the old one.
            \regionCount, 0, \regionCount1, 0,
            \onsetCount, 0
        );
        ~erroneusSampleNotify.value;
        ~erroneusSampleFreeLater.value(old, oldRight, oldBytes, session);
        action.value(true);
    }, {
        ~erroneusSampleFreeLater.value(left, right, bytes, session);
        action.value(false);
    });
};

// Load the *whole* file or reject it explicitly. Never silently truncate.
// Reserve memory before requesting asynchronous reads, including overlap
// with other pending/retiring buffers. Mono uses one buffer, stereo uses two.
// The optional action is called once with true when this file is installed,
// or false when it is rejected or superseded by a later load.
~erroneusLoadSample = { |track, path, normalize = true, action|
    var soundFile, frames, channels, bytes, maxBytes, generation, session, filePath, peaks, failed;
    if(~erroneusSampleValidTrack.value(track).not, {
        "Start Erroneus before loading samples; track must be 0-3.".warn;
        action.value(false);
    }, {
        filePath = path.asString;
        soundFile = SoundFile.new;
        if(soundFile.openRead(filePath).not, {
            ("Cannot open audio file: " ++ filePath).warn;
            action.value(false);
        }, {
            frames = soundFile.numFrames;
            channels = soundFile.numChannels.min(2);
            // Per-channel peak (first two channels) for load-time normalization.
            if(normalize, {
                var total = soundFile.numChannels, chunk = 65536, left = frames, data;
                peaks = Array.fill(channels, 0);
                while({ left > 0 }, {
                    var n = left.min(chunk);
                    data = FloatArray.newClear(n * total);
                    soundFile.readData(data);
                    data = data.unlace(total);
                    channels.do({ |c| peaks[c] = peaks[c].max(data[c].abs.maxItem); });
                    left = left - n;
                });
            });
            soundFile.close;
            bytes = frames * channels * 4;
            maxBytes = (~erroneusSampleMemoryBudgetMiB * 1024 * 1024).floor;
            if((frames < 2) or: { channels < 1 }, {
                ("Sample is empty or invalid: " ++ filePath).warn;
                action.value(false);
            }, {
                if(frames > ~erroneusSampleMaxFrames, {
                    ("Sample exceeds BufRd's "
                        ++ ~erroneusSampleMaxFrames.asString
                        ++ "-frame addressing limit; file was not truncated: "
                        ++ filePath).warn;
                    action.value(false);
                }, {
                    if((~erroneusSampleReservedBytes + bytes) > maxBytes, {
                        ("Sample exceeds the " ++ ~erroneusSampleMemoryBudgetMiB
                            ++ " MiB session budget (including pending loads): "
                            ++ filePath).warn;
                        action.value(false);
                    }, {
                        ~erroneusSampleReservedBytes =
                            ~erroneusSampleReservedBytes + bytes;
                        generation = ~erroneusSampleGeneration[track] + 1;
                        ~erroneusSampleGeneration[track] = generation;
                        session = ~erroneusSampleSession;
                        ~erroneusSampleStatus[track] = "Loading: "
                            ++ PathName.new(filePath).fileName;
                        ~erroneusSampleNotify.value;
                        // A read that never finished leaves the current sample
                        // playing; put its status back.
                        failed = { |left|
                            ~erroneusSampleFreeLater.value(left, nil, bytes, session);
                            if(~erroneusSampleLoadCurrent.value(track, generation, session), {
                                ~erroneusSampleStatus[track] = if(~erroneusSamplePaths[track].isNil, {
                                    "No sample loaded"
                                }, {
                                    "Sample: " ++ PathName.new(~erroneusSamplePaths[track]).fileName
                                });
                                ~erroneusSampleNotify.value;
                            });
                            action.value(false);
                        };
                        ~erroneusSampleReadChannel.value(filePath, frames, 0, session, { |left|
                            case
                            { left.isNil } { failed.value(nil); }
                            { channels == 2 } {
                                if(~erroneusSampleLoadCurrent.value(track, generation, session), {
                                    ~erroneusSampleReadChannel.value(filePath, frames, 1, session, { |right|
                                        if(right.isNil, { failed.value(left); }, {
                                            ~erroneusSampleCommit.value(
                                                track, filePath, generation,
                                                session, left, right, bytes, peaks, action
                                            );
                                        });
                                    });
                                }, {
                                    ~erroneusSampleFreeLater.value(left, nil, bytes, session);
                                    action.value(false);
                                });
                            }
                            {
                                ~erroneusSampleCommit.value(
                                    track, filePath, generation,
                                    session, left, nil, bytes, peaks, action
                                );
                            };
                        });
                    });
                });
            });
        });
    });
};

// One bundled command switches every loaded sample to native-rate stem mode
// and resets the server clock. All four running stem cursors see that downbeat
// in the same DSP block. Unloaded tracks are left unchanged.
~erroneusLaunchStems = {
    var count = 0;
    if(~erroneusTracks.notNil and: { ~erroneusClock.notNil }, {
        s.makeBundle(nil, {
            4.do({ |i|
                var left, right;
                left = ~erroneusSampleBuffers[i];
                right = ~erroneusSampleRightBuffers[i];
                if(left.notNil, {
                    ~erroneusTracks[i].set(
                        \sampleBuf, left.bufnum,
                        \sampleRightBuf, (right ? left).bufnum,
                        \loaded, 1, \samplePlayback, 3
                    );
                    ~erroneusPlaybackModes[i] = 3;
                    count = count + 1;
                });
            });
            if(count > 0, { ~erroneusClock.set(\t_reset, 1); });
        });
        ~erroneusSampleNotify.value;
        if(count == 0, { "Load stems before launching.".warn; });
    });
};

// A new engine session starts from defaults without announcing each value,
// so open windows redraw from the store once the new tracks exist.
~erroneusResetPanelState = {
    if(~erroneusSeqResetSession.notNil, { ~erroneusSeqResetSession.value; });
    {
        if(~erroneusMainWindow.notNil, {
            ~erroneusMainRefresh.value;
            ~erroneusMainRefreshTransport.value;
        });
        if(~erroneusModWindow.notNil, {
            ~erroneusModRefresh.value;
            ~erroneusModRefreshTransport.value;
        });
        if(~erroneusSeqGuiWindow.notNil and: { ~erroneusSeqGuiRefresh.notNil }, { ~erroneusSeqGuiRefresh.value; });
    }.defer;
};

~erroneusStop = {
    // Keep unsaved changes before the state goes away (erroneus-project.scd).
    if(~erroneusAutosaveNow.notNil, { ~erroneusAutosaveNow.value; });
    ~erroneusPlayheadValues = Array.fill(4, { nil });
    // Redraw so waveform and sequencer views drop their last playhead.
    if(~erroneusSampleNotify.notNil, { ~erroneusSampleNotify.value; });
    if(~erroneusSeqGuiStrip.notNil, { { ~erroneusSeqGuiStrip.refresh; }.defer; });
    // Release synth readers before freeing the sample or idle buffers.
    if(~erroneusGroup.notNil, {
        ~erroneusGroup.free;
        ~erroneusGroup = nil;
    });
    ~erroneusClock = nil;
    ~erroneusTrackOuts = nil;
    ~erroneusInsertKinds.do({ |kind| ~erroneusInsertSynths[kind] = Array.fill(4, nil) });
    if(~erroneusTrackBuses.notNil, {
        ~erroneusTrackBuses.do(_.free);
        ~erroneusTrackBuses = nil;
    });
    if(~erroneusInsertModBuses.notNil, {
        ~erroneusInsertModBuses.do(_.free);
        ~erroneusInsertModBuses = nil;
    });
    ~erroneusMetronome = nil;
    ~erroneusMaster = nil;
    if(~erroneusMixBus.notNil, {
        ~erroneusMixBus.free;
        ~erroneusMixBus = nil;
    });
    if(~erroneusRegionBuffers.notNil, {
        ~erroneusRegionBuffers.flatten.do(_.free);
        ~erroneusRegionBuffers = nil;
    });
    if(~erroneusRegionCumBuffers.notNil, {
        ~erroneusRegionCumBuffers.flatten.do(_.free);
        ~erroneusRegionCumBuffers = nil;
    });
    if(~erroneusOnsetBuffers.notNil, {
        ~erroneusOnsetBuffers.do(_.free);
        ~erroneusOnsetBuffers = nil;
    });
    ~erroneusRegionCounts = nil;
    ~erroneusDirectRates = nil;
    ~erroneusEdgeFades = nil;
    if(~erroneusSeqIdleBuffers.notNil, {
        ~erroneusSeqIdleBuffers.do({ |pair| pair.do(_.free); });
        ~erroneusSeqIdleBuffers = nil;
    });
    if(~erroneusClockPhaseBus.notNil, {
        ~erroneusClockPhaseBus.free;
        ~erroneusClockPhaseBus = nil;
    });
    // Invalidate any outstanding asynchronous file-read completions.
    ~erroneusSampleSession = (~erroneusSampleSession ? 0) + 1;
    if(~erroneusSampleBuffers.notNil, {
        ~erroneusSampleBuffers.do({ |buffer|
            if(buffer.notNil, { buffer.free; });
        });
    });
    if(~erroneusSampleRightBuffers.notNil, {
        ~erroneusSampleRightBuffers.do({ |buffer|
            if(buffer.notNil, { buffer.free; });
        });
    });
    ~erroneusSampleReservedBytes = 0;
    ~erroneusSampleBuffers = nil;
    ~erroneusSampleRightBuffers = nil;
    ~erroneusSampleBytes = nil;
    ~erroneusSamplePaths = nil;
    ~erroneusSampleNormalized = nil;
    ~erroneusPlaybackModes = nil;
    ~erroneusTrackDivisions = nil;
    ~erroneusPlaybackBeats = nil;
    ~erroneusSampleGeneration = nil;
    ~erroneusSampleStatus = nil;
    if(~erroneusIdleBuffers.notNil, {
        ~erroneusIdleBuffers.do({ |b| b.free; });
        ~erroneusIdleBuffers = nil;
    });
    ~erroneusTracks = nil;
    ~erroneusMeterValues = Array.fill(5, { [0, 0] });
    { 5.do({ |index| ~erroneusPublishMeter.value(index, [0, 0]); }); }.defer;
    "Erroneus stopped".postln;
};

~erroneusStart = {
    s = Server.default;
    s.options.sampleRate = 48000;
    s.options.hardwareBufferSize = 256;
    s.options.memSize = 131072;
    s.options.numOutputBusChannels = 2;
    s.options.numInputBusChannels = 0;

    s.waitForBoot({
        ~erroneusMakeClockDef.value.add;
        ~erroneusMakeMetronomeDef.value.add;
        ~erroneusMakeTrackDef.value.add;
        ~erroneusMakeTrackOutDef.value.add;
        ~erroneusInsertSlots.do({ |slot| slot[\modules].do({ |m| m[\makeDef] !? { |make| make.value.add } }) });
        ~erroneusMakeMasterDef.value.add;
        Routine({
            s.sync;

            // Cleanup invalidates pending sample-read callbacks from the old
            // instrument before allocating a new set of idle buffers.
            ~erroneusStop.value;
            s.sync;

            // Silent placeholders so an unloaded track always reads a valid buffer.
            ~erroneusIdleBuffers = Array.fill(4, { Buffer.alloc(s, 64, 1) });
            // Idle sequencer tables. The synth reads seqTimeBuf/seqParamBuf even
            // while seqOn = 0, and pointing them at live audio (a
            // large buffer) made every track roughly 9x more expensive. Zeroed tables
            // are cheap; ~erroneusSeqPush swaps in real ones per track.
            ~erroneusSeqIdleBuffers = Array.fill(4, {
                [Buffer.alloc(s, 1024, 1), Buffer.alloc(s, 1024 * 8, 1)]
            });
            // Two banks of region tables per track.
            ~erroneusRegionBuffers = Array.fill(4, { Array.fill(2, { Buffer.alloc(s, ~erroneusRegionMax * 2, 1) }) });
            ~erroneusRegionCumBuffers = Array.fill(4, { Array.fill(2, { Buffer.alloc(s, ~erroneusRegionMax + 1, 1) }) });
            ~erroneusRegionResetBanks.value;
            ~erroneusPadTimings = Array.fill(4, 0);
            OSCdef(\erroneusRegionBank, { |msg|
                var track = msg[3].asInteger;
                if(track >= 0 and: { track < 4 }, { ~erroneusRegionActiveBank[track] = msg[4].asInteger });
            }, '/erroneusRegionBank', s.addr);
            ~erroneusOnsetBuffers = Array.fill(4, { Buffer.alloc(s, ~erroneusOnsetMax, 1) });
            s.sync;

            // A new session starts every track from its defaults.
            ~erroneusTrackParams = Array.fill(4, { |i| ~erroneusDefaultParams.value(i) });
            ~erroneusResetParamSends.value;
            ~erroneusInsertResetStates.value;
            ~erroneusMetronomeLevel = 0;
            ~erroneusTrackBuses = Array.fill(4, { Bus.audio(s, 2) });
            ~erroneusInsertModBuses = Array.fill(4, { Bus.control(s, 1) });
            ~erroneusClockPhaseBus = Bus.audio(s, 5);
            ~erroneusMixBus = Bus.audio(s, 2);
            ~erroneusGroup = Group.head(s);
            // Clock must execute before track In.ar readers in every block.
            ~erroneusClock = Synth.head(~erroneusGroup, \erroneusClock, [
                \phaseBus, ~erroneusClockPhaseBus.index,
                \bpm, ~erroneusBPM,
                \running, ~erroneusClockRunning
            ]);
            ~erroneusTracks = Array.fill(4, { |i|
                Synth.tail(~erroneusGroup, \erroneusTrack, [
                    \out, ~erroneusTrackBuses[i].index,
                    \insertModBus, ~erroneusInsertModBuses[i].index,
                    \clockPhaseBus, ~erroneusClockPhaseBus.index,
                    \sampleBuf, ~erroneusIdleBuffers[i].bufnum,
                    \sampleRightBuf, ~erroneusIdleBuffers[i].bufnum,
                    \voice, i,
                    \bpm, ~erroneusBPM,
                    \seqTimeBuf, ~erroneusSeqIdleBuffers[i][0].bufnum,
                    \seqParamBuf, ~erroneusSeqIdleBuffers[i][1].bufnum,
                    \regionBuf, ~erroneusRegionBuffers[i][0].bufnum,
                    \regionCumBuf, ~erroneusRegionCumBuffers[i][0].bufnum,
                    \regionBuf1, ~erroneusRegionBuffers[i][1].bufnum,
                    \regionCumBuf1, ~erroneusRegionCumBuffers[i][1].bufnum,
                    \onsetBuf, ~erroneusOnsetBuffers[i].bufnum
                ] ++ ~erroneusTrackParams[i].asKeyValuePairs)
            });
            // Strips after every track; each track's inserts go right after it.
            ~erroneusTrackOuts = Array.fill(4, { |i|
                Synth.tail(~erroneusGroup, \erroneusTrackOut, [
                    \in, ~erroneusTrackBuses[i].index,
                    \out, ~erroneusMixBus.index,
                    \voice, i,
                    \amp, ~erroneusTrackParams[i][\amp]
                ])
            });
            ~erroneusInsertKinds.do({ |kind| 4.do({ |i| ~erroneusInsertRestart.value(kind, i); }) });

            ~erroneusMetronome = Synth.tail(~erroneusGroup, \erroneusMetronome, [
                \phaseBus, ~erroneusClockPhaseBus.index,
                \out, ~erroneusMixBus.index
            ]);
            ~erroneusMaster = Synth.tail(~erroneusGroup, \erroneusMaster, [
                \mixBus, ~erroneusMixBus.index
            ]);
            ~erroneusSampleSession = (~erroneusSampleSession ? 0) + 1;
            ~erroneusSampleBuffers = Array.fill(4, { nil });
            ~erroneusSampleRightBuffers = Array.fill(4, { nil });
            ~erroneusSampleBytes = Array.fill(4, { 0 });
            ~erroneusSampleReservedBytes = 0;
            ~erroneusSamplePaths = Array.fill(4, { nil });
            ~erroneusSampleNormalized = Array.fill(4, { true });
            ~erroneusPlaybackModes = Array.fill(4, { 0 });
            ~erroneusTrackDivisions = Array.fill(4, { 0 });
            ~erroneusTrackMutes = Array.fill(4, 0);
            ~erroneusPlaybackBeats = Array.fill(4, { 4 });
            ~erroneusRegionCounts = Array.fill(4, { 0 });
            ~erroneusDirectRates = Array.fill(4, { 1 });
            ~erroneusEdgeFades = Array.fill(4, { [2, 2] });
            ~erroneusSampleGeneration = Array.fill(4, { 0 });
            ~erroneusSampleStatus = Array.fill(4, { "No sample loaded" });
            ~erroneusRefreshMetering.value;
            ~erroneusResetPanelState.value;
            ~erroneusSampleNotify.value;
            if(~erroneusAutosaveReset.notNil, { ~erroneusAutosaveReset.value; });

            // A new session starts with unknown controller positions.
            // ~erroneusMidiAutoConnect = false before loading skips the device.
            if(~erroneusMidiConnect.notNil and: { ~erroneusMidiAutoConnect != false }, {
                if(~erroneusMidiEndpoint.isNil, { ~erroneusMidiConnect.value }, { ~erroneusMidiReleaseAll.value });
            });
            "Erroneus v0.6 running: four tracks on one musical clock.".postln;
            "Tempo: ~erroneusSetTempo.value(120);".postln;
            "Sync track 1: ~erroneusSetTrackDivision.value(0, 4);".postln;
            "Sync mod 1: ~erroneusSetModSyncDivision.value(0, 0, 4);".postln;
            "Bar reset: ~erroneusResetClock.value;".postln;
            "Launch loaded stems together: ~erroneusLaunchStems.value;".postln;
            "Control: ~erroneusTracks[0].set(\\scanHz, 0.02);".postln;
            "Stop: ~erroneusStop.value;".postln;
        }).play(SystemClock);
    });
};

// The command layer: parameter registry, state access, notifications and the
// dispatcher every control surface goes through.
(thisProcess.nowExecutingPath !? { |p| p.dirname +/+ "erroneus-control.scd" }) !? { |path|
    if(File.exists(path), { thisProcess.interpreter.executeFile(path) }, {
        "erroneus-control.scd was not found beside erroneus-v0.scd; the command layer is unavailable.".warn;
    });
};
// The MIDI controller adapter (erroneus-midi.scd), on the command layer.
(thisProcess.nowExecutingPath !? { |p| p.dirname +/+ "erroneus-midi.scd" }) !? { |path|
    if(File.exists(path) and: { ~erroneusDispatch.notNil }, { thisProcess.interpreter.executeFile(path) }, {
        "erroneus-midi.scd was not found beside erroneus-v0.scd; MIDI control is unavailable.".warn;
    });
};

if(~erroneusCompileOnly != true, { ~erroneusStart.value; });
)

// After startup, evaluate individual lines:
// ~erroneusTracks[0].set(\scanHz, 0, \position, 0.22);
// ~erroneusTracks[0].set(\spray, 0.12, \density, 30, \grainDur, 0.09);
// ~erroneusTracks[1].set(\drive, 0.5, \ringMix, 0.8);
// ~erroneusTracks[2].set(\pitch, -1, \scanHz, -0.02, \space, 0.7);
// 4.do({ |i| ~erroneusSetParam.value(i, \amp, 0.07); });
// ~erroneusSetEqParam.value(0, \lmfGain, 4);  // track 1: +4 dB at the LMF frequency
// ~erroneusSetEqModule.value(0, \off);         // track 1: EQ slot empty
// ~erroneusSetFilterParam.value(0, \cutoff, 800); // track 1: filter cutoff at 800 Hz
// ~erroneusSetFilterModule.value(0, \ladder);   // track 1: ladder filter model
// Four independent modulators per track, depth = 0 until enabled.
// ~erroneusTracks[0].set(\mod1Wave, 0, \mod1Target, 1, \mod1Rate, 0.2, \mod1Depth, 0.5);
// ~erroneusSetTempo.value(128); // Global internal transport: 30-300 BPM.
// ~erroneusSetTrackDivision.value(0, 4); // Track 1: four grains per beat.
// ~erroneusSetTrackDivision.value(1, 2); // Track 2: two grains per beat.
// ~erroneusSetTrackDivision.value(0, 0); // Track 1: original free-running grains.
// ~erroneusSetClockRunning.value(0); // Pause the musical grid (not audio).
// ~erroneusSetClockRunning.value(1); // Resume at the held beat phase.
// ~erroneusResetClock.value; // Reset all synced tracks to bar 1, beat 1.
// ~erroneusSetModSyncDivision.value(0, 0, 4); // First mod: one cycle per beat.
// ~erroneusSetModSyncDivision.value(0, 0, 0); // First mod: return to Hz mode.
// ~erroneusStop.value;
