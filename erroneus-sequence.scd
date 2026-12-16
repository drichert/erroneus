// Erroneus: per-track step sequence built from selected waveform regions.
// Pure sclang data model (no server, no GUI). The sequence window and the
// engine playback layer on top of this; the test suite evaluates it directly.
//
// ~erroneusSequences[track] holds an Event:
//   steps        Array of step Events, in play order
//   suppressed   spans the user deleted while still selected; sync won't re-add them
//   stepDiv      steps per beat (1 = quarter, 2 = eighth, 4 = sixteenth ...)
//   autoLength   true: sequence length follows the step count
//   length       fixed length in steps (used when autoLength is false)
//   undo, redo   stacks of snapshots (one per user action)
//
// A step Event:
//   id      stable integer, survives moves and edits
//   kind    \region | \rest
//   span    [startFrame, endFrame] for regions (the region's identity)
//   tail    0 = stop at the region end; > 0 = keep playing past it for this many
//           steps' worth of time (clamped by the next step starting)
//   repeat  nil, or a roll Event (see ~erroneusSeqRollHits)
//
// Region identity is the span, not the index: indices change whenever onset
// sensitivity changes, spans are what the audio actually plays.

(
~erroneusSequences = Array.fill(4, { nil });

~erroneusSeqNew = {
    (
        steps: Array.new, suppressed: Array.new,
        stepDiv: 4, autoLength: true, length: 16,
        undo: List.new, redo: List.new, nextId: 0
    )
};

// Called after every change to a track's sequence (edit, undo, redo). The
// engine layer below installs a push to the server; headless tests leave it nil.
// Pushes are debounced per track so a slider drag uploads once, not per tick.
~erroneusSeqPushPending = Array.fill(4, false);
~erroneusSeqNotify = { |seq|
    var track;
    track = seq[\track];
    if(track.notNil, {
        if(~erroneusSeqPushPending[track].not, {
            ~erroneusSeqPushPending[track] = true;
            SystemClock.sched(0.06, {
                ~erroneusSeqPushPending[track] = false;
                if(~erroneusSeqPush.notNil, { ~erroneusSeqPush.value(track); });
                nil
            });
        });
        if(~erroneusSeqGuiRefresh.notNil, { { ~erroneusSeqGuiRefresh.value; }.defer; });
    });
};

~erroneusSeqFor = { |track|
    if(~erroneusSequences[track].isNil, {
        ~erroneusSequences[track] = ~erroneusSeqNew.value.put(\track, track);
    });
    ~erroneusSequences[track]
};

~erroneusSeqUndoDepth = 100;

// Spans are Arrays, and Array.includes compares by identity, so compare by value.
~erroneusSeqSpanIn = { |list, span| list.any({ |x| x == span }) };

// Snapshots copy only the editable content; step Events are copied so later
// edits cannot reach into history.
~erroneusSeqSnapshot = { |seq|
    (
        steps: seq[\steps].collect({ |s| s.copy.put(\repeat, s[\repeat].copy) }),
        suppressed: seq[\suppressed].copy,
        stepDiv: seq[\stepDiv], autoLength: seq[\autoLength], length: seq[\length]
    )
};

~erroneusSeqRestore = { |seq, snap|
    [\steps, \suppressed, \stepDiv, \autoLength, \length].do({ |k| seq[k] = snap[k]; });
    seq
};

// Every edit goes through here so it becomes exactly one undo step. The body
// returns false when it changed nothing, which records no history.
// A non-nil key merges consecutive edits with the same key (within a second)
// into one undo step, so dragging a slider is one undo, not hundreds.
~erroneusSeqEdit = { |seq, body, key = nil|
    var before, changed, merge;
    before = ~erroneusSeqSnapshot.value(seq);
    merge = key.notNil and: { key == seq[\lastKey] }
        and: { (Main.elapsedTime - (seq[\lastKeyTime] ? 0)) < 1.0 };
    changed = body.value(seq);
    if(changed != false, {
        if(merge.not, {
            seq[\undo].add(before);
            if(seq[\undo].size > ~erroneusSeqUndoDepth, { seq[\undo].removeAt(0); });
        });
        seq[\lastKey] = key;
        seq[\lastKeyTime] = Main.elapsedTime;
        seq[\redo].clear;
        ~erroneusSeqNotify.value(seq);
    }, {
        ~erroneusSeqRestore.value(seq, before);
    });
    seq
};

~erroneusSeqUndo = { |seq|
    seq[\lastKey] = nil;
    if(seq[\undo].size > 0, {
        seq[\redo].add(~erroneusSeqSnapshot.value(seq));
        ~erroneusSeqRestore.value(seq, seq[\undo].pop);
        ~erroneusSeqNotify.value(seq);
    });
    seq
};

~erroneusSeqRedo = { |seq|
    seq[\lastKey] = nil;
    if(seq[\redo].size > 0, {
        seq[\undo].add(~erroneusSeqSnapshot.value(seq));
        ~erroneusSeqRestore.value(seq, seq[\redo].pop);
        ~erroneusSeqNotify.value(seq);
    });
    seq
};

~erroneusSeqMakeStep = { |seq, kind, span = nil|
    var id;
    id = seq[\nextId];
    seq[\nextId] = id + 1;
    (id: id, kind: kind, span: span, tail: 0, repeat: nil)
};

~erroneusSeqIndexOf = { |seq, id|
    seq[\steps].detectIndex({ |s| s[\id] == id })
};

~erroneusSeqHasSpan = { |seq, span|
    seq[\steps].any({ |s| (s[\kind] == \region) and: { s[\span] == span } })
};

// Insert a region step next to its time neighbours already in the sequence:
// after the last occurrence of the nearest earlier region, else before the
// first occurrence of the nearest later one, else at the end.
~erroneusSeqInsertRegion = { |q, sp|
    var regions, preds, succs, at, ref;
    regions = q[\steps].select({ |s| s[\kind] == \region });
    preds = regions.select({ |s| s[\span][0] < sp[0] });
    succs = regions.select({ |s| s[\span][0] > sp[0] });
    at = case
    { preds.size > 0 } {
        ref = preds.maxItem({ |s| s[\span][0] })[\span];
        q[\steps].collect({ |s, i| if(s[\span] == ref, { i }, { -1 }) }).maxItem + 1
    }
    { succs.size > 0 } {
        ref = succs.minItem({ |s| s[\span][0] })[\span];
        q[\steps].detectIndex({ |s| s[\span] == ref })
    }
    { q[\steps].size };
    q[\steps] = q[\steps].insert(at, ~erroneusSeqMakeStep.value(q, \region, sp));
};

// Reconcile the sequence with the current selection (spans in file order).
// One undo step. Removes steps of deselected regions, forgets suppressions of
// deselected regions, and inserts newly selected regions next to their time
// neighbours that are already sequenced. Manual order, rests and duplicates of
// regions that stay selected are left alone.
~erroneusSeqSync = { |seq, spans|
    ~erroneusSeqEdit.value(seq, { |q|
        var before, newSpans;
        before = q[\steps].size + q[\suppressed].size;
        q[\steps] = q[\steps].reject({ |s| (s[\kind] == \region) and: { ~erroneusSeqSpanIn.value(spans, s[\span]).not } });
        q[\suppressed] = q[\suppressed].select({ |sp| ~erroneusSeqSpanIn.value(spans, sp) });
        newSpans = spans.reject({ |sp| ~erroneusSeqHasSpan.value(q, sp) or: { ~erroneusSeqSpanIn.value(q[\suppressed], sp) } });
        newSpans.sort({ |a, b| a[0] <= b[0] }).do({ |sp| ~erroneusSeqInsertRegion.value(q, sp) });
        // Report a change only if the step list or suppression set differs.
        (q[\steps].size + q[\suppressed].size != before) or: { newSpans.size > 0 }
    })
};

~erroneusSeqInsertRest = { |seq, index = nil|
    ~erroneusSeqEdit.value(seq, { |q|
        var i;
        i = (index ? q[\steps].size).clip(0, q[\steps].size);
        q[\steps] = q[\steps].insert(i, ~erroneusSeqMakeStep.value(q, \rest));
        true
    })
};

// Deleting the last step of a region that is still selected suppresses it, so
// the next selection sync does not bring it straight back.
~erroneusSeqDelete = { |seq, id|
    ~erroneusSeqEdit.value(seq, { |q|
        var i, step;
        i = ~erroneusSeqIndexOf.value(q, id);
        if(i.isNil, { false }, {
            step = q[\steps][i];
            q[\steps] = q[\steps].reject({ |s| s[\id] == id });
            if((step[\kind] == \region) and: { ~erroneusSeqHasSpan.value(q, step[\span]).not }, {
                q[\suppressed] = q[\suppressed] ++ [step[\span]];
            });
            true
        })
    })
};

// Put suppressed regions back, in time order, via the normal sync insertion.
~erroneusSeqRestoreSuppressed = { |seq|
    ~erroneusSeqEdit.value(seq, { |q|
        var spans;
        spans = q[\suppressed];
        if(spans.size == 0, { false }, {
            q[\suppressed] = Array.new;
            spans.sort({ |a, b| a[0] <= b[0] }).do({ |sp| ~erroneusSeqInsertRegion.value(q, sp) });
            true
        })
    })
};

// Copy of a step placed directly after it (same region, tail, repeat; new id).
~erroneusSeqDuplicate = { |seq, id|
    ~erroneusSeqEdit.value(seq, { |q|
        var i, copy;
        i = ~erroneusSeqIndexOf.value(q, id);
        if(i.isNil, { false }, {
            copy = q[\steps][i].copy.put(\repeat, q[\steps][i][\repeat].copy);
            copy[\id] = q[\nextId];
            q[\nextId] = q[\nextId] + 1;
            q[\steps] = q[\steps].insert(i + 1, copy);
            true
        })
    })
};

// Move a step so it ends up at toIndex in the resulting order.
~erroneusSeqMove = { |seq, id, toIndex|
    ~erroneusSeqEdit.value(seq, { |q|
        var from, step, rest, to;
        from = ~erroneusSeqIndexOf.value(q, id);
        if(from.isNil, { false }, {
            step = q[\steps][from];
            rest = q[\steps].reject({ |s| s[\id] == id });
            to = toIndex.clip(0, rest.size);
            if(to == from, { false }, {
                q[\steps] = rest.insert(to, step);
                true
            })
        })
    })
};

~erroneusSeqSetStep = { |seq, id, key, value, merge = false|
    ~erroneusSeqEdit.value(seq, { |q|
        var i;
        i = ~erroneusSeqIndexOf.value(q, id);
        if(i.isNil or: { q[\steps][i][key] == value }, { false }, {
            q[\steps][i][key] = value;
            true
        })
    }, if(merge, { (key ++ id.asString).asSymbol }, { nil }))
};

~erroneusSeqSetTail = { |seq, id, tail, merge = false|
    ~erroneusSeqSetStep.value(seq, id, \tail, tail.max(0), merge)
};

~erroneusSeqSetRepeat = { |seq, id, roll, merge = false|
    ~erroneusSeqSetStep.value(seq, id, \repeat, roll, merge)
};

~erroneusSeqSetSetting = { |seq, key, value|
    ~erroneusSeqEdit.value(seq, { |q|
        if(q[key] == value, { false }, { q[key] = value; true })
    })
};

~erroneusSeqSetStepDiv = { |seq, div| ~erroneusSeqSetSetting.value(seq, \stepDiv, div.max(0.25)) };
~erroneusSeqSetAutoLength = { |seq, flag| ~erroneusSeqSetSetting.value(seq, \autoLength, flag) };
~erroneusSeqSetLength = { |seq, n| ~erroneusSeqSetSetting.value(seq, \length, n.asInteger.max(1)) };

~erroneusSeqActiveLength = { |seq|
    if(seq[\autoLength], { seq[\steps].size }, { seq[\length] })
};

// ---- Roll (repeat) generator ------------------------------------------------
// A roll Event, all optional:
//   rate     hits per step (may be far above 1 for rolls)       default 4
//   ramp     -2..2; > 0 accelerates through the step, < 0 slows   default 0
//   jitter   0..1 random timing offset, as a fraction of a hit gap default 0
//   chance   0..1 probability each hit sounds                     default 1
//   decay    per-hit amplitude multiplier (0.8 fades, 1.1 swells) default 1
//   pitch    semitone change added per hit (random walk if pitchRandom) default 0
//   pitchRandom 0..1 mixes random +/- pitch into each hit          default 0
//   seed     integer: same seed gives the same roll                default 0
// Returns an Array of (pos: 0..1 within the step, amp, semis).
~erroneusSeqRollHits = { |roll|
    var rate, ramp, jitter, chance, decay, pitch, pitchRandom, seed, n, curve, saved, hits, amp, gap;
    rate = roll[\rate] ? 4; ramp = roll[\ramp] ? 0; jitter = roll[\jitter] ? 0;
    chance = roll[\chance] ? 1; decay = roll[\decay] ? 1; pitch = roll[\pitch] ? 0;
    pitchRandom = roll[\pitchRandom] ? 0; seed = roll[\seed] ? 0;
    n = rate.round.asInteger.clip(1, 256);
    curve = 2 ** ramp;
    gap = 1 / n;
    hits = List.new;
    amp = 1;
    saved = thisThread.randData;
    thisThread.randSeed = seed;
    n.do({ |k|
        var pos, jit, sounds, semis;
        pos = 1 - ((1 - (k / n)) ** curve);
        jit = if(k == 0, { 0 }, { (1.0.rand2) * jitter * gap * 0.5 });
        sounds = (1.0.rand <= chance);
        semis = (pitch * k) + (pitchRandom * 12.0.rand2);
        if(sounds, { hits.add((pos: (pos + jit).clip(0, 0.999), amp: amp, semis: semis)); });
        amp = amp * decay;
    });
    thisThread.randData = saved;
    hits.asArray
};

// Flatten a sequence to the slot list the playback layer consumes. Slots past
// the step list are rests, so a long fixed length pads with silence.
// Each slot: (slot, beat, kind, span, tailBeats, hits) where hits are
// (beat, amp, semis) in beats from the sequence start.
~erroneusSeqCompile = { |seq|
    var len, stepBeats;
    len = ~erroneusSeqActiveLength.value(seq);
    stepBeats = 1 / seq[\stepDiv];
    len.collect({ |i|
        var step, beat, hits, rollHits;
        step = seq[\steps][i];
        beat = i * stepBeats;
        if(step.isNil or: { step[\kind] == \rest }, {
            (slot: i, beat: beat, kind: \rest, span: nil, tailBeats: 0, hits: [])
        }, {
            rollHits = if(step[\repeat].notNil, { ~erroneusSeqRollHits.value(step[\repeat]) }, { [(pos: 0, amp: 1, semis: 0)] });
            hits = rollHits.collect({ |h| (beat: beat + (h[\pos] * stepBeats), amp: h[\amp], semis: h[\semis]) });
            (slot: i, beat: beat, kind: \region, span: step[\span], id: step[\id],
                tailBeats: step[\tail] * stepBeats, hits: hits)
        })
    })
};

// ---- Engine tables --------------------------------------------------------
// The track synth reads two buffers (see the seq block in erroneus-v0.scd):
// ascending hit times, and 8 floats per hit. Row 0 is a silent sentinel at -1
// so the synth always has a "current row" before the first hit.
~erroneusSeqRowCapacity = 1024;
~erroneusSeqRowFloats = 8;

// Returns (times, params, beats, hits). frames converts spans to file fractions.
~erroneusSeqTable = { |seq, frames|
    var slots, stepBeats, beats, hits, times, params, cap;
    cap = ~erroneusSeqRowCapacity - 1;
    slots = ~erroneusSeqCompile.value(seq);
    stepBeats = 1 / seq[\stepDiv];
    beats = slots.size * stepBeats;
    hits = List.new;
    slots.do({ |slot|
        if(slot[\kind] == \region, {
            slot[\hits].do({ |h| hits.add((slot: slot, hit: h)); });
        });
    });
    hits = hits.asArray.sort({ |a, b| a[\hit][\beat] <= b[\hit][\beat] }).keep(cap);
    times = [-1] ++ hits.collect({ |e| e[\hit][\beat] });
    params = [[0, 0, 0, 0, 1, 0, 0, 0]] ++ hits.collect({ |e, i|
        var slot, h, stepEnd, next, slotEnd;
        slot = e[\slot]; h = e[\hit];
        stepEnd = slot[\beat] + stepBeats;
        next = if(i + 1 < hits.size, { hits[i + 1][\hit][\beat] }, { beats });
        slotEnd = min(stepEnd, next);
        [
            slot[\span][0] / frames, slot[\span][1] / frames, slot[\tailBeats], h[\amp],
            2 ** (h[\semis] / 12), (slotEnd - h[\beat]).max(0), 1, 0
        ]
    });
    (times: times, params: params, beats: beats.max(0.0625), hits: hits.size)
};

// Pad to the fixed capacity so a replacement buffer never changes size.
~erroneusSeqPadded = { |table|
    var cap, times, params;
    cap = ~erroneusSeqRowCapacity;
    times = table[\times] ++ Array.fill(cap - table[\times].size, { 1e9 });
    params = (table[\params] ++ Array.fill(cap - table[\params].size, { Array.fill(~erroneusSeqRowFloats, 0) })).flatten;
    [times, params]
};

~erroneusSeqBuffers = Array.fill(4, { nil });

// Upload a track's sequence and point its synth at the new buffers. The
// old pair is freed after the synth has switched.
~erroneusSeqPush = { |track, done = nil|
    var seq, entry, table, padded, server, old;
    seq = ~erroneusSeqFor.value(track);
    entry = if(~erroneusWaveforms.notNil, { ~erroneusWaveforms[track] }, { nil });
    server = Server.default;
    if(~erroneusTracks.notNil and: { entry.notNil } and: { entry[\status] == \ready } and: { server.serverRunning }, {
        table = ~erroneusSeqTable.value(seq, entry[\frames]);
        padded = ~erroneusSeqPadded.value(table);
        old = ~erroneusSeqBuffers[track];
        Routine({
            var t, p;
            t = Buffer.loadCollection(server, padded[0], 1);
            p = Buffer.loadCollection(server, padded[1], 1);
            // A lost /synced reply must not leave the sequence unpushed.
            if(~erroneusSync.notNil, { ~erroneusSync.value(server); }, { server.sync; });
            ~erroneusSeqBuffers[track] = [t, p];
            ~erroneusTracks[track].set(
                \seqTimeBuf, t.bufnum, \seqParamBuf, p.bufnum, \seqBeats, table[\beats]
            );
            done.value;
            if(old.notNil, { 1.0.wait; old.do(_.free); });
        }).play(SystemClock);
        table
    }, { nil })
};

// Turning on waits for the tables to reach the server, so a track never plays a
// stale or unrelated buffer. Returns false when it cannot start (no ready sample).
~erroneusSeqSetPlaying = { |track, on|
    var seq, started;
    seq = ~erroneusSeqFor.value(track);
    if(on, {
        started = ~erroneusSeqPush.value(track, {
            seq[\playing] = true;
            ~erroneusTracks[track].set(\seqOn, 1);
            if(~erroneusSeqGuiRefresh.notNil, { { ~erroneusSeqGuiRefresh.value; }.defer; });
        });
        if(started.isNil, { "Load a sample on this track (and let analysis finish) before playing its sequence.".warn; });
        started.notNil
    }, {
        seq[\playing] = false;
        if(~erroneusTracks.notNil, { ~erroneusTracks[track].set(\seqOn, 0); });
        if(~erroneusSeqGuiRefresh.notNil, { { ~erroneusSeqGuiRefresh.value; }.defer; });
        true
    })
};

// Forget all sequences and server buffers (new engine session).
~erroneusSeqResetSession = {
    ~erroneusSequences = Array.fill(4, { nil });
    ~erroneusSeqBuffers = Array.fill(4, { nil });
};

// Selection changed (or sensitivity re-analysis): rebuild the track's steps from
// the selected regions, then push if anything changed.
~erroneusSeqSyncTrack = { |track|
    var seq;
    seq = ~erroneusSeqFor.value(track);
    ~erroneusSeqSync.value(seq, ~erroneusWaveformSelectedSpans.value(track));
    seq
};
)
