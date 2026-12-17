// Erroneus EQ modules for the per-track EQ insert slot.
// erroneus-v0.scd loads this file from its own folder before the engine starts.
//
// Adding a module: call ~erroneusInsertRegister with \eq and an Event holding
//   id        Symbol stored in project files; never rename it once released.
//   name      Menu label.
//   defName   Its SynthDef name.
//   makeDef   Function returning the SynthDef. The synth reads the track's
//             stereo bus `bus`, processes it in place with ReplaceOut, and has
//             one control per parameter key. It must be silent-safe and add
//             no latency, so the four tracks stay aligned.
//   params    Array of parameter Events:
//               key, label, default, and either
//               steps (allowed values, ascending) for a stepped parameter, or
//               spec (a ControlSpec) for a continuous one;
//               names (optional, stepped only: one label per step, drawn as a button),
//               format (optional: value -> short readout string).
//   bands     Array of (label, keys) columns for the panel.
//   switches  Parameter keys drawn in the slot's header row (e.g. in/out).
// The engine snaps stepped values to the nearest step, clips continuous ones
// to their range, keeps each module's settings when switching modules, and
// saves them in the project. erroneus-filter.scd follows the same contract.

(
var hz = { |v| if(v >= 1000, { (v / 1000).asString.replace(".0", "") ++ "k" }, { v.asInteger.asString }) };
var db = { |v| if(v > 0, { "+" }, { "" }) ++ v.asString ++ " dB" };
// The 550B gain switch: 0 and +/- 2, 4, 6, 9, 12 dB.
var gainSteps = [-12, -9, -6, -4, -2, 0, 2, 4, 6, 9, 12];
var gain = { |key, label = "Gain"| (key: key, label: label, steps: gainSteps, default: 0, format: db) };
var freq = { |key, steps, default| (key: key, label: "Freq", steps: steps, default: default, format: hz) };
var shape = { |key| (key: key, label: "Shape", steps: [0, 1], default: 0, names: ["Peak", "Shelf"]) };

// Four stepped bands after the API 550B: seven switched frequencies per band,
// eleven gain steps, and a peak/shelf switch on the outer bands. Bandwidth is
// proportional to gain, as on the original: gentle settings are broad, large
// boosts and cuts are narrower. Linear and stock UGens only (no console colour).
~erroneusInsertRegister.value(\eq, (
    id: \eq550,
    name: "550 4-band",
    defName: \erroneusEq550,
    params: [
        freq.(\lfFreq, [30, 40, 50, 100, 200, 300, 400], 100),
        gain.(\lfGain),
        shape.(\lfShelf),
        freq.(\lmfFreq, [75, 150, 180, 240, 500, 700, 1000], 500),
        gain.(\lmfGain),
        freq.(\hmfFreq, [800, 1500, 3000, 5000, 8000, 10000, 12500], 3000),
        gain.(\hmfGain),
        freq.(\hfFreq, [2500, 5000, 7000, 10000, 12500, 15000, 20000], 10000),
        gain.(\hfGain),
        shape.(\hfShelf),
        (key: \on, label: "EQ", steps: [0, 1], default: 1, names: ["EQ out", "EQ in"])
    ],
    bands: [
        (label: "LF", keys: [\lfFreq, \lfGain, \lfShelf]),
        (label: "LMF", keys: [\lmfFreq, \lmfGain]),
        (label: "HMF", keys: [\hmfFreq, \hmfGain]),
        (label: "HF", keys: [\hfFreq, \hfGain, \hfShelf])
    ],
    switches: [\on],
    makeDef: {
        SynthDef(\erroneusEq550, {
            |bus = 0, on = 1,
             lfFreq = 100, lfGain = 0, lfShelf = 0,
             lmfFreq = 500, lmfGain = 0,
             hmfFreq = 3000, hmfGain = 0,
             hfFreq = 10000, hfGain = 0, hfShelf = 0|
            var dry, sig, top, smooth, peak, shelved;
            dry = In.ar(bus, 2);
            top = SampleRate.ir * 0.45;
            // Short lags turn switch steps into quick glides instead of
            // coefficient jumps.
            smooth = { |value| Lag.kr(value, 0.03) };
            // Q 0.5 at 0 dB rising to about 1.9 at 12 dB.
            peak = { |in, f, g|
                BPeakEQ.ar(in, smooth.(f).clip(20, top), 1 / (0.5 + (0.12 * smooth.(g).abs)), smooth.(g))
            };
            // rs below 1 gives the shelf a slight bump near its corner.
            shelved = { |in, f, g, isShelf, shelfUGen|
                var p = peak.(in, f, g);
                p + ((shelfUGen.ar(in, smooth.(f).clip(20, top), 0.8, smooth.(g)) - p) * Lag.kr(isShelf.clip(0, 1), 0.02))
            };
            sig = shelved.(dry, lfFreq, lfGain, lfShelf, BLowShelf);
            sig = peak.(sig, lmfFreq, lmfGain);
            sig = peak.(sig, hmfFreq, hmfGain);
            sig = shelved.(sig, hfFreq, hfGain, hfShelf, BHiShelf);
            ReplaceOut.ar(bus, dry + ((sig - dry) * Lag.kr(on.clip(0, 1), 0.02)));
        })
    }
));
)
