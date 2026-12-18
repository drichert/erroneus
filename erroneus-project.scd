// Erroneus: save and load the whole project as one versioned JSON file.
// Start erroneus-v0.scd first. The main panel loads this file and offers
// Save project / Open project; from code:
//   ~erroneusSaveProject.value("/path/to/song.erroneus");
//   ~erroneusLoadProject.value("/path/to/song.erroneus", { |warnings| ... });
// It also autosaves for crash recovery (see Autosave, at the end).
// Evaluating this file opens nothing. The format is documented in ARCHITECTURE.md.
//
// A project holds musical settings, never runtime handles (synth, bus or buffer
// IDs). Samples are referenced, not copied: by a path relative to the project
// file and by an absolute path. Loading tries the relative path, then the
// absolute one, then a file of the same name beside the project. A missing
// sample leaves its track empty and is reported; every other setting loads.

(
~erroneusProjectFormat = "erroneus-project";
~erroneusProjectVersion = 1;
~erroneusProjectExtension = "erroneus";
// Engine playback mode numbers, by name. Names are what the file stores.
~erroneusProjectModeNames = [\free, \syncEach, \retrigger, \stem, \syncAll];

// Loading a project needs onset analysis and the sequence model, even when
// their windows were never opened.
~erroneusProjectHome = thisProcess.nowExecutingPath !? { |p| p.dirname };
[["erroneus-waveform.scd", \erroneusWaveformSync], ["erroneus-sequence.scd", \erroneusSeqNew]].do({ |pair|
    if(currentEnvironment[pair[1]].isNil and: { ~erroneusProjectHome.notNil }, {
        thisProcess.interpreter.executeFile(~erroneusProjectHome +/+ pair[0]);
    });
});

// ---- JSON writing -----------------------------------------------------------
// sclang can parse JSON (String.parseJSON) but not write it. Objects are
// written with sorted keys so saving the same state gives the same file.
// Arrays holding no objects stay on one line (onset lists, spans).
~erroneusJsonQuote = { |string|
    var out = CollStream.new(String.new);
    out << $";
    string.do({ |c|
        case
        { c == $" } { out << "\\\"" }
        { c == $\\ } { out << "\\\\" }
        { c == $\n } { out << "\\n" }
        { c == $\r } { out << "\\r" }
        { c == $\t } { out << "\\t" }
        // Bytes of UTF-8 sequences are negative here and pass through.
        { c.ascii.inclusivelyBetween(0, 31) } { out << "\\u" << c.ascii.asHexString(4) }
        { out << c };
    });
    out << $";
    out.contents
};

~erroneusJsonHasObject = { |value|
    value.isKindOf(Dictionary) or: {
        value.isKindOf(SequenceableCollection) and: { value.isString.not }
            and: { value.any({ |v| ~erroneusJsonHasObject.value(v) }) }
    }
};

~erroneusJsonEncode = { |value, indent = ""|
    var inner, keys;
    inner = indent ++ "  ";
    case
    { value.isNil } { "null" }
    { value === true } { "true" }
    { value === false } { "false" }
    { value.isKindOf(Integer) } { value.asString }
    { value.isKindOf(Float) } {
        if(value.isNaN or: { value.abs == inf }, { "null" }, { value.asString })
    }
    { value.isString or: { value.isKindOf(Symbol) } } { ~erroneusJsonQuote.value(value.asString) }
    { value.isKindOf(Dictionary) } {
        // format and version lead so a reader sees them first.
        keys = value.keys.asArray.sort({ |a, b|
            var ra = [\format, \version].indexOf(a.asSymbol) ? 2, rb = [\format, \version].indexOf(b.asSymbol) ? 2;
            if(ra != rb, { ra < rb }, { a.asString <= b.asString })
        });
        if(keys.isEmpty, { "{}" }, {
            "{\n" ++ keys.collect({ |k|
                inner ++ ~erroneusJsonQuote.value(k.asString) ++ ": "
                    ++ ~erroneusJsonEncode.value(value[k], inner)
            }).join(",\n") ++ "\n" ++ indent ++ "}"
        })
    }
    { value.isKindOf(SequenceableCollection) } {
        case
        { value.isEmpty } { "[]" }
        { ~erroneusJsonHasObject.value(value) } {
            "[\n" ++ value.collect({ |v| inner ++ ~erroneusJsonEncode.value(v, inner) }).join(",\n")
                ++ "\n" ++ indent ++ "]"
        }
        { "[" ++ value.collect({ |v| ~erroneusJsonEncode.value(v, inner) }).join(", ") ++ "]" }
    }
    { Error("Cannot write a " ++ value.class.name ++ " to a project file").throw };
};

// ---- Reading values -----------------------------------------------------------
// String.parseJSON returns numbers and booleans as strings. These readers accept
// either those strings or real values, so the captured state and a parsed file
// go through the same normalization. Out-of-range values are clamped; missing or
// unreadable ones take the default.
~erroneusProjGet = { |dict, key|
    if(dict.isKindOf(Dictionary), { dict.at(key) ?? { dict.at(key.asString) } }, { nil })
};
~erroneusProjNum = { |value, default, lo, hi|
    var n;
    n = case
    { value.isNumber } { value }
    { value.isString and: { value.size > 0 } and: { "0123456789-+.".includes(value[0]) } } { value.asFloat }
    { nil };
    if(n.isNil or: { n.isNaN }, { default }, { if(lo.notNil, { n.clip(lo, hi) }, { n }) })
};
~erroneusProjFloat = { |value, default, lo, hi|
    ~erroneusProjNum.value(value, default, lo, hi) !? { |n| n.asFloat }
};
~erroneusProjInt = { |value, default, lo = -1e9, hi = 1e9|
    ~erroneusProjNum.value(value, nil) !? { |n| n.clip(lo, hi).round.asInteger } ? default
};
~erroneusProjBool = { |value, default|
    case
    { value === true or: { value == "true" } } { true }
    { value === false or: { value == "false" } } { false }
    { default }
};
~erroneusProjList = { |value|
    if(value.isKindOf(SequenceableCollection) and: { value.isString.not }, { value.asArray }, { [] })
};
~erroneusProjString = { |value|
    if(value.isString and: { value.size > 0 }, { value.asString }, { nil })
};
// A [startFrame, endFrame] pair with end > start, or nil.
~erroneusProjSpan = { |value|
    var pair, a, b;
    pair = ~erroneusProjList.value(value);
    if(pair.size == 2, {
        a = ~erroneusProjInt.value(pair[0], nil, 0);
        b = ~erroneusProjInt.value(pair[1], nil, 0);
        if(a.notNil and: { b.notNil } and: { b > a }, { [a, b] }, { nil })
    }, { nil })
};
~erroneusProjFrames = { |value|
    ~erroneusProjList.value(value).collect({ |f| ~erroneusProjInt.value(f, nil, 0) })
        .reject(_.isNil).asSet.asArray.sort
};
~erroneusProjSpans = { |value|
    ~erroneusProjList.value(value).collect({ |s| ~erroneusProjSpan.value(s) }).reject(_.isNil)
};
// [from, to] frame pairs with from != to (dragged markers).
~erroneusProjPairs = { |value|
    ~erroneusProjList.value(value).collect({ |m|
        var pair = ~erroneusProjList.value(m).collect({ |f| ~erroneusProjInt.value(f, nil, 0) });
        if(pair.size == 2 and: { pair.every(_.notNil) } and: { pair[0] != pair[1] }, { pair }, { nil })
    }).reject(_.isNil)
};

// ---- Normalized project ---------------------------------------------------------
// Turns captured state or a parsed file into one canonical, validated Event.
// See ARCHITECTURE.md (Project files) for the meaning of each field.
~erroneusProjectNormalizeRoll = { |raw|
    var get = { |k| ~erroneusProjGet.value(raw, k) };
    if(raw.isKindOf(Dictionary).not, { nil }, {
        (
            rate: ~erroneusProjFloat.value(get.(\rate), 4.0, 1, 256),
            ramp: ~erroneusProjFloat.value(get.(\ramp), 0.0, -2, 2),
            jitter: ~erroneusProjFloat.value(get.(\jitter), 0.0, 0, 1),
            chance: ~erroneusProjFloat.value(get.(\chance), 1.0, 0, 1),
            decay: ~erroneusProjFloat.value(get.(\decay), 1.0, 0, 4),
            pitch: ~erroneusProjFloat.value(get.(\pitch), 0.0, -24, 24),
            pitchRandom: ~erroneusProjFloat.value(get.(\pitchRandom), 0.0, 0, 1),
            seed: ~erroneusProjInt.value(get.(\seed), 0)
        )
    })
};

~erroneusProjectNormalizeSequence = { |raw|
    var get = { |k| ~erroneusProjGet.value(raw, k) };
    if(raw.isKindOf(Dictionary).not, { nil }, {
        (
            stepDiv: ~erroneusProjFloat.value(get.(\stepDiv), 4.0, 0.25, 64),
            autoLength: ~erroneusProjBool.value(get.(\autoLength), true),
            length: ~erroneusProjInt.value(get.(\length), 16, 1, 1024),
            playing: ~erroneusProjBool.value(get.(\playing), false),
            suppressed: ~erroneusProjSpans.value(get.(\suppressed)),
            steps: ~erroneusProjList.value(get.(\steps)).collect({ |step|
                var kind, span;
                kind = ~erroneusProjGet.value(step, \kind) !? { |k| k.asString.asSymbol };
                span = ~erroneusProjSpan.value(~erroneusProjGet.value(step, \span));
                case
                { kind == \rest } { (kind: \rest, tail: 0.0) }
                { kind == \region and: { span.notNil } } {
                    (
                        kind: \region, span: span,
                        tail: ~erroneusProjFloat.value(~erroneusProjGet.value(step, \tail), 0.0, 0, 64),
                        roll: ~erroneusProjectNormalizeRoll.value(~erroneusProjGet.value(step, \roll))
                    )
                }
                { nil }
            }).reject(_.isNil)
        )
    })
};

// Insert slot (filter, EQ): the selected module and the settings of every
// registered module. An unknown module falls back to the slot's default;
// unknown modules' settings are dropped; stepped values snap to their steps
// and continuous ones are clipped to their range. Files without the slot's
// field load its defaults.
~erroneusProjectNormalizeInsert = { |kind, raw|
    var id, settings, saved;
    id = ~erroneusProjGet.value(raw, \module) !? { |m| m.asString.asSymbol };
    if(~erroneusInsertModule.value(kind, id).isNil, { id = ~erroneusInsertDefaultModuleId.value(kind) });
    saved = ~erroneusProjGet.value(raw, \settings);
    settings = IdentityDictionary.new;
    ~erroneusInsertModules.value(kind).do({ |m|
        var values = IdentityDictionary.new, mine = ~erroneusProjGet.value(saved, m[\id]);
        m[\params].do({ |p|
            values[p[\key]] = ~erroneusInsertSnap.value(p, ~erroneusProjNum.value(~erroneusProjGet.value(mine, p[\key]), p[\default]));
        });
        settings[m[\id]] = values;
    });
    (module: id, settings: settings)
};

// Saved selection sets of a track: name and spans per set, the sets in the
// morph slots A and B (indices into sets, or absent) and the morph position.
~erroneusProjectNormalizeSets = { |raw|
    var get, sets, slot;
    get = { |d, k| ~erroneusProjGet.value(d, k) };
    sets = ~erroneusProjList.value(get.(raw, \sets)).keep(~erroneusWaveformSetMax ? 16).collect({ |s, i|
        (
            name: ~erroneusProjString.value(get.(s, \name)) ?? { "Set " ++ (i + 1) },
            spans: ~erroneusProjSpans.value(get.(s, \spans))
        )
    });
    slot = { |k|
        var i = ~erroneusProjInt.value(get.(raw, k), nil);
        if(i.notNil and: { i >= 0 } and: { i < sets.size }, { i }, { nil })
    };
    (sets: sets, a: slot.(\a), b: slot.(\b), morph: ~erroneusProjFloat.value(get.(raw, \morph), 0.0, 0, 1))
};

~erroneusProjectNormalizeTrack = { |raw, track|
    var get, defaults, sample, playback, onsets, mods, envs, modRanges, params, mode, beats, division;
    get = { |d, k| ~erroneusProjGet.value(d, k) };
    defaults = ~erroneusDefaultParams.value(track);

    sample = get.(raw, \sample);
    sample = if(~erroneusProjString.value(get.(sample, \path)).notNil
        or: { ~erroneusProjString.value(get.(sample, \absolutePath)).notNil }, {
        (
            path: ~erroneusProjString.value(get.(sample, \path)),
            absolutePath: ~erroneusProjString.value(get.(sample, \absolutePath)),
            normalize: ~erroneusProjBool.value(get.(sample, \normalize), true)
        )
    }, { nil });

    params = IdentityDictionary.new;
    ~erroneusParamKeys.do({ |k|
        var range = ~erroneusParamRanges[k];
        params[k] = ~erroneusProjFloat.value(get.(get.(raw, \params), k), defaults[k].asFloat, range[0], range[1]);
    });

    mods = 4.collect({ |slot|
        var m, d, sync;
        m = ~erroneusProjList.value(get.(raw, \mods))[slot];
        d = { |field| defaults[~erroneusModParamName.value(slot, field)] };
        sync = ~erroneusProjInt.value(get.(m, \syncDivision), 0);
        (
            wave: ~erroneusProjInt.value(get.(m, \wave), d.(\wave), 0, 4),
            target: ~erroneusProjInt.value(get.(m, \target), d.(\target), 0, ~erroneusModTargetMax),
            rate: ~erroneusProjFloat.value(get.(m, \rate), d.(\rate).asFloat, 0.03, 20),
            depth: ~erroneusProjFloat.value(get.(m, \depth), d.(\depth).asFloat, 0, 1),
            syncDivision: if(~erroneusModSyncDivisions.includes(sync), sync, 0)
        )
    });

    // Envelopes: a missing or invalid field keeps its default. Times are
    // normalized in the envelope's own unit, so synced times snap to beat steps.
    envs = 4.collect({ |env|
        var e = ~erroneusProjList.value(get.(raw, \envs))[env];
        var out = ();
        var sync = ~erroneusEnvNormalize.value(\sync, ~erroneusProjNum.value(get.(e, \sync), nil))
            ? defaults[~erroneusEnvParamName.value(env, \sync)];
        ~erroneusEnvParamFields.do({ |field|
            out[field] = if(field == \sync, { sync }, {
                ~erroneusEnvNormalize.value(field, ~erroneusProjNum.value(get.(e, field), nil), sync)
                    ? defaults[~erroneusEnvParamName.value(env, field)]
            });
        });
        out
    });

    // Destination ranges, stored by destination key; missing or invalid ones keep their default.
    modRanges = ();
    ~erroneusModDestinations.do({ |d, i|
        modRanges[d[\key]] = ~erroneusModRangeNormalize.value(i + 1,
            ~erroneusProjNum.value(get.(get.(raw, \modRanges), d[\key]), nil)) ? d[\range];
    });

    playback = get.(raw, \playback);
    mode = get.(playback, \mode) !? { |m| m.asString.asSymbol };
    // includes compares by identity, so map a parsed 4.0 back to the list's 4.
    beats = ~erroneusProjNum.value(get.(playback, \beats), 4);
    beats = ~erroneusLoopBeats.detect({ |b| b == beats }) ? 4;
    division = ~erroneusProjInt.value(get.(raw, \grainDivision), 0);

    onsets = get.(raw, \onsets);
    (
        sample: sample,
        eq: ~erroneusProjectNormalizeInsert.value(\eq, get.(raw, \eq)),
        filter: ~erroneusProjectNormalizeInsert.value(\filter, get.(raw, \filter)),
        mute: ~erroneusProjBool.value(get.(raw, \mute), false),
        grainDivision: if(~erroneusClockDivisions.includes(division), division, 0),
        params: params,
        mods: mods,
        envs: envs,
        modRanges: modRanges,
        playback: (
            mode: if(~erroneusProjectModeNames.includes(mode), mode, \free),
            beats: beats,
            rate: ~erroneusProjFloat.value(get.(playback, \rate), 1.0, -2, 2),
            fadeInMs: ~erroneusProjFloat.value(get.(playback, \fadeInMs), 2.0, 0, 50),
            fadeOutMs: ~erroneusProjFloat.value(get.(playback, \fadeOutMs), 2.0, 0, 50),
            snapToOnsets: ~erroneusProjBool.value(get.(playback, \snapToOnsets), false)
        ),
        // Onset edits and sequences describe a particular file.
        onsets: if(sample.notNil, {
            (
                sensitivity: ~erroneusProjFloat.value(get.(onsets, \sensitivity), 0.5, 0, 1),
                added: ~erroneusProjFrames.value(get.(onsets, \added)),
                removed: ~erroneusProjFrames.value(get.(onsets, \removed)),
                moved: ~erroneusProjPairs.value(get.(onsets, \moved)),
                selected: ~erroneusProjSpans.value(get.(onsets, \selected))
            )
        }, { nil }),
        selectionSets: if(sample.notNil, { ~erroneusProjectNormalizeSets.value(get.(raw, \selectionSets)) }, { nil }),
        sequence: if(sample.notNil, { ~erroneusProjectNormalizeSequence.value(get.(raw, \sequence)) }, { nil })
    )
};

~erroneusProjectNormalize = { |raw|
    var transport = ~erroneusProjGet.value(raw, \transport);
    (
        format: ~erroneusProjectFormat,
        version: ~erroneusProjectVersion,
        transport: (
            bpm: ~erroneusProjFloat.value(~erroneusProjGet.value(transport, \bpm), 120.0, 30, 300),
            running: ~erroneusProjBool.value(~erroneusProjGet.value(transport, \running), true),
            metronome: ~erroneusProjFloat.value(~erroneusProjGet.value(transport, \metronome), 0.0, 0, 0.15)
        ),
        tracks: 4.collect({ |t|
            ~erroneusProjectNormalizeTrack.value(~erroneusProjList.value(~erroneusProjGet.value(raw, \tracks))[t], t)
        })
    )
};

// Parse a project file's text. Returns the normalized project, or nil (with a
// warning) for something that is not an Erroneus project of a version we read.
~erroneusProjectDecode = { |text|
    var json, version;
    json = try({ text.asString.parseJSON }, { nil });
    case
    { json.isKindOf(Dictionary).not or: { ~erroneusProjGet.value(json, \format) != ~erroneusProjectFormat } } {
        "Not an Erroneus project file.".warn;
        nil
    }
    {
        version = ~erroneusProjInt.value(~erroneusProjGet.value(json, \version), nil);
        version.isNil or: { version < 1 } or: { version > ~erroneusProjectVersion }
    } {
        ("This project file is format version " ++ ~erroneusProjGet.value(json, \version).asString
            ++ "; this Erroneus reads versions 1 to " ++ ~erroneusProjectVersion ++ ".").warn;
        nil
    }
    { ~erroneusProjectNormalize.value(json) }
};

// ---- Sample paths -----------------------------------------------------------------
// Paths are stored with forward slashes on every platform. Components of an
// absolute path with "." and ".." resolved; the first is the root ("" or "C:").
~erroneusProjectSplitPath = { |path|
    var out = List.new;
    path.asString.standardizePath.absolutePath.tr($\\, $/).split($/).do({ |part, i|
        case
        { i == 0 } { out.add(part) }
        { part.isEmpty or: { part == "." } } { }
        { part == ".." } { if(out.size > 1, { out.pop; }); }
        { out.add(part) };
    });
    out.asArray
};
~erroneusProjectCleanPath = { |path|
    var parts = ~erroneusProjectSplitPath.value(path);
    if(parts.size == 1, { parts[0] ++ "/" }, { parts.join("/") })
};

// Path of a file relative to a folder ("../samples/kick.wav"), or nil when they
// share no root (different drives on Windows).
~erroneusProjectRelativePath = { |path, dir|
    var p, d, n;
    p = ~erroneusProjectSplitPath.value(path);
    d = ~erroneusProjectSplitPath.value(dir);
    if(p[0] != d[0], { nil }, {
        n = 0;
        while({ n < d.size and: { n < (p.size - 1) } and: { p[n] == d[n] } }, { n = n + 1; });
        (Array.fill(d.size - n, "..") ++ p.drop(n)).join("/")
    })
};

// The first of the relative path, absolute path or same-named file beside the
// project that exists, or nil.
~erroneusProjectResolveSample = { |sample, dir|
    var candidates;
    candidates = List.new;
    if(sample[\path].notNil, { candidates.add(dir +/+ sample[\path]); });
    if(sample[\absolutePath].notNil, { candidates.add(sample[\absolutePath]); });
    [sample[\path], sample[\absolutePath]].do({ |p|
        if(p.notNil, { candidates.add(dir +/+ p.tr($\\, $/).split($/).last); });
    });
    candidates.collect({ |c| ~erroneusProjectCleanPath.value(c) }).detect({ |c| File.exists(c) })
};

// ---- Capture ------------------------------------------------------------------------
// The live state as a raw project; ~erroneusProjectNormalize makes it canonical.
// dir is the folder the project file is written to (for relative sample paths).
~erroneusProjectCapture = { |dir|
    (
        transport: (bpm: ~erroneusBPM, running: ~erroneusClockRunning == 1, metronome: ~erroneusMetronomeLevel ? 0),
        tracks: 4.collect({ |t|
            var path, loaded, entry, seq, params, spans;
            path = ~erroneusSamplePaths !? { |a| a[t] };
            loaded = path.notNil and: { ~erroneusSampleStatus.notNil } and: {
                ~erroneusSampleStatus[t].asString.beginsWith("Sample:")
            };
            entry = if(loaded and: { ~erroneusWaveforms.notNil }, { ~erroneusWaveforms[t] });
            if(entry.notNil and: { entry[\status] != \ready or: { entry[\path] != path.asString } }, { entry = nil; });
            seq = if(loaded and: { ~erroneusSequences.notNil }, { ~erroneusSequences[t] });
            params = ~erroneusTrackParams[t];
            (
                sample: if(loaded, {
                    (
                        path: ~erroneusProjectRelativePath.value(path, dir),
                        absolutePath: ~erroneusProjectCleanPath.value(path),
                        normalize: (~erroneusSampleNormalized !? { |a| a[t] }) ? true
                    )
                }),
                mute: (~erroneusTrackMutes !? { |a| a[t] }) == 1,
                eq: ~erroneusInsertStates !? { |d| d[\eq][t] },
                filter: ~erroneusInsertStates !? { |d| d[\filter][t] },
                grainDivision: (~erroneusTrackDivisions !? { |a| a[t] }) ? 0,
                params: params,
                mods: 4.collect({ |slot|
                    var m = ();
                    ~erroneusModParamFields.do({ |f| m[f] = params[~erroneusModParamName.value(slot, f)]; });
                    m
                }),
                modRanges: ~erroneusModDestinations.collect({ |d, i|
                    [d[\key], params[~erroneusModRangeName.value(i + 1)]]
                }).flatten.asEvent,
                envs: 4.collect({ |env|
                    var e = ();
                    ~erroneusEnvParamFields.do({ |f| e[f] = params[~erroneusEnvParamName.value(env, f)]; });
                    e
                }),
                playback: (
                    mode: ~erroneusProjectModeNames[(~erroneusPlaybackModes !? { |a| a[t] }) ? 0],
                    beats: (~erroneusPlaybackBeats !? { |a| a[t] }) ? 4,
                    rate: (~erroneusDirectRates !? { |a| a[t] }) ? 1,
                    fadeInMs: (~erroneusEdgeFades !? { |a| a[t][0] }) ? 2,
                    fadeOutMs: (~erroneusEdgeFades !? { |a| a[t][1] }) ? 2,
                    snapToOnsets: (~erroneusSnapOnsets !? { |a| a[t] }) ? false
                ),
                // An analysis still running when saving keeps its defaults.
                onsets: entry !? {
                    (
                        sensitivity: entry[\sensitivity],
                        added: entry[\added], removed: entry[\removed], moved: entry[\moves],
                        selected: entry[\selected].collect({ |i| ~erroneusWaveformRegion.value(entry, i) })
                    )
                },
                selectionSets: entry !? {
                    var sets = entry[\sets] ? Array.new;
                    (
                        sets: sets.collect({ |set| (name: set[\name], spans: set[\spans]) }),
                        a: sets.detectIndex({ |set| set[\id] == entry[\setA] }),
                        b: sets.detectIndex({ |set| set[\id] == entry[\setB] }),
                        morph: entry[\morph] ? 0
                    )
                },
                sequence: seq !? {
                    (
                        stepDiv: seq[\stepDiv], autoLength: seq[\autoLength], length: seq[\length],
                        playing: seq[\playing] == true, suppressed: seq[\suppressed],
                        steps: seq[\steps].collect({ |s|
                            (kind: s[\kind], span: s[\span], tail: s[\tail], roll: s[\repeat])
                        })
                    )
                }
            )
        })
    )
};

// ---- Restore helpers (no server needed) ----------------------------------------------
// Apply saved onset edits and selection to a ready waveform entry. Detection is
// deterministic, so the same file at the same sensitivity finds the same onsets.
// Returns the number of saved selected regions that no longer exist.
~erroneusProjectRestoreOnsets = { |entry, onsets|
    var bounds, indices, missing;
    entry[\sensitivity] = onsets[\sensitivity];
    entry[\added] = onsets[\added].copy;
    entry[\removed] = onsets[\removed].copy;
    entry[\moves] = onsets[\moved].collect(_.copy);
    ~erroneusWaveformRecompute.value(entry);
    bounds = ~erroneusWaveformBoundaries.value(entry);
    indices = onsets[\selected].collect({ |span|
        (bounds.size - 1).collect({ |i| i }).detect({ |i| (bounds[i] == span[0]) and: { bounds[i + 1] == span[1] } })
    });
    missing = indices.count(_.isNil);
    entry[\selected] = indices.reject(_.isNil).asSet.asArray.sort;
    entry[\anchor] = nil;
    missing
};

// Replace a ready entry's selection sets with saved ones. The selection itself
// is restored from onsets.selected, so the morph is not re-applied here.
~erroneusProjectRestoreSets = { |entry, data|
    var sets, slotId;
    data = data ? (sets: [], morph: 0);
    sets = data[\sets].collect({ |set, i| (id: i, name: set[\name], spans: set[\spans].collect(_.copy)) });
    slotId = { |i| if(i.notNil, { sets[i] !? { |set| set[\id] } }, { nil }) };
    entry[\sets] = sets;
    entry[\nextSetId] = sets.size;
    entry[\setA] = slotId.(data[\a]);
    entry[\setB] = slotId.(data[\b]);
    entry[\morph] = data[\morph] ? 0;
    entry
};

// A fresh sequence model (no undo history) for a track from saved data.
~erroneusProjectRestoreSequence = { |track, data|
    var seq;
    seq = ~erroneusSeqNew.value.put(\track, track);
    seq[\stepDiv] = data[\stepDiv];
    seq[\autoLength] = data[\autoLength];
    seq[\length] = data[\length];
    seq[\suppressed] = data[\suppressed].collect(_.copy);
    seq[\steps] = data[\steps].collect({ |st|
        var step = ~erroneusSeqMakeStep.value(seq, st[\kind], st[\span] !? { |s| s.copy });
        step[\tail] = st[\tail];
        step[\repeat] = st[\roll] !? { |r| r.copy };
        step
    });
    ~erroneusSequences[track] = seq;
    seq
};

~erroneusProjectEngineReady = {
    ~erroneusTracks.notNil and: { ~erroneusTracks.size == 4 } and: { ~erroneusSamplePaths.notNil }
};

~erroneusProjectRefreshPanels = {
    {
        if(~erroneusMainWindow.notNil, { ~erroneusMainRefresh.value; ~erroneusMainRefreshTransport.value; });
        if(~erroneusGuiWindow.notNil, { ~erroneusGuiRefresh.value; ~erroneusGuiRefreshTransport.value; });
        if(~erroneusModWindow.notNil, { ~erroneusModRefresh.value; });
        if(~erroneusSeqGuiRefresh.notNil, { ~erroneusSeqGuiRefresh.value; });
        if(~erroneusMainRefreshTitle.notNil, { ~erroneusMainRefreshTitle.value; });
    }.defer;
    ~erroneusSampleNotify.value;
};

// Settings that need no sample: parameters, modulators, mute, grain sync,
// playback mode/rate/fades. Panel caches are updated so open windows agree.
~erroneusProjectApplyTrackSettings = { |t, track|
    var pb = track[\playback];
    ~erroneusParamKeys.do({ |k| ~erroneusSetParam.value(t, k, track[\params][k]); });
    track[\mods].do({ |m, slot|
        ~erroneusModParamFields.do({ |f| ~erroneusSetParam.value(t, ~erroneusModParamName.value(slot, f), m[f]); });
        if(~erroneusModStates.notNil, {
            [\wave, \target, \rate, \depth].do({ |f| ~erroneusModStates[t][slot][f] = m[f]; });
        });
    });
    ~erroneusModDestinations.do({ |d, i|
        ~erroneusSetParam.value(t, ~erroneusModRangeName.value(i + 1), track[\modRanges][d[\key]]);
    });
    track[\envs].do({ |e, env|
        ~erroneusEnvParamFields.do({ |f| ~erroneusSetParam.value(t, ~erroneusEnvParamName.value(env, f), e[f]); });
    });
    [~erroneusMainValues, ~erroneusGuiValues].do({ |cache|
        if(cache.notNil, { ~erroneusParamKeys.do({ |k| cache[t][k] = track[\params][k]; }); });
    });
    ~erroneusInsertKinds.do({ |kind|
        track[kind][\settings].keysValuesDo({ |id, values|
            values.keysValuesDo({ |key, value| ~erroneusSetInsertParam.value(kind, t, key, value, id); });
        });
        ~erroneusSetInsertModule.value(kind, t, track[kind][\module]);
    });
    ~erroneusSetTrackMute.value(t, track[\mute].binaryValue);
    ~erroneusSetTrackDivision.value(t, track[\grainDivision]);
    ~erroneusSetSamplePlayback.value(t, ~erroneusProjectModeNames.indexOf(pb[\mode]), pb[\beats]);
    ~erroneusSetDirectRate.value(t, pb[\rate]);
    ~erroneusSetEdgeFade.value(t, pb[\fadeInMs], pb[\fadeOutMs]);
    if(~erroneusSnapOnsets.isNil, { ~erroneusSnapOnsets = Array.fill(4, false); });
    ~erroneusSnapOnsets[t] = pb[\snapToOnsets];
};

// ---- Save and load -----------------------------------------------------------------------
~erroneusProjectWithExtension = { |path|
    path = path.asString.standardizePath;
    if(path.splitext[1].isNil, { path ++ "." ++ ~erroneusProjectExtension }, { path })
};

// Write the current state. Returns the path written, or nil.
~erroneusSaveProject = { |path|
    var project, text, file, written;
    if(~erroneusProjectEngineReady.value.not, {
        "Start Erroneus before saving a project.".warn;
        nil
    }, {
        path = ~erroneusProjectCleanPath.value(~erroneusProjectWithExtension.value(path));
        4.do({ |t|
            if(~erroneusSampleStatus[t].asString.beginsWith("Loading"), {
                ("Track " ++ (t + 1) ++ " is still loading its sample; the project records it as empty.").warn;
            });
        });
        project = ~erroneusProjectNormalize.value(~erroneusProjectCapture.value(path.dirname));
        text = ~erroneusJsonEncode.value(project) ++ "\n";
        if(~erroneusProjectDecode.value(text).isNil, {
            "Project was not saved: it did not read back correctly.".warn;
            nil
        }, {
            file = File(path, "w");
            if(file.isOpen.not, {
                ("Cannot write project file: " ++ path).warn;
                nil
            }, {
                written = try({ file.write(text); true }, { false });
                file.close;
                if(written, {
                    ~erroneusProjectPath = path;
                    ~erroneusAutosaveReset.value;
                    ("Project saved: " ++ path).postln;
                    path
                }, {
                    ("Could not write project file: " ++ path).warn;
                    nil
                })
            })
        })
    })
};

// Replace the current state with a project file's. Loading is asynchronous:
// samples load, onset analysis runs, then markers, selections and sequences are
// restored. done receives the list of warnings (empty when everything loaded),
// or nil if the file could not be read. A later load cancels an earlier one.
~erroneusLoadProject = { |path, done|
    var text, project;
    path = ~erroneusProjectCleanPath.value(path);
    case
    { ~erroneusProjectEngineReady.value.not } { "Start Erroneus before loading a project.".warn; done.value(nil); }
    { File.exists(path).not } { ("Project file not found: " ++ path).warn; done.value(nil); }
    {
        text = File.use(path, "r", { |f| f.readAllString });
        project = ~erroneusProjectDecode.value(text);
        if(project.isNil, { done.value(nil); }, {
            ~erroneusProjectApply.value(project, path.dirname, path, done);
        });
    };
};

~erroneusProjectApply = { |project, dir, label, done|
    var token, session, warnings, warn, alive;
    token = ~erroneusProjectToken = (~erroneusProjectToken ? 0) + 1;
    session = ~erroneusSampleSession;
    warnings = List.new;
    warn = { |msg| warnings.add(msg); msg.warn; };
    alive = {
        (token == ~erroneusProjectToken) and: { session == ~erroneusSampleSession }
            and: { ~erroneusProjectEngineReady.value }
    };
    ~erroneusProjectLoading = token;
    Routine({
        var tracks, wanted, results, expected, unloaded;
        tracks = project[\tracks];
        // Sequences belong to the old samples; stop and forget them first.
        4.do({ |t|
            if(~erroneusSeqSetPlaying.notNil, { ~erroneusSeqSetPlaying.value(t, false); });
            if(~erroneusSequences.notNil, { ~erroneusSequences[t] = nil; });
        });
        ~erroneusSetTempo.value(project[\transport][\bpm]);
        ~erroneusSetClockRunning.value(project[\transport][\running].binaryValue);
        ~erroneusSetMetronome.value(project[\transport][\metronome]);
        4.do({ |t| ~erroneusProjectApplyTrackSettings.value(t, tracks[t]); });
        ~erroneusProjectRefreshPanels.value;

        // Keep a sample that is already loaded the same way; otherwise unload,
        // and let retired buffers leave the memory budget before loading.
        wanted = tracks.collect({ |track, t|
            var sample = track[\sample], found;
            if(sample.notNil, {
                found = ~erroneusProjectResolveSample.value(sample, dir);
                if(found.isNil, {
                    warn.("Track " ++ (t + 1) ++ ": sample not found: " ++ (sample[\path] ? sample[\absolutePath]));
                });
            });
            found
        });
        unloaded = false;
        results = Array.fill(4, nil);
        4.do({ |t|
            var current = ~erroneusSamplePaths[t];
            if(wanted[t].notNil and: { current.notNil }
                and: { ~erroneusProjectCleanPath.value(current) == wanted[t] }
                and: { ~erroneusSampleStatus[t].asString.beginsWith("Sample:") }
                and: { ~erroneusSampleNormalized[t] == tracks[t][\sample][\normalize] }, {
                results[t] = true;
            }, {
                if(current.notNil or: { ~erroneusSampleStatus[t].asString.beginsWith("Loading") }, {
                    ~erroneusUnloadSample.value(t);
                    unloaded = true;
                });
            });
        });
        if(unloaded, {
            var start = Main.elapsedTime;
            while({ (~erroneusSampleFreesPending ? 0) > 0 and: { (Main.elapsedTime - start) < 15 } }, { 0.05.wait; });
        });
        if(alive.value, {
            4.do({ |t|
                if(wanted[t].notNil and: { results[t].isNil }, {
                    ~erroneusLoadSample.value(t, wanted[t], tracks[t][\sample][\normalize], { |ok| results[t] = ok; });
                });
            });
            while({ alive.value and: { (0..3).any({ |t| wanted[t].notNil and: { results[t].isNil } }) } }, { 0.05.wait; });
        });

        // Wait for each loaded sample's onset analysis, then restore its markers,
        // selection (which drives direct playback) and sequence.
        if(alive.value and: { ~erroneusWaveformSync.notNil }, {
            4.do({ |t|
                if(wanted[t].notNil and: { results[t] == false }, {
                    warn.("Track " ++ (t + 1) ++ ": could not load " ++ wanted[t]);
                });
            });
            expected = Array.fill(4, { |t|
                if(results[t] == true, {
                    [~erroneusSampleSession, ~erroneusSampleGeneration[t], ~erroneusSamplePaths[t]]
                })
            });
            ~erroneusWaveformSync.value;
            while({
                alive.value and: {
                    (0..3).any({ |t|
                        var entry = ~erroneusWaveforms[t];
                        expected[t].notNil and: { entry.notNil } and: { entry[\key] == expected[t] }
                            and: { entry[\status] == \analyzing }
                    })
                }
            }, { 0.1.wait; });
            if(alive.value, {
                4.do({ |t|
                    var entry, track, missing, seq;
                    entry = ~erroneusWaveforms[t];
                    track = tracks[t];
                    if(expected[t].notNil, {
                        if(entry.isNil or: { entry[\key] != expected[t] } or: { entry[\status] != \ready }, {
                            warn.("Track " ++ (t + 1) ++ ": onset analysis did not finish; markers, selection and sequence were not restored.");
                        }, {
                            missing = ~erroneusProjectRestoreOnsets.value(entry, track[\onsets]);
                            if(missing > 0, {
                                warn.("Track " ++ (t + 1) ++ ": " ++ missing ++ " selected region(s) no longer match the file.");
                            });
                            ~erroneusProjectRestoreSets.value(entry, track[\selectionSets]);
                            ~erroneusRegionPush.value(t);
                            if(track[\playback][\snapToOnsets] and: { ~erroneusApplySnap.notNil } and: { ~erroneusMainValues.notNil }, {
                                ~erroneusApplySnap.value(t);
                            });
                            if(track[\sequence].notNil, {
                                seq = ~erroneusProjectRestoreSequence.value(t, track[\sequence]);
                                if(track[\sequence][\playing], {
                                    ~erroneusSeqSetPlaying.value(t, true);
                                }, {
                                    ~erroneusSeqPush.value(t);
                                });
                            });
                            ~erroneusWaveformChanged.value(t);
                        });
                    });
                });
            });
        }, {
            if(alive.value, { warn.("Onset analysis is not loaded; markers, selections and sequences were not restored."); });
        });

        if(token == ~erroneusProjectToken, {
            ~erroneusProjectLoading = nil;
            if(alive.value.not, {
                warn.("Project load was interrupted (engine stopped or another project loaded).");
            }, {
                ~erroneusProjectPath = label;
                ~erroneusAutosaveReset.value;
                ~erroneusProjectRefreshPanels.value;
                ("Project loaded: " ++ label ++ if(warnings.size > 0, {
                    " (" ++ warnings.size ++ " warning" ++ if(warnings.size == 1, "", "s") ++ ")"
                }, { "" })).postln;
            });
            done.value(warnings.asArray);
        });
    }).play(AppClock);
};

// ---- Autosave ----------------------------------------------------------------------------
// Crash recovery. Every ~erroneusAutosaveInterval seconds, if the project has
// changed since the engine started or since the last save or open, the whole
// state is written to this session's file in ~erroneusAutosaveDir. Autosave
// never writes your own project file: Save... does that. The newest
// ~erroneusAutosaveKeep files are kept; older ones are deleted.
//   ~erroneusAutosaveEnabled = false;          // turn it off
//   ~erroneusAutosaveList.value;               // autosave files, newest first
//   ~erroneusRecoverAutosave.value(path);      // open one, as an unsaved project
~erroneusAutosaveDir = ~erroneusAutosaveDir ? (Platform.userAppSupportDir +/+ "erroneus-autosave");
~erroneusAutosaveInterval = ~erroneusAutosaveInterval ? 30;
~erroneusAutosaveKeep = ~erroneusAutosaveKeep ? 20;
~erroneusAutosaveEnabled = ~erroneusAutosaveEnabled ? true;

~erroneusAutosaveText = { |dir|
    ~erroneusJsonEncode.value(~erroneusProjectNormalize.value(~erroneusProjectCapture.value(dir))) ++ "\n"
};

// A half-finished state is not worth saving: wait for project loads, sample
// loads and onset analysis to finish.
~erroneusAutosaveBusy = {
    (~erroneusProjectLoading.notNil and: { ~erroneusProjectLoading == ~erroneusProjectToken })
    or: { (0..3).any({ |t| ~erroneusSampleStatus[t].asString.beginsWith("Loading") }) }
    or: { ~erroneusWaveforms.notNil and: {
        (0..3).any({ |t| ~erroneusWaveforms[t] !? { |e| e[\status] == \analyzing } ? false })
    } }
};

// Forget the current autosave file and take the present state as unchanged.
// Called when the engine starts and after a project is saved or opened, so
// the next change starts a new file.
~erroneusAutosaveReset = {
    ~erroneusAutosaveFile = nil;
    ~erroneusAutosaveBaseline = if(~erroneusProjectEngineReady.value, {
        ~erroneusAutosaveText.value(~erroneusAutosaveDir)
    });
    ~erroneusAutosaveSession = ~erroneusSampleSession;
};

~erroneusAutosaveList = {
    (~erroneusAutosaveDir +/+ ("*." ++ ~erroneusProjectExtension)).pathMatch.sort.reverse
};

~erroneusAutosavePrune = {
    ~erroneusAutosaveList.value.drop(~erroneusAutosaveKeep.max(1)).do({ |path|
        if(path != ~erroneusAutosaveFile, { try({ File.delete(path) }); });
    });
};

// Write now if anything changed. Returns the file written, or nil.
~erroneusAutosaveNow = {
    var text, name, file, written = false;
    if(~erroneusAutosaveEnabled == true and: { ~erroneusProjectEngineReady.value }, {
        if(~erroneusAutosaveSession != ~erroneusSampleSession, { ~erroneusAutosaveReset.value; });
        if(~erroneusAutosaveBusy.value.not, {
            text = ~erroneusAutosaveText.value(~erroneusAutosaveDir);
            if(text != ~erroneusAutosaveBaseline and: { ~erroneusProjectDecode.value(text).notNil }, {
                if(~erroneusAutosaveFile.isNil, {
                    File.mkdir(~erroneusAutosaveDir);
                    name = if(~erroneusProjectPath.notNil, {
                        PathName(~erroneusProjectPath).fileNameWithoutExtension
                    }, { "untitled" });
                    ~erroneusAutosaveFile = ~erroneusAutosaveDir +/+ (Date.localtime.stamp ++ "-" ++ name
                        ++ "." ++ ~erroneusProjectExtension);
                });
                file = File(~erroneusAutosaveFile, "w");
                if(file.isOpen, {
                    written = try({ file.write(text); true }, { false });
                    file.close;
                });
                if(written, {
                    ~erroneusAutosaveBaseline = text;
                    ~erroneusAutosavePrune.value;
                }, {
                    ("Autosave could not write " ++ ~erroneusAutosaveFile).warn;
                });
            });
        });
    });
    if(written, { ~erroneusAutosaveFile })
};

// Open an autosave. It loads as an unsaved project: use Save... to keep it.
~erroneusRecoverAutosave = { |path, done|
    ~erroneusLoadProject.value(path, { |warnings|
        if(warnings.notNil, {
            ~erroneusProjectPath = nil;
            ~erroneusProjectRefreshPanels.value;
            ("Recovered " ++ path ++ ". It is not saved as a project yet: use Save... to keep it.").postln;
        });
        done.value(warnings);
    });
};

SkipJack.stop("erroneusAutosave");
SkipJack({ ~erroneusAutosaveNow.value; }, { ~erroneusAutosaveInterval.max(5) }, false, "erroneusAutosave");
if(~erroneusAutosaveDidAnnounce.isNil and: { ~erroneusAutosaveList.value.notEmpty }, {
    ~erroneusAutosaveDidAnnounce = true;
    ("Erroneus autosaves are in " ++ ~erroneusAutosaveDir ++ " (Recover... in the main panel opens one).").postln;
});
)
