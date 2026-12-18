// Erroneus filter models for the per-track filter insert slot.
// erroneus-v0.scd loads this file from its own folder before the engine starts.
//
// Adding a model: call ~erroneusInsertRegister with \filter and an Event that
// follows the module contract described at the top of erroneus-eq.scd. Give
// sweepable controls (cutoff, resonance, drive, ...) a continuous `spec`
// rather than `steps`: continuous parameters are the future modulation
// destinations, and their ControlSpec maps a modulation amount onto them.
// Smooth each control inside the SynthDef (a short Lag) so knob moves, and
// modulation, do not zipper. Models must add no latency.
//
// Every model has a cutoffMod control, in octaves: the track's "Filter cutoff"
// modulation already scaled by its range (10 octaves by default, the whole
// 20 Hz-20 kHz range, so full depth opens or closes the filter from any
// setting), mapped to a control bus by the engine. It moves the model's
// frequency (cutoff, or the comb's tuning).

(
var hz = { |v|
    if(v >= 1000, { (v / 1000).round(if(v >= 10000, 0.1, 0.01)).asString ++ "k" }, { v.round.asInteger.asString })
};
var pct = { |v| (v * 100).round.asInteger.asString ++ "%" };
var signedPct = { |v| if(v > 0.004, "+", "") ++ pct.(v) };
var cutoff = { |default = 20000| (key: \cutoff, label: "Cutoff", spec: ControlSpec(20, 20000, \exp), default: default, format: hz) };
var amount = { |key, label, default = 0| (key: key, label: label, spec: ControlSpec(0, 1), default: default, format: pct) };
var inOut = (key: \on, label: "Filter", steps: [0, 1], default: 1, names: ["Filter out", "Filter in"]);
// Shared by every model: control smoothing, the Nyquist-safe ceiling and the
// 20 ms in/out crossfade.
var smooth = { |value, time = 0.02| Lag.kr(value, time) };
// Cutoff glides in octaves, not Hz: a jump from 20 Hz to 20 kHz then moves
// evenly in pitch instead of covering most of the range in the first block.
// Modulation is added in octaves after the glide, so it is not slowed down.
var glide = { |hz, mod = 0, time = 0.02|
    2 ** (Lag.kr(hz.clip(20, 20000).log2, time) + mod.clip(-10, 10)).clip(20.log2, 20000.log2)
};
var top = { SampleRate.ir * 0.45 };
var engage = { |bus, dry, wet, on| ReplaceOut.ar(bus, dry + ((wet - dry) * Lag.kr(on.clip(0, 1), 0.02))) };

// Two-pole (12 dB/oct) resonant multimode: lowpass, bandpass, highpass and
// notch from one state-variable filter (SVF, from sc3-plugins). A state-
// variable filter stays stable however fast its cutoff moves, which matters
// for fast knob moves now and modulation later: the direct-form biquads
// (BLowPass and friends) tried first spiked to many times the input level on
// fast sweeps, even with long smoothing. Mode changes crossfade over 20 ms.
if(\SVF.asClass.isNil, {
    "The Multimode 12 filter needs sc3-plugins (SVF); it is not available.".warn;
}, {
~erroneusInsertRegister.value(\filter, (
    id: \multimode,
    name: "Multimode 12",
    defName: \erroneusFilterMultimode,
    params: [
        cutoff.(),
        amount.(\res, "Res"),
        (key: \mode, label: "Mode", steps: [0, 1, 2, 3], default: 0, names: ["LP", "BP", "HP", "Notch"]),
        inOut
    ],
    bands: [
        (label: "Cutoff", keys: [\cutoff]),
        (label: "Res", keys: [\res]),
        (label: "Mode", keys: [\mode])
    ],
    switches: [\on],
    makeDef: {
        SynthDef(\erroneusFilterMultimode, { |bus = 0, on = 1, cutoff = 20000, res = 0, mode = 0, cutoffMod = 0|
            var dry, level, freq, wet, open;
            dry = In.ar(bus, 2);
            level = { |i| Lag.kr(mode.round(1) |==| i, 0.02) };
            freq = glide.(cutoff, cutoffMod);
            // SVF's own res is dull (Q 0.5) at 0 and flat near 0.02; Res 0
            // maps there, and Res 1 stops short of self-oscillation.
            wet = SVF.ar(dry, freq.min(top.()), 0.02 + (smooth.(res).clip(0, 1) * 0.95),
                level.(0), level.(1), level.(2), level.(3), 0);
            // The SVF dulls the top end a little even at 20 kHz, so over the
            // top octave (10-20 kHz) the lowpass fades to the dry signal:
            // fully open is exactly transparent.
            open = (freq.log2 - 10000.log2).clip(0, 1) * level.(0);
            engage.(bus, dry, wet + ((dry - wet) * open), on);
        })
    }
));
});

// Four-pole (24 dB/oct) transistor-ladder lowpass (MoogFF) with an input
// drive stage. Resonance goes up to the edge of self-oscillation; as on the
// hardware, the passband thins as resonance rises (partly made up here).
// Drive 0 is clean; higher drive pushes a tanh stage before the ladder.
~erroneusInsertRegister.value(\filter, (
    id: \ladder,
    name: "Ladder 24",
    defName: \erroneusFilterLadder,
    params: [
        cutoff.(),
        amount.(\res, "Res"),
        amount.(\drive, "Drive"),
        inOut
    ],
    bands: [
        (label: "Cutoff", keys: [\cutoff]),
        (label: "Res", keys: [\res]),
        (label: "Drive", keys: [\drive])
    ],
    switches: [\on],
    makeDef: {
        SynthDef(\erroneusFilterLadder, { |bus = 0, on = 1, cutoff = 20000, res = 0, drive = 0, cutoffMod = 0|
            var dry, k, amt, pre, driven, wet;
            dry = In.ar(bus, 2);
            k = smooth.(res).clip(0, 1) * 3.9;
            amt = smooth.(drive).clip(0, 1);
            pre = (amt * 24).dbamp;
            // Up to 24 dB into tanh, with partial make-up; exactly clean at 0.
            driven = dry + ((((dry * pre).tanh * pre.sqrt.reciprocal) - dry) * amt);
            wet = MoogFF.ar(driven, glide.(cutoff, cutoffMod).min(top.()), k) * (1 + (k * 0.5));
            engage.(bus, dry, wet, on);
        })
    }
));

// Tuned feedback comb: resonates at Freq and its harmonics. Negative feedback
// sounds an octave lower and keeps only odd harmonics. The wet level is
// scaled to keep broadband loudness steady as feedback rises; tones near the
// comb's pitch still ring loud, and the track limiter catches the peaks.
~erroneusInsertRegister.value(\filter, (
    id: \comb,
    name: "Comb",
    defName: \erroneusFilterComb,
    params: [
        (key: \freq, label: "Freq", spec: ControlSpec(20, 5000, \exp), default: 220, format: hz),
        (key: \feedback, label: "Fdbk", spec: ControlSpec(-0.98, 0.98), default: 0.7, format: signedPct),
        amount.(\mix, "Mix", 0.5),
        inOut
    ],
    bands: [
        (label: "Freq", keys: [\freq]),
        (label: "Fdbk", keys: [\feedback]),
        (label: "Mix", keys: [\mix])
    ],
    switches: [\on],
    makeDef: {
        SynthDef(\erroneusFilterComb, { |bus = 0, on = 1, freq = 220, feedback = 0.7, mix = 0.5, cutoffMod = 0|
            var dry, delay, g, decay, comb, wet;
            dry = In.ar(bus, 2);
            delay = (smooth.(freq, 0.05).clip(20, 5000) * (2 ** cutoffMod.clip(-10, 10)))
                .clip(20, 5000).reciprocal;
            g = smooth.(feedback).clip(-0.98, 0.98);
            // CombC takes a -60 dB decay time; a negative time gives negative feedback.
            decay = g.sign * delay * (0.001.log / g.abs.max(0.001).log);
            comb = CombC.ar(dry, 0.05, delay, decay) * (1 - g.squared).sqrt;
            wet = dry + ((comb - dry) * smooth.(mix).clip(0, 1));
            engage.(bus, dry, wet, on);
        })
    }
));
)
