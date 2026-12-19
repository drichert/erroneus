// Erroneus: waveform peaks, onset detection and region selection state.
// Pure sclang analysis of the loaded file (no server needed). Loaded automatically
// by erroneus-sample-gui.scd, which draws it; it opens no window itself. For headless parsing the test
// suite evaluates this file directly.
//
// Per track, ~erroneusWaveforms[track] holds an Event:
//   key         [session, generation, path] of the sample it describes
//   status      \analyzing | \ready | \failed
//   frames, sampleRate, channels
//   peak, gain  mono-mix peak and display gain (1/peak) that normalizes it
//   levels      peak pyramid: Events (binFrames, mins, maxs), fine to coarse
//   viewStart, viewFrames   visible frame range (zoom/pan)
//   path        file path (deep zoom reads raw samples from it)
//   hopFrames   frames per novelty-curve step
//   novelty     FloatArray, positive log-energy flux, one value per hop
//   sensitivity 0..1 (higher finds more onsets)
//   onsets      Array of onset positions in frames (ascending): the detected
//               onsets plus manual additions, minus manual removals
//   detected    Array of detector onsets (re-picked when sensitivity changes)
//   moves       [detectedFrame, currentFrame] pairs for detected markers the
//               user dragged; ~erroneusWaveformResync returns them to a transient
//   added, removed  Manual edits as sorted frame arrays; they survive
//               re-detection, so changing sensitivity never loses them
//   selected    Array of selected region indices (ascending)
//   sets        saved selection sets (id, name, spans); setA, setB: the ids
//               in the morph slots (or nil); morph 0..1; nextSetId
//
// Regions are the spans between consecutive boundaries, where boundaries are
// [0] ++ onsets ++ [frames]. Region i spans boundaries[i] .. boundaries[i+1].

(
~erroneusWaveformHop = 512;
~erroneusWaveformWindow = 1024;
~erroneusWaveformMinGapSeconds = 0.06;
~erroneusWaveformChunkFrames = 65536;

// Pick onsets from a novelty curve. A hop is an onset when it is the local
// maximum within the minimum gap and exceeds an adaptive threshold
// (local mean + k * local deviation), floored so near-silence never triggers.
// sensitivity 0..1 maps to k from 4.0 (conservative) down to 0.5 (eager).
~erroneusWaveformPickOnsets = { |novelty, hop, sampleRate, sensitivity, frames|
    var k, floor, size, gap, halfWin, onsets, lastFrame, peakNovelty;
    size = novelty.size;
    onsets = List.new;
    if(size > 2, {
        k = 4.0 - (sensitivity.clip(0, 1) * 3.5);
        peakNovelty = novelty.maxItem;
        floor = peakNovelty * 0.05;
        gap = (~erroneusWaveformMinGapSeconds * sampleRate / hop).ceil.asInteger.max(1);
        halfWin = (0.5 * sampleRate / hop).asInteger.max(4);
        lastFrame = -1000000000;
        (1 .. (size - 2)).do({ |i|
            var lo, hi, local, mean, dev, value, isMax, frame;
            value = novelty[i];
            if((value > floor) and: { (value >= novelty[i - 1]) and: { value > novelty[i + 1] } }, {
                lo = (i - halfWin).max(0);
                hi = (i + halfWin).min(size - 1);
                local = novelty.copyRange(lo, hi);
                mean = local.sum / local.size;
                dev = ((local - mean).squared.sum / local.size).sqrt;
                if(value > (mean + (k * dev)), {
                    // Strongest peak within the gap wins.
                    lo = (i - gap).max(0);
                    hi = (i + gap).min(size - 1);
                    isMax = novelty.copyRange(lo, hi).maxItem <= value;
                    frame = i * hop;
                    if(isMax and: { (frame - lastFrame) >= (gap * hop) }, {
                        onsets.add(frame);
                        lastFrame = frame;
                    });
                });
            });
        });
    });
    // An onset at the very start or end would create an empty region.
    onsets.select({ |f| (f > 0) and: { f < (frames - 1) } }).asArray
};

~erroneusWaveformBoundaries = { |entry|
    [0] ++ entry[\onsets] ++ [entry[\frames]]
};

~erroneusWaveformRegionCount = { |entry|
    entry[\onsets].size + 1
};

~erroneusWaveformRegion = { |entry, index|
    var b;
    b = ~erroneusWaveformBoundaries.value(entry);
    [b[index], b[index + 1]]
};

// Region containing a frame position.
~erroneusWaveformRegionAt = { |entry, frame|
    var b, found;
    b = ~erroneusWaveformBoundaries.value(entry);
    found = 0;
    (b.size - 1).do({ |i|
        if(frame >= b[i], { found = i; });
    });
    found.min(b.size - 2)
};

// Final onset list: detected plus manual additions, minus manual removals.
~erroneusWaveformMerge = { |entry|
    var removed = entry[\removed] ? Array.new;
    entry[\onsets] = ((entry[\detected] ? Array.new) ++ (entry[\added] ? Array.new))
        .reject({ |f| removed.includes(f) })
        .select({ |f| (f > 0) and: { f < (entry[\frames] - 1) } })
        .asSet.asArray.sort;
    // Region indices no longer mean the same span after onsets change.
    entry[\selected] = Array.new;
    entry[\anchor] = nil;
    entry
};

~erroneusWaveformRecompute = { |entry|
    entry[\detected] = ~erroneusWaveformPickOnsets.value(
        entry[\novelty], entry[\hopFrames], entry[\sampleRate],
        entry[\sensitivity], entry[\frames]
    );
    ~erroneusWaveformMerge.value(entry)
};

// Change sensitivity while keeping what is selected, so playback and the
// sequence carry on instead of dropping to an empty selection. A new region
// stays selected when at least half of it lay in the old selection; if that
// leaves nothing (the selected regions merged into larger ones), every new
// region touching the old selection is kept instead.
~erroneusWaveformSetSensitivity = { |entry, sensitivity|
    var spans, b, overlap, sel;
    spans = entry[\selected].collect({ |i| ~erroneusWaveformRegion.value(entry, i) });
    entry[\sensitivity] = sensitivity.clip(0, 1);
    ~erroneusWaveformRecompute.value(entry);
    if(spans.size > 0, {
        b = ~erroneusWaveformBoundaries.value(entry);
        overlap = (0 .. (b.size - 2)).collect({ |i|
            spans.sum({ |s| (b[i + 1].min(s[1]) - b[i].max(s[0])).max(0) }) / (b[i + 1] - b[i]).max(1)
        });
        sel = overlap.selectIndices({ |o| o >= 0.5 });
        if(sel.isEmpty, { sel = overlap.selectIndices({ |o| o > 0 }); });
        entry[\selected] = sel;
    });
    entry
};

// --- Manual marker editing. Positions are source frames. ---
~erroneusWaveformAddMarker = { |entry, frame|
    frame = frame.round.asInteger.clip(1, entry[\frames] - 2);
    entry[\added] = entry[\added] ? Array.new;
    entry[\removed] = entry[\removed] ? Array.new;
    if(entry[\removed].includes(frame), {
        entry[\removed] = entry[\removed].reject({ |f| f == frame });
    }, {
        if(entry[\onsets].includes(frame).not, {
            entry[\added] = (entry[\added] ++ [frame]).asSet.asArray.sort;
        });
    });
    ~erroneusWaveformMerge.value(entry);
    frame
};

~erroneusWaveformRemoveMarker = { |entry, frame|
    entry[\added] = entry[\added] ? Array.new;
    entry[\removed] = entry[\removed] ? Array.new;
    if(entry[\added].includes(frame), {
        entry[\added] = entry[\added].reject({ |f| f == frame });
    }, {
        if(entry[\onsets].includes(frame), {
            entry[\removed] = (entry[\removed] ++ [frame]).asSet.asArray.sort;
        });
    });
    ~erroneusWaveformMerge.value(entry)
};

// Returns the new frame (clamped, never on top of another marker). Dragging a
// detected marker (or one already dragged away from its transient) is recorded
// in entry[\moves] so it can be resynced; dragging it back onto its transient
// clears the record.
~erroneusWaveformMoveMarker = { |entry, from, to|
    var target, others, pair, origin;
    target = to.round.asInteger.clip(1, entry[\frames] - 2);
    others = entry[\onsets].reject({ |f| f == from });
    if((target == from) or: { others.includes(target) }, { from }, {
        entry[\moves] = entry[\moves] ? Array.new;
        pair = entry[\moves].detect({ |m| m[1] == from });
        origin = if(pair.notNil, { pair[0] }, {
            if(entry[\detected].includes(from), { from }, { nil })
        });
        ~erroneusWaveformRemoveMarker.value(entry, from);
        ~erroneusWaveformAddMarker.value(entry, target);
        if(origin.notNil, {
            entry[\moves] = entry[\moves].reject({ |m| m[0] == origin });
            if(target != origin, { entry[\moves] = entry[\moves] ++ [[origin, target]]; });
        });
        target
    })
};

// Nearest detected onset to a frame within maxFrames, or nil.
~erroneusWaveformNearestDetected = { |entry, frame, maxFrames|
    var best;
    best = entry[\detected].minItem({ |f| (f - frame).abs });
    if(best.notNil and: { (best - frame).abs <= maxFrames }, { best }, { nil })
};

// Return a dragged marker to a detected transient: its original one while the
// detector still finds it, otherwise the nearest detected onset within
// searchSeconds. Without a frame, resyncs every dragged marker. Returns the
// number resynced. A dragged marker with no transient nearby is left alone.
~erroneusWaveformResync = { |entry, frame, searchSeconds = 0.25|
    var count, pairs, target, window;
    count = 0;
    window = searchSeconds * entry[\sampleRate];
    pairs = (entry[\moves] ? Array.new).select({ |m| frame.isNil or: { m[1] == frame } });
    pairs.do({ |m|
        target = if(entry[\detected].includes(m[0]), { m[0] }, {
            ~erroneusWaveformNearestDetected.value(entry, m[1], window)
        });
        if(target.notNil, {
            entry[\moves] = entry[\moves].reject({ |p| p === m });
            ~erroneusWaveformRemoveMarker.value(entry, m[1]);
            // Another marker already on that transient makes this one redundant.
            if(entry[\onsets].includes(target).not, {
                ~erroneusWaveformAddMarker.value(entry, target);
            });
            count = count + 1;
        });
    });
    count
};

// Nearest marker within maxFrames of a frame, or nil.
~erroneusWaveformNearestMarker = { |entry, frame, maxFrames|
    var best;
    best = entry[\onsets].minItem({ |f| (f - frame).abs });
    if(best.notNil and: { (best - frame).abs <= maxFrames }, { best }, { nil })
};

// Selection semantics. mode: \replace (plain click), \toggle (ctrl-click),
// \extend (shift-click: select every region between the anchor and index).
~erroneusWaveformSelect = { |entry, index, mode = \replace|
    var sel, anchor;
    sel = entry[\selected].asArray;
    case
    { mode == \toggle } {
        if(sel.includes(index), { sel = sel.reject({ |i| i == index }); }, { sel = sel ++ [index]; });
        entry[\anchor] = index;
    }
    { mode == \extend } {
        anchor = entry[\anchor] ? index;
        sel = (anchor.min(index) .. anchor.max(index));
    }
    { sel = [index]; entry[\anchor] = index; };
    entry[\selected] = sel.asSet.asArray.sort;
    entry
};

~erroneusWaveformSelectAll = { |entry|
    entry[\selected] = (0 .. (~erroneusWaveformRegionCount.value(entry) - 1));
    entry
};

~erroneusWaveformClearSelection = { |entry|
    entry[\selected] = Array.new;
    entry[\anchor] = nil;
    entry
};

// --- Selection sets and A/B morph ---
// A track can save selections as named sets (entry[\sets]: Events with id,
// name and spans). Spans, not region indices, so a set survives onset edits:
// a region belongs to a set when its midpoint lies inside one of the set's
// spans. Two slots, entry[\setA] and entry[\setB], each hold a set id or nil
// (nil counts as an empty set). entry[\morph] (0..1) moves the selection from
// A to B: regions in both stay selected, regions only in A drop out and
// regions only in B come in, each in a fixed shuffled order, so the selection
// thins and fills evenly across the file and a fader position always gives the
// same selection. Sets describe one file and go when the sample is replaced.
~erroneusWaveformSetMax = 16;
~erroneusWaveformMorphSeed = 1729;

~erroneusWaveformSetsInit = { |entry|
    if(entry[\sets].isNil, { entry[\sets] = Array.new; });
    if(entry[\nextSetId].isNil, { entry[\nextSetId] = 0; });
    if(entry[\morph].isNil, { entry[\morph] = 0; });
    entry
};

~erroneusWaveformSetFind = { |entry, id|
    if(id.isNil, { nil }, { (entry[\sets] ? Array.new).detect({ |s| s[\id] == id }) })
};

// Region indices a list of spans covers in the current onset layout.
~erroneusWaveformSpansIndices = { |entry, spans|
    var b;
    b = ~erroneusWaveformBoundaries.value(entry);
    (0 .. (b.size - 2)).select({ |i|
        var mid = (b[i] + b[i + 1]) / 2;
        spans.any({ |s| (mid >= s[0]) and: { mid < s[1] } })
    })
};

~erroneusWaveformSetIndices = { |entry, id|
    var set = ~erroneusWaveformSetFind.value(entry, id);
    if(set.isNil, { Array.new }, { ~erroneusWaveformSpansIndices.value(entry, set[\spans]) })
};

// Save the current selection as a new set. Returns its id, or nil when the
// track already holds the maximum number of sets.
~erroneusWaveformSetSave = { |entry, name|
    var id;
    ~erroneusWaveformSetsInit.value(entry);
    if(entry[\sets].size >= ~erroneusWaveformSetMax, { nil }, {
        id = entry[\nextSetId];
        entry[\nextSetId] = id + 1;
        entry[\sets] = entry[\sets] ++ [(
            id: id,
            name: name ?? {
                // The lowest "Set N" not taken, so names stay short and unique.
                var n = 1;
                while({ entry[\sets].any({ |s| s[\name] == ("Set " ++ n) }) }, { n = n + 1; });
                "Set " ++ n
            },
            spans: entry[\selected].collect({ |i| ~erroneusWaveformRegion.value(entry, i) })
        )];
        id
    })
};

// Replace a set's regions with the current selection.
~erroneusWaveformSetUpdate = { |entry, id|
    var set = ~erroneusWaveformSetFind.value(entry, id);
    if(set.notNil, {
        set[\spans] = entry[\selected].collect({ |i| ~erroneusWaveformRegion.value(entry, i) });
    });
    set.notNil
};

~erroneusWaveformSetDelete = { |entry, id|
    ~erroneusWaveformSetsInit.value(entry);
    entry[\sets] = entry[\sets].reject({ |s| s[\id] == id });
    if(entry[\setA] == id, { entry[\setA] = nil; });
    if(entry[\setB] == id, { entry[\setB] = nil; });
    entry
};

// Make a set the selection. Returns true when the selection changed.
~erroneusWaveformSetRecall = { |entry, id|
    var sel, changed;
    if(~erroneusWaveformSetFind.value(entry, id).isNil, { false }, {
        sel = ~erroneusWaveformSetIndices.value(entry, id);
        changed = sel != entry[\selected];
        entry[\selected] = sel;
        entry[\anchor] = nil;
        changed
    })
};

// The selection at morph position x (0 = a, 1 = b), from two index arrays.
~erroneusWaveformMorphIndices = { |a, b, x|
    var onlyA, onlyB, order, drop, add;
    onlyA = a.reject({ |i| b.includes(i) });
    onlyB = b.reject({ |i| a.includes(i) });
    order = { |list|
        var saved, out;
        saved = thisThread.randData;
        thisThread.randSeed = ~erroneusWaveformMorphSeed;
        out = list.scramble;
        thisThread.randData = saved;
        out
    };
    x = x.clip(0, 1);
    drop = order.value(onlyA).keep((x * onlyA.size).round.asInteger);
    add = order.value(onlyB).keep((x * onlyB.size).round.asInteger);
    (a.reject({ |i| drop.includes(i) }) ++ add).asSet.asArray.sort
};

// Set the morph position and, when slot A or B holds a set, select what the
// position gives. Returns true when the selection changed.
~erroneusWaveformSetMorph = { |entry, x|
    var sel, changed;
    ~erroneusWaveformSetsInit.value(entry);
    entry[\morph] = x.clip(0, 1);
    if(entry[\setA].isNil and: { entry[\setB].isNil }, { false }, {
        sel = ~erroneusWaveformMorphIndices.value(
            ~erroneusWaveformSetIndices.value(entry, entry[\setA]),
            ~erroneusWaveformSetIndices.value(entry, entry[\setB]),
            entry[\morph]
        );
        changed = sel != entry[\selected];
        entry[\selected] = sel;
        if(changed, { entry[\anchor] = nil; });
        changed
    })
};

// Put a set (id, or nil for none) in slot \a or \b, then re-apply the morph.
// Returns true when the selection changed.
~erroneusWaveformSetSlot = { |entry, slot, id|
    ~erroneusWaveformSetsInit.value(entry);
    if(id.notNil and: { ~erroneusWaveformSetFind.value(entry, id).isNil }, { id = nil; });
    entry[if(slot == \b, \setB, \setA)] = id;
    ~erroneusWaveformSetMorph.value(entry, entry[\morph])
};

// Track-level entry points for panels and controllers (MIDI faders later).
// Each applies the change, then lets direct playback and the sequencer follow
// a changed selection and redraws.
~erroneusSelectionSetApply = { |track, func|
    var entry, changed;
    entry = if(~erroneusWaveforms.notNil, { ~erroneusWaveforms[track] }, { nil });
    if(entry.notNil and: { entry[\status] == \ready }, {
        ~erroneusWaveformSetsInit.value(entry);
        changed = func.value(entry);
        if(changed == true and: { ~erroneusSeqFollow.notNil }, { ~erroneusSeqFollow.value(track); });
        ~erroneusWaveformChanged.value(track);
        changed
    }, { nil })
};
~erroneusSetSelectionMorph = { |track, x|
    var changed = ~erroneusSelectionSetApply.value(track, { |e| ~erroneusWaveformSetMorph.value(e, x) });
    // nil: no ready waveform, nothing was set.
    if(changed.notNil and: { ~erroneusNotifyChange.notNil }, {
        ~erroneusNotifyChange.value(\selectionMorph, track, ~erroneusWaveforms[track][\morph]);
    });
    changed
};
~erroneusSetSelectionSlot = { |track, slot, id|
    ~erroneusSelectionSetApply.value(track, { |e| ~erroneusWaveformSetSlot.value(e, slot, id) })
};
~erroneusSaveSelectionSet = { |track|
    var id;
    ~erroneusSelectionSetApply.value(track, { |e| id = ~erroneusWaveformSetSave.value(e); false });
    id
};
~erroneusUpdateSelectionSet = { |track, id|
    ~erroneusSelectionSetApply.value(track, { |e|
        ~erroneusWaveformSetUpdate.value(e, id);
        // A set in use re-applies, so the morph reflects its new regions.
        if((e[\setA] == id) or: { e[\setB] == id }, { ~erroneusWaveformSetMorph.value(e, e[\morph]) }, { false })
    })
};
~erroneusDeleteSelectionSet = { |track, id|
    ~erroneusSelectionSetApply.value(track, { |e| ~erroneusWaveformSetDelete.value(e, id); false })
};
~erroneusRecallSelectionSet = { |track, id|
    ~erroneusSelectionSetApply.value(track, { |e| ~erroneusWaveformSetRecall.value(e, id) })
};

// Selected spans as [startFrame, endFrame] pairs, ready for playback code.
~erroneusWaveformSelectedSpans = { |track|
    var entry;
    entry = ~erroneusWaveforms.notNil.if({ ~erroneusWaveforms[track] }, { nil });
    if(entry.notNil and: { entry[\status] == \ready }, {
        entry[\selected].collect({ |i| ~erroneusWaveformRegion.value(entry, i) })
    }, { [] })
};

// Peak pyramid: level 0 holds min/max per 32 frames of the mono mix, each
// further level reduces the previous by 8 (32, 256, 2048, 16384 frames/bin).
// Drawing picks the coarsest level that still has a bin per pixel.
~erroneusWaveformBaseBin = 32;
~erroneusWaveformLevelFactor = 8;
~erroneusWaveformLevelCount = 4;
~erroneusWaveformMinSpan = 256;

~erroneusWaveformBuildLevels = { |mins, maxs|
    var levels, binFrames, factor;
    factor = ~erroneusWaveformLevelFactor;
    binFrames = ~erroneusWaveformBaseBin;
    levels = List.new;
    levels.add((binFrames: binFrames, mins: mins, maxs: maxs));
    (~erroneusWaveformLevelCount - 1).do({
        var last, newMins, newMaxs;
        last = levels.last;
        newMins = last[\mins].clump(factor).collect({ |g| g.minItem });
        newMaxs = last[\maxs].clump(factor).collect({ |g| g.maxItem });
        binFrames = binFrames * factor;
        levels.add((binFrames: binFrames, mins: FloatArray.newFrom(newMins), maxs: FloatArray.newFrom(newMaxs)));
    });
    levels.asArray
};

// --- View (zoom/pan). viewStart/viewFrames are in frames. ---
~erroneusWaveformViewReset = { |entry|
    entry[\viewStart] = 0;
    entry[\viewFrames] = entry[\frames];
    entry
};

// Long files open on their first few seconds, not squeezed to fit; Fit and
// the scrollbar reach the rest.
~erroneusWaveformInitialSeconds = 30;
~erroneusWaveformViewInitial = { |entry|
    entry[\viewStart] = 0;
    entry[\viewFrames] = entry[\frames].min(~erroneusWaveformInitialSeconds * entry[\sampleRate]);
    entry
};

~erroneusWaveformViewClamp = { |entry|
    var minSpan;
    minSpan = ~erroneusWaveformMinSpan.min(entry[\frames]);
    entry[\viewFrames] = entry[\viewFrames].clip(minSpan, entry[\frames]);
    entry[\viewStart] = entry[\viewStart].clip(0, entry[\frames] - entry[\viewFrames]);
    entry
};

// factor > 1 zooms in, keeping centerFrame at the same screen position.
~erroneusWaveformZoom = { |entry, factor, centerFrame|
    var ratio, span;
    span = entry[\viewFrames];
    ratio = ((centerFrame - entry[\viewStart]) / span).clip(0, 1);
    entry[\viewFrames] = span / factor;
    ~erroneusWaveformViewClamp.value(entry);
    entry[\viewStart] = centerFrame - (ratio * entry[\viewFrames]);
    ~erroneusWaveformViewClamp.value(entry)
};

~erroneusWaveformPan = { |entry, deltaFrames|
    entry[\viewStart] = entry[\viewStart] + deltaFrames;
    ~erroneusWaveformViewClamp.value(entry)
};

~erroneusWaveformZoomTo = { |entry, startFrame, endFrame|
    var pad;
    pad = (endFrame - startFrame) * 0.03;
    entry[\viewStart] = startFrame - pad;
    entry[\viewFrames] = (endFrame - startFrame) + (2 * pad);
    ~erroneusWaveformViewClamp.value(entry)
};

~erroneusWaveformZoomToSelection = { |entry|
    var spans;
    spans = entry[\selected].collect({ |i| ~erroneusWaveformRegion.value(entry, i) });
    if(spans.size > 0, {
        ~erroneusWaveformZoomTo.value(entry, spans.collect(_[0]).minItem, spans.collect(_[1]).maxItem);
    });
    entry
};

// Mono-mix samples for a frame range, read from disk (used when zoomed in
// past the finest peak level). Cached on the entry.
~erroneusWaveformRaw = { |entry, start, count|
    var cached, file, channels, data;
    cached = entry[\raw];
    if(cached.notNil and: { (cached[0] <= start) and: { (cached[0] + cached[1]) >= (start + count) } }, {
        cached
    }, {
        // Read a little beyond the view so small pans stay cached.
        start = (start - count).max(0).asInteger;
        count = (count * 3).min(entry[\frames] - start).asInteger;
        file = SoundFile.new;
        if(file.openRead(entry[\path].asString).not, { nil }, {
            channels = file.numChannels;
            data = FloatArray.newClear(count * channels);
            file.seek(start, 0);
            file.readData(data);
            file.close;
            if(channels > 1, { data = data.unlace(channels).sum / channels; });
            entry[\raw] = [start, count, data];
            entry[\raw]
        });
    })
};

// One [lo, hi] pair per pixel column for the current view.
~erroneusWaveformColumns = { |entry, width|
    var fpp, level, cols, raw, base, gain;
    fpp = entry[\viewFrames] / width;
    cols = Array.new(width);
    if(fpp < ~erroneusWaveformBaseBin, {
        raw = ~erroneusWaveformRaw.value(entry, entry[\viewStart].asInteger, entry[\viewFrames].ceil.asInteger);
        if(raw.notNil, {
            base = raw[0];
            width.do({ |x|
                var i0, i1, slice;
                i0 = ((entry[\viewStart] + (x * fpp)) - base).floor.asInteger.clip(0, raw[1] - 1);
                i1 = ((entry[\viewStart] + ((x + 1) * fpp)) - base).ceil.asInteger.clip(i0 + 1, raw[1]);
                slice = raw[2].copyRange(i0, i1 - 1);
                cols.add([slice.minItem, slice.maxItem]);
            });
        });
    }, {
        level = entry[\levels][0];
        entry[\levels].do({ |l| if(l[\binFrames] <= fpp, { level = l; }); });
        width.do({ |x|
            var b0, b1, bins;
            bins = level[\mins].size;
            b0 = ((entry[\viewStart] + (x * fpp)) / level[\binFrames]).floor.asInteger.clip(0, bins - 1);
            b1 = ((entry[\viewStart] + ((x + 1) * fpp)) / level[\binFrames]).ceil.asInteger.clip(b0 + 1, bins);
            cols.add([level[\mins].copyRange(b0, b1 - 1).minItem, level[\maxs].copyRange(b0, b1 - 1).maxItem]);
        });
    });
    // Normalize for display: the loudest peak of the file fills the full height.
    gain = entry[\gain] ? 1;
    if(gain != 1, { cols = cols.collect({ |c| c * gain }); });
    cols
};

// Analyze a file in chunks on AppClock, yielding between chunks so the GUI
// stays responsive. Calls done(entry) on completion; failure sets \failed.
// Reading uses SoundFile only, so no server buffer is touched.
~erroneusWaveformAnalyze = { |path, bins, done|
    var entry;
    entry = (status: \analyzing, sensitivity: 0.5, selected: Array.new, onsets: Array.new,
        detected: Array.new, added: Array.new, removed: Array.new, moves: Array.new, path: path.asString,
        sets: Array.new, nextSetId: 0, morph: 0);
    Routine({
        var file, frames, channels, hop, chunk, novelty, pos, data, base;
        var prevLog, hopCount, mins, maxs, peak;
        file = SoundFile.new;
        if(file.openRead(path.asString).not, {
            entry[\status] = \failed;
            done.value(entry);
        }, {
            frames = file.numFrames;
            channels = file.numChannels;
            hop = ~erroneusWaveformHop;
            base = ~erroneusWaveformBaseBin;
            // Chunks are a multiple of both hop and base bin size.
            chunk = ~erroneusWaveformChunkFrames;
            mins = FloatArray.newClear((frames / base).ceil.asInteger);
            maxs = FloatArray.newClear((frames / base).ceil.asInteger);
            hopCount = (frames / hop).ceil.asInteger;
            novelty = FloatArray.newClear(hopCount);
            prevLog = nil;
            pos = 0;
            while({ pos < frames }, {
                var n, mixed, groups, first;
                n = (frames - pos).min(chunk);
                data = FloatArray.newClear(n * channels);
                file.readData(data);
                mixed = if(channels == 1, { data }, {
                    // Peaks and onset energy both use the mono mix.
                    data.unlace(channels).sum / channels
                });

                groups = mixed.clump(base);
                first = (pos / base).asInteger;
                groups.do({ |g, j|
                    mins[first + j] = g.minItem;
                    maxs[first + j] = g.maxItem;
                });

                // Log-energy flux on non-overlapping hops of the mono mix.
                (n / hop).ceil.asInteger.do({ |h|
                    var seg, e, logE, index;
                    seg = mixed.copyRange(h * hop, ((h + 1) * hop).min(n) - 1);
                    e = seg.squared.sum / seg.size;
                    logE = 10 * (e + 1e-10).log10; // dB
                    index = ((pos / hop).asInteger) + h;
                    // The first hop has no predecessor; do not report a rise.
                    prevLog = prevLog ? logE;
                    if(index < hopCount, {
                        novelty[index] = (logE - prevLog).max(0);
                    });
                    prevLog = logE;
                });
                pos = pos + n;
                0.001.wait;
            });
            file.close;
            entry[\frames] = frames;
            entry[\channels] = channels;
            entry[\sampleRate] = file.sampleRate;
            peak = max(mins.abs.maxItem, maxs.abs.maxItem);
            entry[\peak] = peak;
            entry[\gain] = if(peak > 1e-4, { 1 / peak }, { 1 });
            entry[\levels] = ~erroneusWaveformBuildLevels.value(mins, maxs);
            entry[\hopFrames] = hop;
            entry[\novelty] = novelty;
            ~erroneusWaveformViewInitial.value(entry);
            ~erroneusWaveformRecompute.value(entry);
            entry[\status] = \ready;
            done.value(entry);
        });
    }).play(AppClock);
    entry
};

// Keep one entry per track in step with the loaded sample. Starts analysis the
// first time a given sample (session, generation, path) is seen and discards
// entries whose sample is unloaded or replaced.
~erroneusWaveformSync = {
    var changed;
    changed = false;
    if(~erroneusWaveforms.isNil, { ~erroneusWaveforms = Array.fill(4, { nil }); });
    if(~erroneusSamplePaths.notNil, {
        4.do({ |track|
            var path, key, entry;
            path = ~erroneusSamplePaths[track];
            key = if(path.notNil and: { ~erroneusSampleStatus[track].beginsWith("Sample:") }, {
                [~erroneusSampleSession, ~erroneusSampleGeneration[track], path]
            }, { nil });
            entry = ~erroneusWaveforms[track];
            if(entry.notNil and: { entry[\key] != key }, {
                ~erroneusWaveforms[track] = nil;
                // A replaced sample's last playhead frame is meaningless.
                if(~erroneusPlayheadValues.notNil, { ~erroneusPlayheadValues[track] = nil; });
                entry = nil;
                changed = true;
            });
            if(entry.isNil and: { key.notNil }, {
                entry = ~erroneusWaveformAnalyze.value(path, nil, { |finished|
                    // Ignore results for a sample that has since changed.
                    var current;
                    current = ~erroneusWaveforms;
                    if(current.notNil and: { current[track].notNil } and: {
                        current[track][\key] == key
                    }, {
                        finished.keysValuesDo({ |k, v| current[track][k] = v; });
                        // Snap needs the new file's onsets.
                        ~erroneusApplySnap.value(track);
                        ~erroneusWaveformChanged.value(track);
                    });
                });
                entry[\key] = key;
                ~erroneusWaveforms[track] = entry;
                changed = true;
            });
        });
    });
    changed
};

// A GUI installs ~erroneusWaveformRefresh.value(track) to redraw.
~erroneusWaveformChanged = { |track|
    if(~erroneusWaveformRefresh.notNil, {
        { ~erroneusWaveformRefresh.value(track); }.defer;
    });
};

"erroneus-waveform loaded (library only; open erroneus-sample-gui.scd for the window)".postln;
)
