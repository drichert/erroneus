// Erroneus MIDI controller adapter (#15). Loaded by erroneus-v0.scd after the
// command layer; needs no server or device, so it is testable headless
// (tests/midi.scd).
//
// A controller map is plain data: a list of bindings from incoming messages
// to the command layer. Everything goes through ~erroneusDispatch with the
// map's source tag (\mpd32), so MIDI changes the same state as the windows
// and keyboard and cannot drift from them. Replace or edit a map without
// touching this file: ~erroneusMidiMaps[\mpd32] = (...); then
// ~erroneusMidiUse.value(\mpd32).
//
// Binding fields:
//   msg     \cc, \note (note on), \touch (channel aftertouch) or \mmc
//           (MIDI Machine Control command byte, from SysEx)
//   chan    MIDI channel 0-15 (the unit's channel 1 is 0), nil for any
//   num     CC number, note number or MMC command; unused for \touch
//   label   what the control is, for status and warnings
// and one target:
//   param, track   a parameter from the registry (erroneus-control.scd); track
//                  0-3, \selected or nil for global ones. The 0-127 value is a
//                  normalized position (setNormalized). pickup: \catch (the
//                  map's default) or \jump, see below.
//                  alt: an alternate target while a condition holds,
//                  (param, when: { |track| ... }, steps), e.g. the density
//                  knob sets grain sync while the track's grains are synced.
//                  steps limits a stepped parameter to some of its values:
//                  the knob's range covers only those.
//   command, args  a dispatcher command, run when the control is pressed
//                  (value above 0); releases are ignored. velocity: true
//                  appends the press value as 0-1 to args (pads)
//   action, args   a named adapter action (~erroneusMidiActions), run on press
//
// Pickup. Knobs and faders send absolute positions and remember their own, so
// after a change from elsewhere (a window, a project load, another track
// selected) a control's position no longer matches the value. A \catch binding
// then ignores the control until it reaches the current value, or moves past
// it, and follows it from there. A \jump binding always applies its position.
//
// Rate limit. Each binding dispatches at most ~erroneusMidiMaxHz times per
// second; a value arriving sooner is held and the latest one is dispatched
// when the interval ends. Track parameters are rate-limited again on their way
// to the server (~erroneusParamSendHz) and glide there, so this mainly spares
// the setters that do more work per change, such as selection morph.
//
// Transport arrives from the MPD32 twice, as MMC and as realtime Start/Stop.
// Only MMC is used. Incoming MIDI clock and other realtime messages are not
// listened to at all: the internal clock is the only timing authority.
(
~erroneusMidiSource = \mpd32;
~erroneusMidiMaxHz = ~erroneusMidiMaxHz ? 60;
// Pickup catches when the control is within this normalized distance.
~erroneusMidiPickupTolerance = 0.02;
// Time and scheduling, replaceable in tests.
~erroneusMidiNow = ~erroneusMidiNow ? { Main.elapsedTime };
~erroneusMidiClock = ~erroneusMidiClock ? SystemClock;

// ---- Maps ----
~erroneusMidiMaps = ~erroneusMidiMaps ? IdentityDictionary.new;

// Provisional MPD32 performance map for the "Erroneus" preset (MPD32.md):
// everything on MIDI channel 1, control bank A, plus knob bank B.
~erroneusMidiMaps[\mpd32] = {
    var b = List.new;
    var faders = [20, 21, 22, 23, 24, 25, 26, 27];
    var knobsA = [3, 9, 14, 15, 16, 17, 18, 19];
    var knobsB = [52, 53, 54, 55, 57, 58, 59, 60];
    var switches = [28, 29, 30, 31, 35, 41, 46, 47];
    // Faders in pairs per track: level, then selection morph.
    4.do({ |t|
        b.add((msg: \cc, chan: 0, num: faders[t * 2], param: \amp, track: t, label: "Fader " ++ (t * 2 + 1)));
        b.add((msg: \cc, chan: 0, num: faders[t * 2 + 1], param: \selectionMorph, track: t,
            label: "Fader " ++ (t * 2 + 2)));
    });
    // Knob bank A: the selected track's grain controls, then its filter.
    // While the track's grains are synced to the clock, density does nothing,
    // so knob A1 sets the grain division instead (1/4 to 1/64; Free stays in
    // the Grain sync menu).
    [\density, \grainDur, \pitch, \position, \scanHz, \spray, 'filter.cutoff', 'filter.res'].do({ |key, i|
        b.add((msg: \cc, chan: 0, num: knobsA[i], param: key, track: \selected, label: "Knob A" ++ (i + 1))
            .putAll(if(key == \density, {
                (alt: (param: \grainDivision, steps: [1, 2, 4, 8, 16],
                    when: { |track| (~erroneusGet.value(\grainDivision, track) ? 0) > 0 }))
            }, { () })));
    });
    // Knob bank B: the selected track's filter and modulators, and the click.
    [['filter.cutoff', \selected], ['filter.res', \selected], [\mod1Rate, \selected], [\mod1Depth, \selected],
        [\mod2Rate, \selected], [\mod2Depth, \selected], [\env1Depth, \selected], [\metronome, nil]].do({ |pair, i|
        b.add((msg: \cc, chan: 0, num: knobsB[i], param: pair[0], track: pair[1], label: "Knob B" ++ (i + 1)));
    });
    // Switches, bank A: select tracks 1-4, mute the selected track, reset it, panic.
    4.do({ |t| b.add((msg: \cc, chan: 0, num: switches[t], command: \selectTrack, args: [t], label: "S" ++ (t + 1))) });
    b.add((msg: \cc, chan: 0, num: switches[4], action: \toggleMute, args: [\selected], label: "S5"));
    b.add((msg: \cc, chan: 0, num: switches[5], command: \resetTrack, args: [\selected], label: "S6"));
    b.add((msg: \cc, chan: 0, num: switches[7], command: \panic, args: [], label: "S8"));
    // Pads: bank = track (A track 1 ... D track 4), pad N plays the track's
    // Nth region, at a gain from its velocity.
    4.do({ |t|
        16.do({ |i|
            b.add((msg: \note, chan: 0, num: 36 + (t * 16) + i, command: \pad, args: [t, i], velocity: true,
                label: "Pad " ++ "ABCD"[t] ++ (i + 1)));
        });
    });
    // Transport (MMC): play resumes the clock, stop pauses it (a second stop
    // goes to bar 1), rewind goes to bar 1.
    b.add((msg: \mmc, num: 2, action: \play, label: "Play"));
    b.add((msg: \mmc, num: 1, action: \stop, label: "Stop"));
    b.add((msg: \mmc, num: 5, command: \resetClock, args: [], label: "Rewind"));
    (
        name: "Akai MPD32",
        // Substrings of the ALSA client and port names; all traffic is on Port 1.
        device: "MPD32", port: "Port 1",
        pickup: \catch,
        bindings: b.asArray
    )
}.value;

// Named actions for bindings that are not a single dispatcher command.
~erroneusMidiActions = (
    toggleMute: { |track, source|
        ~erroneusDispatch.value(\set, [track, \mute, 1 - (~erroneusGet.value(\mute, track) ? 0)], source)
    },
    play: { |source| ~erroneusDispatch.value(\set, [nil, \running, 1], source) },
    stop: { |source|
        if(~erroneusGet.value(\running) == 0, {
            ~erroneusDispatch.value(\resetClock, [], source)
        }, {
            ~erroneusDispatch.value(\set, [nil, \running, 0], source)
        })
    }
);

// ---- The active map ----
// ~erroneusMidiBindings: the active map's bindings, each a copy with its own
// pickup and rate-limit state. ~erroneusMidiIndex finds them by message.
~erroneusMidiBindings = ~erroneusMidiBindings ? [];
~erroneusMidiIndex = ~erroneusMidiIndex ? Dictionary.new;
~erroneusMidiKey = { |msg, chan, num| [msg, chan, num] };
~erroneusMidiUse = { |name|
    var map = ~erroneusMidiMaps[name];
    if(map.isNil, { ("Unknown MIDI map " ++ name).warn; false }, {
        ~erroneusMidiMap = map;
        ~erroneusMidiBindings = map[\bindings].collect({ |b|
            b.copy.putAll((pickup: b[\pickup] ? map[\pickup] ? \catch, caught: false, waiting: false, last: nil, sent: nil,
                nextAt: nil, held: nil))
        });
        ~erroneusMidiIndex = Dictionary.new;
        ~erroneusMidiBindings.do({ |b|
            var key = ~erroneusMidiKey.value(b[\msg], b[\chan], if(b[\msg] == \touch, nil, b[\num]));
            ~erroneusMidiIndex[key] = (~erroneusMidiIndex[key] ? []).add(b);
        });
        ~erroneusMidiReleaseAll.value;
        true
    })
};

// Every pickup binding has to catch again, e.g. after connecting, when the
// controls' positions are unknown.
~erroneusMidiReleaseAll = {
    ~erroneusMidiBindings.do({ |b| b[\caught] = false; b[\waiting] = false; b[\last] = nil; b[\sent] = nil });
    ~erroneusMidiStatusChanged.value;
};

// ---- Status ----
// One line for a window: the device, and controls waiting for pickup.
// A window sets ~erroneusMidiStatusAction to { |text| ... } (nil when it
// closes); it runs on AppClock, at most once per tick, when the text changes.
~erroneusMidiStatusText = {
    var waiting = ~erroneusMidiWaiting.value;
    "MIDI: " ++ if(~erroneusMidiEndpoint.isNil, {
        "no controller (connect one, then evaluate ~erroneusMidiConnect.value)"
    }, {
        (~erroneusMidiMap[\name] ? "controller") ++ if(waiting.isEmpty, { "" }, {
            ". Pickup: " ++ waiting.collect({ |w|
                var info = ~erroneusParamInfo.value(w[1], w[2]);
                w[0] ++ " " ++ (info !? { |i| i[\label] } ? w[1]) ++ if(w[2].notNil, { " T" ++ (w[2] + 1) }, { "" })
                    ++ if(w[3] == \up, " up", " down")
            }).join(", ")
        })
    })
};
~erroneusMidiStatusChanged = {
    var text;
    if(~erroneusMidiStatusAction.notNil, {
        text = ~erroneusMidiStatusText.value;
        if(text != ~erroneusMidiStatusLast, {
            ~erroneusMidiStatusLast = text;
            ~erroneusRefreshLater.value(\erroneusMidiStatus, {
                ~erroneusMidiStatusAction !? { |f| f.value(~erroneusMidiStatusLast) }
            });
        });
    });
};

// The parameter address a binding means right now.
~erroneusMidiTrack = { |b| ~erroneusResolveTrack.value(b[\track]) };
// What the binding controls right now: (param, track, steps), the alternate
// target while its condition holds.
~erroneusMidiTarget = { |b|
    var track = ~erroneusMidiTrack.value(b), alt = b[\alt];
    if(alt.notNil and: { alt[\when].value(track) == true }, {
        (param: alt[\param], track: track, steps: alt[\steps])
    }, {
        (param: b[\param], track: track)
    })
};
// A target's value as a 0-1 position, and setting it from one.
~erroneusMidiTargetNormal = { |target|
    var steps = target[\steps], i;
    if(steps.isNil, { ~erroneusGetNormalized.value(target[\param], target[\track]) }, {
        i = steps.indexOf(~erroneusGet.value(target[\param], target[\track]));
        i !? { i / (steps.size - 1).max(1) }
    })
};
~erroneusMidiTargetSet = { |target, n|
    var steps = target[\steps];
    if(steps.isNil, {
        ~erroneusDispatch.value(\setNormalized, [target[\track], target[\param], n], ~erroneusMidiSource)
    }, {
        ~erroneusDispatch.value(\set, [target[\track], target[\param],
            steps[(n.clip(0, 1) * (steps.size - 1)).round.asInteger]], ~erroneusMidiSource)
    })
};

// Bindings whose control was moved but has not caught its value yet, with the
// direction to move it: [label, param, track, \up | \down].
~erroneusMidiWaiting = {
    ~erroneusMidiBindings.select({ |b| b[\waiting] == true }).collect({ |b|
        var t = ~erroneusMidiTarget.value(b), target = ~erroneusMidiTargetNormal.value(t);
        [b[\label], t[\param], t[\track], if((target ? 0) >= b[\last], \up, \down)]
    })
};

// ---- Rate limit ----
~erroneusMidiLimited = { |b, func|
    var now = ~erroneusMidiNow.value, interval = if(~erroneusMidiMaxHz > 0, { 1 / ~erroneusMidiMaxHz }, { 0 });
    if(b[\nextAt].isNil or: { now >= b[\nextAt] }, {
        b[\held] = nil;
        b[\nextAt] = now + interval;
        func.value;
    }, {
        if(b[\held].isNil, {
            ~erroneusMidiClock.sched(b[\nextAt] - now, {
                var held = b[\held];
                b[\held] = nil;
                if(held.notNil, { b[\nextAt] = ~erroneusMidiNow.value + interval; held.value });
                nil
            });
        });
        b[\held] = func;
    });
};

// ---- Handling messages ----
// A continuous control moved to n (0-1).
~erroneusMidiMove = { |b, n|
    var dest = ~erroneusMidiTarget.value(b), info = ~erroneusParamInfo.value(dest[\param], dest[\track]), target, last, tol;
    tol = ~erroneusMidiPickupTolerance;
    // A parameter that does not exist right now (an insert parameter the
    // current module lacks) is skipped quietly.
    if(info.notNil, {
        target = ~erroneusMidiTargetNormal.value(dest);
        last = b[\last];
        // The value changed without a notification since this control set it:
        // pick it up again.
        if(b[\caught] and: { b[\sent].notNil } and: { target.notNil } and: { (target - b[\sent]).abs > tol }, {
            b[\caught] = false;
            last = nil;
        });
        if(b[\caught].not and: { b[\pickup] == \catch } and: { target.notNil }, {
            if((n - target).abs <= tol or: { last.notNil and: { (last - target).sign != (n - target).sign } }, {
                b[\caught] = true;
            });
        });
        b[\last] = n;
        b[\waiting] = b[\caught].not and: { b[\pickup] == \catch };
        if(b[\caught] or: { b[\pickup] == \jump }, {
            ~erroneusMidiLimited.value(b, {
                // A held value may arrive after the selection moved on; it
                // applies to what the control means now.
                var t = ~erroneusMidiTarget.value(b);
                ~erroneusMidiTargetSet.value(t, n);
                b[\sent] = ~erroneusMidiTargetNormal.value(t);
            });
        });
    });
};

~erroneusMidiPress = { |b, value|
    var source = ~erroneusMidiSource;
    case
    { b[\command].notNil } {
        ~erroneusDispatch.value(b[\command],
            (b[\args] ? []) ++ if(b[\velocity] == true, { [(value ? 127) / 127] }, { [] }), source)
    }
    { b[\action].notNil } {
        var f = ~erroneusMidiActions[b[\action]];
        if(f.isNil, { ("Unknown MIDI action " ++ b[\action]).warn }, { f.valueArray((b[\args] ? []) ++ [source]) })
    };
};

// One incoming message. msg as in the bindings; value 0-127 (nil for MMC).
// Answers true when a binding took it.
~erroneusMidiHandle = { |msg, chan, num, value|
    var found = ~erroneusMidiIndex[~erroneusMidiKey.value(msg, chan, num)]
        ?? { ~erroneusMidiIndex[~erroneusMidiKey.value(msg, nil, num)] };
    found.do({ |b|
        try({
            case
            { b[\param].notNil } { if(value.isNumber, { ~erroneusMidiMove.value(b, (value / 127).clip(0, 1)) }) }
            { msg == \mmc or: { value.isNumber and: { value > 0 } } } { ~erroneusMidiPress.value(b, value) };
        }, { |e|
            ("MIDI " ++ (b[\label] ? msg) ++ " failed: " ++ e.errorString.replace("ERROR: ", "")).warn;
        });
    });
    if(found.notNil, { ~erroneusMidiStatusChanged.value });
    found.notNil
};

// MMC is F0 7F <device> 06 <command> F7; anything else is ignored.
~erroneusMidiSysex = { |bytes|
    bytes = bytes.asArray.collect({ |x| x.asInteger & 255 });
    if(bytes.size == 6 and: { bytes[0] == 0xF0 } and: { bytes[1] == 0x7F } and: { bytes[3] == 0x06 }
        and: { bytes[5] == 0xF7 }, {
        ~erroneusMidiHandle.value(\mmc, nil, bytes[4], nil)
    }, { false })
};

// Changes from anywhere else release the bindings they affect. Changes the
// adapter made itself (source \mpd32) keep them caught.
~erroneusMidiOnChange = { |key, track, value, source|
    if(source != ~erroneusMidiSource, {
        ~erroneusMidiBindings.do({ |b|
            var param = b[\param], bound;
            if(param.notNil, {
                bound = ~erroneusMidiTrack.value(b);
                case
                // Another track is selected: selected-track bindings now mean other values.
                { key == \selectedTrack } { if(b[\track] == \selected, { ~erroneusMidiRelease.value(b) }) }
                { param == key and: { bound == track } } { ~erroneusMidiRelease.value(b) }
                // The alternate target changed, or its condition may have.
                { b[\alt] !? { |a| a[\param] == key } ? false and: { bound == track } } { ~erroneusMidiRelease.value(b) }
                // A new insert module: its parameters have new meanings.
                { bound == track and: { param.asString.beginsWith(key.asString ++ ".") } } { ~erroneusMidiRelease.value(b) };
            });
        });
        ~erroneusMidiStatusChanged.value;
    });
};
// The control keeps its last position (to catch by crossing) but is not
// listed as waiting until it is moved again.
~erroneusMidiRelease = { |b| b[\caught] = false; b[\waiting] = false };
~erroneusSubscribe.value(\erroneusMidi, { |key, track, value, source|
    ~erroneusMidiOnChange.value(key, track, value, source)
});

// ---- Device ----
// Connect to the map's device: MIDI input from its port drives the bindings.
// Answers true when the device was found. Safe to call again, e.g. after the
// device was replugged.
~erroneusMidiResponderNames = [\erroneusMidiCC, \erroneusMidiNote, \erroneusMidiTouch, \erroneusMidiSysex];
~erroneusMidiDisconnect = {
    ~erroneusMidiResponderNames.do({ |name| MIDIdef.all[name] !? { |d| d.free } });
    if(~erroneusMidiEndpoint.notNil, {
        try({ MIDIIn.disconnect(0, ~erroneusMidiEndpoint) });
        ("MIDI: disconnected " ++ ~erroneusMidiEndpoint.device).postln;
    });
    ~erroneusMidiEndpoint = nil;
    ~erroneusMidiStatusChanged.value;
};
~erroneusMidiConnect = { |name = \mpd32|
    var map, source;
    ~erroneusMidiDisconnect.value;
    if(~erroneusMidiUse.value(name), {
        map = ~erroneusMidiMap;
        // Initialize once; later, rescan for devices plugged in since.
        if(MIDIClient.initialized, { MIDIClient.list }, { MIDIClient.init(verbose: false) });
        source = MIDIClient.sources.detect({ |e|
            e.device.contains(map[\device]) and: { map[\port].isNil or: { e.name.contains(map[\port]) } }
        });
        if(source.isNil, {
            (map[\name] ++ " not found: connect it, then evaluate ~erroneusMidiConnect.value").warn;
            false
        }, {
            MIDIIn.connect(0, source);
            ~erroneusMidiEndpoint = source;
            MIDIdef.cc(\erroneusMidiCC, { |val, num, chan| ~erroneusMidiHandle.value(\cc, chan, num, val) },
                srcID: source.uid);
            MIDIdef.noteOn(\erroneusMidiNote, { |vel, num, chan| ~erroneusMidiHandle.value(\note, chan, num, vel) },
                srcID: source.uid);
            MIDIdef.touch(\erroneusMidiTouch, { |val, chan| ~erroneusMidiHandle.value(\touch, chan, nil, val) },
                srcID: source.uid);
            MIDIdef.sysex(\erroneusMidiSysex, { |data| ~erroneusMidiSysex.value(data) }, srcID: source.uid);
            ("MIDI: " ++ map[\name] ++ " connected (" ++ source.device ++ " / " ++ source.name ++ ")").postln;
            ~erroneusMidiStatusChanged.value;
            true
        })
    }, { false })
};

~erroneusMidiUse.value(\mpd32);
)
