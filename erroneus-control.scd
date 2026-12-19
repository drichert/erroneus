// Erroneus command layer (#14): parameter registry, state access, change
// notifications and a common dispatcher. Loaded by erroneus-v0.scd; needs no
// server, so it is testable headless (tests/control.scd).
//
// Every control surface (panels, keyboard, MIDI, eventually OSC) should read
// values with ~erroneusGet and change them with ~erroneusDispatch, and learn
// about changes, its own and everyone else's, through ~erroneusSubscribe.
// The existing ~erroneusSet* functions remain the engine-side implementation;
// they validate, update the store, talk to the server and announce the change.
//
// Addresses: a parameter is a key plus a track (nil for global parameters).
// Insert module parameters are <kind>.<param>, e.g. 'filter.cutoff', and mean
// the slot's current module; the slot itself (\filter, \eq) holds the module id.
(
var reg = IdentityDictionary.new, order = List.new;
var trackDefault = { |key| { |track| ~erroneusDefaultParams.value(track)[key] } };
var add = { |entry|
    entry[\kind] = entry[\kind] ? \continuous;
    reg[entry[\key]] = entry;
    order.add(entry[\key]);
};
var steps = { |n| (0..(n - 1)) };

// ---- Registry ----
// Entry fields:
//   key, scope (\global | \track), label, unit
//   kind: \continuous (lo, hi, warp), \stepped (steps: ascending numbers),
//         \toggle (0 | 1) or \choice (steps: symbols, e.g. module ids)
//   names: display names for the steps, optional
//   default: a value, or a function of the track
//   modTarget: modulation destination ID, when the parameter is one
//   get { |track| } reads the current value
//   set { |track, value| } applies an already constrained value through the
//       engine-side setter, which announces the change
//   constrain, toNormal, fromNormal: optional overrides for the kind's rules
//   smooth: true for continuous track synth controls that glide to new
//       values (see ~erroneusSmoothTime)

// Transport and global state.
add.((key: \bpm, scope: \global, label: "Master BPM", unit: "BPM", lo: 30, hi: 300, warp: \lin, default: 120,
    get: { ~erroneusBPM }, set: { |t, v| ~erroneusSetTempo.value(v) }));
add.((key: \running, scope: \global, label: "Clock running", kind: \toggle, default: 1,
    get: { ~erroneusClockRunning }, set: { |t, v| ~erroneusSetClockRunning.value(v) }));
add.((key: \metronome, scope: \global, label: "Metronome", unit: "", lo: 0, hi: 0.15, warp: \lin, default: 0,
    get: { ~erroneusMetronomeLevel }, set: { |t, v| ~erroneusSetMetronome.value(v) }));
// The track that keyboard, MIDI and the single-track windows act on.
add.((key: \selectedTrack, scope: \global, label: "Selected track", kind: \stepped, steps: steps.(4),
    names: ["Track 1", "Track 2", "Track 3", "Track 4"], default: 0,
    // Exactly a track index: a track that does not exist is an error, not the nearest one.
    constrain: { |v| if(v.isNumber and: { v == v.round } and: { v >= 0 and: { v < 4 } }, { v.asInteger }) },
    get: { ~erroneusSelectedTrack },
    set: { |t, v|
        ~erroneusSelectedTrack = v;
        ~erroneusNotifyChange.value(\selectedTrack, nil, v);
    }));

// Main track parameters (erroneus-v0.scd: ~erroneusTrackParamSpecs).
~erroneusTrackParamSpecs.do({ |p|
    var target = ~erroneusModDestinations.detectIndex({ |d| d[\key] == p[\key] });
    add.(p.copy.putAll((scope: \track, kind: \continuous, default: trackDefault.(p[\key]),
        modTarget: target !? { target + 1 },
        get: { |t| ~erroneusTrackParams[t][p[\key]] },
        set: { |t, v| ~erroneusSetParam.value(t, p[\key], v) })));
});

// Level faders are linear in dB: position 0-1 is -60 to 0 dB, and the bottom
// is silence. Panels and controllers use the same curve.
~erroneusLevelPosition = { |amp|
    amp.max(0.001).ampdb.linlin(-60, 0, 0, 1)
};
~erroneusLevelAmp = { |position|
    if(position <= 0, { 0 }, { position.linlin(0, 1, -60, 0).dbamp })
};
reg[\amp].putAll((
    toNormal: { |v| ~erroneusLevelPosition.value(v) },
    fromNormal: { |n| ~erroneusLevelAmp.value(n) }));

// Modulators: four per track.
4.do({ |slot|
    var name = { |field| ~erroneusModParamName.value(slot, field) };
    var label = { |text| "Mod " ++ (slot + 1) ++ " " ++ text };
    var store = { |field|
        (scope: \track, default: trackDefault.(name.(field)),
            get: { |t| ~erroneusTrackParams[t][name.(field)] },
            set: { |t, v| ~erroneusSetParam.value(t, name.(field), v) })
    };
    add.(store.(\wave).putAll((key: name.(\wave), label: label.("wave"), kind: \stepped, steps: steps.(5),
        names: ["Sine", "Triangle", "Stepped random", "Smooth random", "Pulse envelope"])));
    add.(store.(\target).putAll((key: name.(\target), label: label.("target"), kind: \stepped,
        steps: steps.(~erroneusModTargetMax + 1), names: ["Off"] ++ ~erroneusModDestinations.collect(_[\name]))));
    add.(store.(\rate).putAll((key: name.(\rate), label: label.("rate"), unit: "Hz", lo: 0.03, hi: 20, warp: \exp, smooth: true)));
    add.(store.(\depth).putAll((key: name.(\depth), label: label.("depth"), unit: "", lo: 0, hi: 1, warp: \lin, smooth: true)));
    add.(store.(\syncDivision).putAll((key: name.(\syncDivision), label: label.("sync"), unit: "per bar",
        kind: \stepped, steps: ~erroneusModSyncDivisions)));
});

// Full-depth modulation range per destination.
~erroneusModDestinations.do({ |d, i|
    var key = ~erroneusModRangeName.value(i + 1);
    add.((key: key, scope: \track, label: d[\name] ++ " mod range", unit: d[\unit],
        kind: if(d[\step] == 1, \stepped, \continuous),
        steps: if(d[\step] == 1, { (d[\lo].asInteger..d[\hi].asInteger) }),
        lo: d[\lo], hi: d[\hi], warp: \lin, default: d[\range],
        get: { |t| ~erroneusTrackParams[t][key] },
        set: { |t, v| ~erroneusSetModRange.value(t, i + 1, v) }));
});

// Envelopes: four per track. Times are beats when synced, seconds otherwise;
// synced times step through ~erroneusEnvBeatSteps.
4.do({ |env|
    var name = { |field| ~erroneusEnvParamName.value(env, field) };
    var syncOf = { |t| ~erroneusTrackParams[t][name.(\sync)] };
    var seconds = ControlSpec(0.001, 16, \exp);
    var beatSteps = ~erroneusEnvBeatSteps;
    var base = { |field, label|
        (key: name.(field), scope: \track, label: "Env " ++ (env + 1) ++ " " ++ label,
            default: trackDefault.(name.(field)),
            get: { |t| ~erroneusTrackParams[t][name.(field)] },
            set: { |t, v| ~erroneusSetEnvParam.value(t, env, field, v) })
    };
    add.(base.(\target, "target").putAll((kind: \stepped, steps: steps.(~erroneusModTargetMax + 1),
        names: ["Off"] ++ ~erroneusModDestinations.collect(_[\name]))));
    add.(base.(\depth, "depth").putAll((lo: -1, hi: 1, warp: \lin, smooth: true)));
    add.(base.(\trigger, "trigger").putAll((kind: \stepped, steps: steps.(3), names: ["Clock", "Free (Hz)", "Sequence step"])));
    add.(base.(\division, "division").putAll((kind: \stepped, steps: ~erroneusEnvDivisions, unit: "per bar")));
    add.(base.(\rate, "rate").putAll((lo: 0.03, hi: 20, warp: \exp, unit: "Hz")));
    add.(base.(\sync, "sync").putAll((kind: \toggle)));
    add.(base.(\sustain, "sustain").putAll((lo: 0, hi: 1, warp: \lin)));
    ~erroneusEnvTimeFields.do({ |field|
        add.(base.(field, field.asString).putAll((lo: 0.001, hi: 16, warp: \exp, unit: "beats or s",
            constrain: { |v, t| ~erroneusEnvNormalize.value(field, v, syncOf.(t)) },
            toNormal: { |v, t|
                if(syncOf.(t) == 1, {
                    beatSteps.indexOf(~erroneusEnvNormalize.value(field, v, 1)) / (beatSteps.size - 1)
                }, { seconds.unmap(v) })
            },
            fromNormal: { |n, t|
                if(syncOf.(t) == 1, { beatSteps[(n * (beatSteps.size - 1)).round.asInteger] }, { seconds.map(n) })
            })));
    });
});

// Per-track state outside the parameter store.
add.((key: \mute, scope: \track, label: "Mute", kind: \toggle, default: 0,
    get: { |t| ~erroneusTrackMutes[t] }, set: { |t, v| ~erroneusSetTrackMute.value(t, v) }));
add.((key: \grainDivision, scope: \track, label: "Grain sync", kind: \stepped, steps: ~erroneusClockDivisions,
    unit: "per beat", names: ["Free (Dust)", "1/4", "1/8", "1/16", "1/32", "1/64"], default: 0,
    get: { |t| ~erroneusTrackDivisions !? { |a| a[t] } }, set: { |t, v| ~erroneusSetTrackDivision.value(t, v) }));
add.((key: \playbackMode, scope: \track, label: "Playback mode", kind: \stepped, steps: steps.(5),
    names: ["Free", "Sync", "Retrigger", "Stem", "Sync all"], default: 0,
    get: { |t| ~erroneusPlaybackModes !? { |a| a[t] } },
    set: { |t, v| ~erroneusSetSamplePlayback.value(t, v, ~erroneusGet.value(\playbackBeats, t)) }));
add.((key: \playbackBeats, scope: \track, label: "Loop length", kind: \stepped, steps: ~erroneusLoopBeats,
    unit: "beats", default: 4,
    get: { |t| ~erroneusPlaybackBeats !? { |a| a[t] } },
    set: { |t, v| ~erroneusSetSamplePlayback.value(t, ~erroneusGet.value(\playbackMode, t), v) }));
add.((key: \directRate, scope: \track, label: "Direct rate", unit: "", lo: -2, hi: 2, warp: \lin, default: 1,
    get: { |t| ~erroneusDirectRates !? { |a| a[t] } }, set: { |t, v| ~erroneusSetDirectRate.value(t, v) }));
add.((key: \fadeInMs, scope: \track, label: "Fade in", unit: "ms", lo: 0, hi: 50, warp: 4, default: 2,
    get: { |t| ~erroneusEdgeFades !? { |a| a[t][0] } },
    set: { |t, v| ~erroneusSetEdgeFade.value(t, v, ~erroneusGet.value(\fadeOutMs, t)) }));
add.((key: \fadeOutMs, scope: \track, label: "Fade out", unit: "ms", lo: 0, hi: 50, warp: 4, default: 2,
    get: { |t| ~erroneusEdgeFades !? { |a| a[t][1] } },
    set: { |t, v| ~erroneusSetEdgeFade.value(t, ~erroneusGet.value(\fadeInMs, t), v) }));

add.((key: \snap, scope: \track, label: "Snap to onsets", kind: \toggle, default: 0,
    get: { |t| ~erroneusSnapOnsets[t].binaryValue }, set: { |t, v| ~erroneusSetSnapOnsets.value(t, v) }));
// A/B selection morph (erroneus-waveform.scd). It belongs to the loaded file's
// analysis: without a ready waveform it reads 0 and setting it does nothing.
add.((key: \selectionMorph, scope: \track, label: "Selection morph", unit: "", lo: 0, hi: 1, warp: \lin, default: 0,
    get: { |t|
        ~erroneusWaveforms !? { |w| w[t] } !? { |e| if(e[\status] == \ready, { e[\morph] }) }
    },
    set: { |t, v| ~erroneusSetSelectionMorph !? { |f| f.value(t, v) } }));

// Pad hit gain (#15): set by each pad hit from its velocity, multiplied with
// Level, held until the next hit.
add.((key: \hitGain, scope: \track, label: "Hit gain", unit: "", lo: 0, hi: 1, warp: \lin, default: 1,
    get: { |t| ~erroneusHitGains !? { |a| a[t] } }, set: { |t, v| ~erroneusSetHitGain.value(t, v) }));

// Insert slots: the value is the current module id.
~erroneusInsertKinds.do({ |kind|
    add.((key: kind, scope: \track, label: ~erroneusInsertSlot.value(kind)[\label], kind: \choice,
        steps: ~erroneusInsertModules.value(kind).collect(_[\id]),
        names: ~erroneusInsertModules.value(kind).collect(_[\name]),
        default: { ~erroneusInsertDefaultModuleId.value(kind) },
        get: { |t| ~erroneusInsertStates[kind][t][\module] },
        set: { |t, v| ~erroneusSetInsertModule.value(kind, t, v) }));
});

~erroneusParams = reg;
~erroneusParamOrder = order.asArray;

// ---- Smoothing ----
// Parameters marked smooth glide to new values in the track synth instead of
// stepping, so knob and fader steps (and the rate-limited stream of messages)
// do not click or zipper. ~erroneusSmoothTime is the glide in seconds for all
// of them; ~erroneusSmoothOverrides sets it per parameter, e.g.
// ~erroneusSmoothOverrides[\pitch] = 0.1. 0 turns smoothing off. Both are
// read when the engine starts: change them, then ~erroneusStop.value and
// ~erroneusStart.value. Set them before loading erroneus-v0.scd to keep
// your own values.
~erroneusSmoothTime = ~erroneusSmoothTime ? 0.05;
~erroneusSmoothOverrides = ~erroneusSmoothOverrides ?? { IdentityDictionary.new };
// The glide time of a parameter, 0 when it is not smoothed.
~erroneusParamLag = { |key|
    if(~erroneusParams[key] !? { |e| e[\smooth] } ? false, {
        (~erroneusSmoothOverrides[key] ? ~erroneusSmoothTime).max(0)
    }, { 0 })
};
// SynthDef rates for a graph function: each argument's glide time.
~erroneusControlLags = { |graph|
    graph.def.argNames.collect({ |name| ~erroneusParamLag.value(name) })
};
// Entry for an insert module parameter, built from the module's own metadata
// for the track's current module.
~erroneusInsertParamInfo = { |key, track|
    var parts = key.asString.split($.), kind, param, spec, module;
    if(parts.size == 2 and: { ~erroneusInsertKinds.includes(parts[0].asSymbol) } and: { track.isInteger }, {
        kind = parts[0].asSymbol;
        param = parts[1].asSymbol;
        module = ~erroneusInsertStates[kind][track][\module];
        spec = ~erroneusInsertParamSpec.value(kind, module, param);
        spec !? {
            (key: key, scope: \track, label: ~erroneusInsertSlot.value(kind)[\label] ++ " " ++ (spec[\label] ? param),
                kind: if(spec[\steps].notNil, \stepped, \continuous), steps: spec[\steps], names: spec[\names],
                lo: spec[\spec] !? { |s| s.minval }, hi: spec[\spec] !? { |s| s.maxval },
                warp: spec[\spec] !? { |s| s.warp.asSpecifier }, controlSpec: spec[\spec],
                default: spec[\default], insert: kind, module: module,
                get: { |t| ~erroneusInsertStates[kind][t][\settings][module][param] },
                set: { |t, v| ~erroneusSetInsertParam.value(kind, t, param, v) })
        }
    })
};

// ---- Reading ----
~erroneusSelectedTrack = ~erroneusSelectedTrack ? 0;
// \selected stands for the selected track.
~erroneusResolveTrack = { |track| if(track == \selected, { ~erroneusSelectedTrack }, { track }) };
~erroneusValidTrackIndex = { |track| track.isInteger and: { track >= 0 and: { track < 4 } } };

// The entry for key, or nil. Track parameters need a valid track.
~erroneusParamInfo = { |key, track|
    var info;
    track = ~erroneusResolveTrack.value(track);
    info = ~erroneusParams[key] ?? { ~erroneusInsertParamInfo.value(key, track) };
    if(info.notNil and: { info[\scope] == \track } and: { ~erroneusValidTrackIndex.value(track).not }, { nil }, { info })
};
~erroneusParamDefault = { |key, track|
    var info = ~erroneusParamInfo.value(key, track);
    info !? { info[\default].value(~erroneusResolveTrack.value(track)) }
};
// Current value; the default when the engine has not created that state yet.
~erroneusGet = { |key, track|
    var info = ~erroneusParamInfo.value(key, track);
    track = ~erroneusResolveTrack.value(track);
    info !? { info[\get].value(track) ?? { info[\default].value(track) } }
};

~erroneusParamControlSpec = { |info|
    info[\controlSpec] ?? { ControlSpec(info[\lo], info[\hi], info[\warp] ? \lin) }
};
// The value a parameter may hold: clipped, snapped to the nearest step, 0/1
// for toggles, one of the choices. nil when it can hold no such value.
~erroneusParamConstrain = { |info, value, track|
    track = ~erroneusResolveTrack.value(track);
    case
    { info.isNil } { nil }
    { info[\constrain].notNil } { info[\constrain].value(value, track) }
    { info[\kind] == \choice } { info[\steps].detect({ |s| s == value }) }
    { info[\kind] == \toggle } {
        case
        { value == true } { 1 } { value == false } { 0 }
        { value.isNumber } { (value >= 0.5).binaryValue }
        { nil }
    }
    { value.isNumber.not } { nil }
    { info[\kind] == \stepped } { info[\steps].minItem({ |s| (s - value).abs }) }
    { value.asFloat.clip(info[\lo], info[\hi]) }
};
// Normalized position 0-1 of a value, as a fader or knob sees it: the warp for
// continuous values, the step index for stepped ones and choices.
~erroneusParamToNormal = { |info, value, track|
    track = ~erroneusResolveTrack.value(track);
    case
    { info.isNil or: { value.isNil } } { nil }
    { info[\toNormal].notNil } { info[\toNormal].value(value, track) }
    { info[\kind] == \toggle } { value.clip(0, 1) }
    { [\stepped, \choice].includes(info[\kind]) } {
        (info[\steps].indexOf(~erroneusParamConstrain.value(info, value, track)) ? 0) / (info[\steps].size - 1).max(1)
    }
    { ~erroneusParamControlSpec.value(info).unmap(value) }
};
~erroneusParamFromNormal = { |info, n, track|
    track = ~erroneusResolveTrack.value(track);
    case
    { info.isNil or: { n.isNumber.not } } { nil }
    { info[\fromNormal].notNil } { info[\fromNormal].value(n.clip(0, 1), track) }
    { info[\kind] == \toggle } { (n >= 0.5).binaryValue }
    { [\stepped, \choice].includes(info[\kind]) } {
        info[\steps][(n.clip(0, 1) * (info[\steps].size - 1)).round.asInteger]
    }
    { ~erroneusParamControlSpec.value(info).map(n.clip(0, 1)) }
};
~erroneusGetNormalized = { |key, track|
    var info = ~erroneusParamInfo.value(key, track);
    ~erroneusParamToNormal.value(info, ~erroneusGet.value(key, track), track)
};

// ---- Change notifications ----
// ~erroneusSubscribe.value(name, { |key, track, value, source| ... }) calls the
// action after every change of any parameter, synchronously, in the thread
// that made the change: a subscriber that touches views defers that itself.
// track is nil for global parameters. source names who asked for the change
// (the dispatcher's source argument), or \api for direct ~erroneusSet* calls,
// so a controller can recognize its own changes.
~erroneusStateClients = ~erroneusStateClients ? IdentityDictionary.new;
~erroneusChangeSource = nil;
~erroneusSubscribe = { |name, action| ~erroneusStateClients[name] = action };
~erroneusUnsubscribe = { |name| ~erroneusStateClients.removeAt(name) };
~erroneusNotifyChange = { |key, track, value|
    var source = ~erroneusChangeSource ? \api;
    ~erroneusStateClients.keysValuesDo({ |name, action|
        try({ action.value(key, track, value, source) }, { |e|
            ("Erroneus state subscriber " ++ name ++ " failed: " ++ e.errorString.replace("ERROR: ", "")).warn;
        });
    });
};

// Windows redraw on AppClock once per burst of changes:
// ~erroneusRefreshLater.value(name, { ... }) schedules the function unless
// one with the same name (any object compared by value) is already pending,
// so a stream of controller messages costs one redraw per tick.
~erroneusRefreshPending = Set.new;
~erroneusRefreshLater = { |name, func|
    if(~erroneusRefreshPending.includes(name).not, {
        ~erroneusRefreshPending.add(name);
        AppClock.sched(0, { ~erroneusRefreshPending.remove(name); func.value; nil });
    });
};

// ---- Commands ----
// ~erroneusDispatch.value(command, args, source) runs one command and answers
// true, or false (with a warning) when the command, track or value is not
// valid. args is an array; a track may be \selected. source is any symbol
// identifying the caller, e.g. \mainPanel, \keyboard, \mpd32.
~erroneusSet = { |key, track, value|
    var info = ~erroneusParamInfo.value(key, track), constrained;
    track = ~erroneusResolveTrack.value(track);
    constrained = ~erroneusParamConstrain.value(info, value, track);
    case
    { info.isNil and: { ~erroneusParams[key] !? { |i| i[\scope] == \track } ? false } } {
        ("Choose track 0-3 for " ++ key ++ ", not " ++ track).warn; false
    }
    { info.isNil } { ("Unknown parameter " ++ key ++ " for track " ++ track).warn; false }
    { constrained.isNil } { ("Invalid value " ++ value ++ " for " ++ key).warn; false }
    { info[\set].value(track, constrained); true }
};

// Panic: every track muted (levels kept), sequencers stopped, clock paused.
~erroneusPanic = {
    if(~erroneusTracks.notNil, { 4.do({ |t| ~erroneusSetTrackMute.value(t, 1) }) });
    if(~erroneusSequences.notNil and: { ~erroneusSeqSetPlaying.notNil }, {
        4.do({ |t|
            if(~erroneusSequences[t] !? { |seq| seq[\playing] } ? false, { ~erroneusSeqSetPlaying.value(t, false) });
        });
    });
    ~erroneusSetClockRunning.value(0);
    true
};

// Reset track: main parameters to their defaults, free grains, default
// insert modules with default settings, hit gain 1. Modulators, envelopes, mute and
// playback are kept.
~erroneusResetTrack = { |track|
    track = ~erroneusResolveTrack.value(track);
    if(~erroneusValidTrackIndex.value(track), {
        ~erroneusParamKeys.do({ |key| ~erroneusSetParam.value(track, key, ~erroneusParamDefault.value(key, track)) });
        if(~erroneusTracks.notNil, { ~erroneusSetTrackDivision.value(track, 0) });
        ~erroneusInsertKinds.do({ |kind| ~erroneusResetInsert.value(kind, track) });
        ~erroneusSetHitGain.value(track, 1);
        true
    }, { ("Choose track 0-3 to reset, not " ++ track).warn; false });
};

// Pads (#15). Velocity 0-1 becomes a gain in dB: the softest hit is
// ~erroneusPadVelocityRangeDb below the hardest, which plays at Level.
~erroneusPadVelocityRangeDb = ~erroneusPadVelocityRangeDb ? 24;
~erroneusPadVelocityGain = { |velocity|
    if(velocity <= 0, { 0 }, { velocity.clip(0, 1).linlin(0, 1, ~erroneusPadVelocityRangeDb.neg, 0).dbamp })
};
// A hit on pad 0-15 of a track: the hit gain follows the velocity, Position
// (the granular read point) moves to the pad region's start and direct
// playback jumps there (erroneus-v0.scd: ~erroneusPadRegion, ~erroneusPadJump).
// A pad without a region does nothing and answers false.
~erroneusPadHit = { |track, pad, velocity|
    var span, frames;
    track = ~erroneusResolveTrack.value(track);
    case
    { ~erroneusValidTrackIndex.value(track).not } { ("Choose track 0-3 for a pad, not " ++ track).warn; false }
    { pad.isInteger.not or: { pad < 0 } or: { pad >= ~erroneusPadCount } } {
        ("Choose pad 0-" ++ (~erroneusPadCount - 1) ++ ", not " ++ pad).warn; false
    }
    { velocity.isNumber.not } { ("Invalid pad velocity " ++ velocity).warn; false }
    {
        span = ~erroneusPadRegion.value(track, pad);
        if(span.isNil, { false }, {
            frames = ~erroneusWaveforms[track][\frames].max(1);
            ~erroneusSet.value(\hitGain, track, ~erroneusPadVelocityGain.value(velocity));
            ~erroneusSet.value(\position, track, span[0] / frames);
            ~erroneusPadJump.value(track, span);
            true
        })
    }
};

~erroneusCommands = (
    set: (args: [\track, \key, \value], doc: "Set a parameter",
        func: { |track, key, value| ~erroneusSet.value(key, track, value) }),
    setNormalized: (args: [\track, \key, \normalized], doc: "Set a parameter from a 0-1 position",
        func: { |track, key, n|
            var info = ~erroneusParamInfo.value(key, track);
            if(info.isNil or: { n.isNumber.not }, {
                ("Cannot set " ++ key ++ " on track " ++ track ++ " to normalized " ++ n).warn; false
            }, { ~erroneusSet.value(key, track, ~erroneusParamFromNormal.value(info, n, track)) })
        }),
    selectTrack: (args: [\track], doc: "Select the track keyboard, MIDI and single-track windows act on",
        func: { |track| ~erroneusSet.value(\selectedTrack, nil, track) }),
    resetClock: (args: [], doc: "Move the clock to bar 1, beat 1",
        func: { ~erroneusResetClock.value; ~erroneusClock.notNil }),
    resetTrack: (args: [\track], doc: "Main parameters, grain sync, inserts and hit gain back to defaults",
        func: { |track| ~erroneusResetTrack.value(track) }),
    pad: (args: [\track, \pad, \velocity], doc: "Hit a pad: jump to its region, hit gain from velocity 0-1",
        func: { |track, pad, velocity| ~erroneusPadHit.value(track, pad, velocity) }),
    panic: (args: [], doc: "Mute every track, stop sequencers and pause the clock",
        func: { ~erroneusPanic.value })
);
~erroneusDispatch = { |command, args, source|
    var entry = ~erroneusCommands[command], previous = ~erroneusChangeSource, result = false;
    args = args ? [];
    if(entry.isNil, { ("Unknown Erroneus command " ++ command).warn }, {
        if(args.size != entry[\args].size, {
            ("Command " ++ command ++ " takes " ++ entry[\args]).warn;
        }, {
            ~erroneusChangeSource = source ? \api;
            protect({ result = entry[\func].valueArray(args) == true }, { ~erroneusChangeSource = previous });
        });
    });
    result
};

// ---- Performance keys ----
// The same keys in every Erroneus window, through the dispatcher:
// Escape panic, 1-4 select a track, M mute or unmute the selected track,
// P pause or resume the clock. Keys with Ctrl, Alt or Cmd are left alone,
// and so are keys a focused text or number box takes. Answers true when the
// key was a performance key.
~erroneusKeyHelp = "Keys: Esc panic, 1-4 select track, M mute selected, P pause/resume clock";
// Qt's modifier bits for Ctrl, Alt and Meta (Cmd on macOS is Qt's Control).
~erroneusCommandModifiers = \QKeyModifiers.asClass !? { |k| k.control | k.alt | k.meta } ? 0;
~erroneusPerformanceKey = { |char, modifiers, unicode, key, source|
    var digit;
    source = source ? \keyboard;
    modifiers = modifiers ? 0;
    case
    { (modifiers & ~erroneusCommandModifiers) != 0 } { false }
    { unicode == 27 or: { key == 16777216 } } { ~erroneusDispatch.value(\panic, [], source); true }
    { char.notNil and: { "1234".includes(char) } } {
        digit = char.digit - 1;
        ~erroneusDispatch.value(\selectTrack, [digit], source);
        true
    }
    { char.notNil and: { "mM".includes(char) } } {
        ~erroneusDispatch.value(\set, [\selected, \mute, 1 - ~erroneusGet.value(\mute, \selected)], source);
        true
    }
    { char.notNil and: { "pP".includes(char) } } {
        ~erroneusDispatch.value(\set, [nil, \running, 1 - ~erroneusGet.value(\running)], source);
        true
    }
    { false }
};
)
