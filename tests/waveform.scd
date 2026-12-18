// Analyzes a synthetic file with hits at known times and checks the peaks,
// detected onsets and selection rules. No server or audio device is needed.
(
var rate = 44100, seconds = 4, hits = [0.5, 1.0, 1.75, 2.5, 3.2];
var data, file, path, startTime, cols, probe;
path = Platform.defaultTempDir +/+ "erroneus-waveform-test.wav";
data = FloatArray.newClear(rate * seconds * 2);
hits.do({ |t|
    var start = (t * rate).asInteger;
    (rate * 0.25).asInteger.do({ |i|
        var v = sin(i * 0.1) * exp(i / -3000.0) * 0.8;
        data[(start + i) * 2] = v;
        data[((start + i) * 2) + 1] = v * 0.5;
    });
});
file = SoundFile.new.headerFormat_("WAV").sampleFormat_("float")
    .numChannels_(2).sampleRate_(rate);
file.openWrite(path);
file.writeData(data);
file.close;
thisProcess.interpreter.executeFile("erroneus-waveform.scd");
~erroneusWaveformAnalyze.value(path, nil, { |entry|
    var status = 0;
    try({
        if(entry[\status] != \ready, { Error("Analysis did not finish").throw; });
        if(entry[\frames] != (rate * seconds), { Error("Wrong frame count").throw; });
        if(entry[\levels].size != ~erroneusWaveformLevelCount, { Error("Wrong peak level count").throw; });
        if(entry[\levels][0][\maxs].maxItem < 0.3, { Error("Peaks missing the hits").throw; });
        if(entry[\levels][3][\maxs].maxItem != entry[\levels][0][\maxs].maxItem, {
            Error("Coarse level must preserve the global peak").throw;
        });
        // Zoom: full view, then in around a hit, then deep (raw read) view.
        if((entry[\viewStart] != 0) or: { entry[\viewFrames] != entry[\frames] }, { Error("View must start fit").throw; });
        cols = ~erroneusWaveformColumns.value(entry, 800);
        if(cols.size != 800, { Error("Expected one column per pixel").throw; });
        if(cols.collect(_[1]).maxItem < 0.3, { Error("Fit view lost the hits").throw; });
        ~erroneusWaveformZoom.value(entry, 8, 1.0 * rate);
        if(entry[\viewFrames] != (entry[\frames] / 8), { Error("Zoom factor not applied").throw; });
        if((entry[\viewStart] < 0) or: { (entry[\viewStart] + entry[\viewFrames]) > entry[\frames] }, {
            Error("View escaped the file").throw;
        });
        // Zoom keeps the cursor frame fixed on screen.
        entry[\viewStart] = 0; entry[\viewFrames] = entry[\frames];
        ~erroneusWaveformZoom.value(entry, 4, 2.0 * rate);
        if(((entry[\viewStart] + (entry[\viewFrames] / 2)) - (2.0 * rate)).abs > 1, {
            Error("Zoom at the midpoint must stay centered").throw;
        });
        ~erroneusWaveformZoomTo.value(entry, (1.0 * rate).asInteger, (1.0 * rate).asInteger + 4000);
        cols = ~erroneusWaveformColumns.value(entry, 800);
        if(cols.size != 800, { Error("Deep zoom must still give one column per pixel").throw; });
        if(cols.collect(_[1]).maxItem < 0.3, { Error("Deep zoom lost the attack").throw; });
        // Raw read must agree with the coarse pyramid on the same range.
        ~erroneusWaveformPan.value(entry, -10000000);
        if(entry[\viewStart] != 0, { Error("Pan must clamp at the start").throw; });
        ~erroneusWaveformPan.value(entry, 10000000);
        if((entry[\viewStart] + entry[\viewFrames]) != entry[\frames], { Error("Pan must clamp at the end").throw; });
        ~erroneusWaveformZoom.value(entry, 1e9, 100);
        if(entry[\viewFrames] != ~erroneusWaveformMinSpan, { Error("Zoom must stop at the minimum span").throw; });
        ~erroneusWaveformViewReset.value(entry);
        probe = (frames: 600 * rate, sampleRate: rate);
        ~erroneusWaveformViewInitial.value(probe);
        if(probe[\viewFrames] != (~erroneusWaveformInitialSeconds * rate), {
            Error("Long files must open on the first seconds, not fit").throw;
        });
        probe = (frames: 5 * rate, sampleRate: rate);
        ~erroneusWaveformViewInitial.value(probe);
        if(probe[\viewFrames] != (5 * rate), { Error("Short files must open fit").throw; });
        if(entry[\onsets].size != hits.size, {
            Error("Expected % onsets, found %".format(hits.size, entry[\onsets])).throw;
        });
        entry[\onsets].do({ |frame, i|
            // Onsets land on the hop containing the attack.
            if((frame - (hits[i] * rate)).abs > (2 * ~erroneusWaveformHop), {
                Error("Onset % is %, expected near %".format(i, frame, hits[i] * rate)).throw;
            });
        });
        if(~erroneusWaveformRegionCount.value(entry) != 6, { Error("Expected six regions").throw; });
        ~erroneusWaveformSelect.value(entry, 1);
        ~erroneusWaveformSelect.value(entry, 4, \toggle);
        if(entry[\selected] != [1, 4], { Error("Toggle must build a multi-region selection").throw; });
        ~erroneusWaveformSelect.value(entry, 4, \toggle);
        if(entry[\selected] != [1], { Error("Toggle must deselect").throw; });
        // Manual marker editing survives re-detection.
        ~erroneusWaveformSensitivityProbe = entry[\onsets].copy;
        ~erroneusWaveformAddMarker.value(entry, 100000);
        if(entry[\onsets].includes(100000).not, { Error("Added marker missing").throw; });
        ~erroneusWaveformRemoveMarker.value(entry, ~erroneusWaveformSensitivityProbe[0]);
        if(entry[\onsets].includes(~erroneusWaveformSensitivityProbe[0]), { Error("Detected marker not removed").throw; });
        ~erroneusWaveformMoveMarker.value(entry, 100000, 120000);
        if(entry[\onsets].includes(100000) or: { entry[\onsets].includes(120000).not }, { Error("Marker move failed").throw; });
        if(~erroneusWaveformMoveMarker.value(entry, 120000, ~erroneusWaveformSensitivityProbe[1]) != 120000, {
            Error("Marker must not move onto another marker").throw;
        });
        if(~erroneusWaveformNearestMarker.value(entry, 120010, 50) != 120000, { Error("Nearest marker lookup failed").throw; });
        if(~erroneusWaveformNearestMarker.value(entry, 130000, 50).notNil, { Error("Nearest marker must respect the grab radius").throw; });
        // Dragging a detected marker is tracked and resyncs to its transient.
        ~erroneusWaveformSensitivityProbe = entry[\detected].copy;
        ~erroneusWaveformMoveMarker.value(entry, ~erroneusWaveformSensitivityProbe[2], ~erroneusWaveformSensitivityProbe[2] + 700);
        if(entry[\moves] != [[~erroneusWaveformSensitivityProbe[2], ~erroneusWaveformSensitivityProbe[2] + 700]], {
            Error("Moving a detected marker must be recorded").throw;
        });
        ~erroneusWaveformMoveMarker.value(entry, ~erroneusWaveformSensitivityProbe[2] + 700, ~erroneusWaveformSensitivityProbe[2] + 900);
        if(entry[\moves].size != 1 or: { entry[\moves][0][0] != ~erroneusWaveformSensitivityProbe[2] }, {
            Error("A second drag must keep the original transient").throw;
        });
        if(~erroneusWaveformResync.value(entry) != 1 or: { entry[\moves].size != 0 }, { Error("Resync must clear the move").throw; });
        if(entry[\onsets].includes(~erroneusWaveformSensitivityProbe[2]).not
            or: { entry[\onsets].includes(~erroneusWaveformSensitivityProbe[2] + 900) }, {
            Error("Resync must return the marker to its transient").throw;
        });
        ~erroneusWaveformMoveMarker.value(entry, ~erroneusWaveformSensitivityProbe[2], ~erroneusWaveformSensitivityProbe[2] + 500);
        ~erroneusWaveformMoveMarker.value(entry, ~erroneusWaveformSensitivityProbe[2] + 500, ~erroneusWaveformSensitivityProbe[2]);
        if(entry[\moves].size != 0, { Error("Dragging back onto the transient must clear the move").throw; });
        // Manual (non-detected) markers are never resynced.
        if(~erroneusWaveformResync.value(entry, 120000) != 0, { Error("Manual markers have no transient to resync to").throw; });
        entry[\sensitivity] = 0.2;
        ~erroneusWaveformRecompute.value(entry);
        if(entry[\onsets].includes(120000).not or: { entry[\onsets].includes(~erroneusWaveformSensitivityProbe[0]) }, {
            Error("Manual edits lost on re-detection").throw;
        });
        ~erroneusWaveformAddMarker.value(entry, ~erroneusWaveformSensitivityProbe[0]);
        if(entry[\onsets].includes(~erroneusWaveformSensitivityProbe[0]).not or: { entry[\removed].size != 0 }, {
            Error("Re-adding a removed detected marker must clear the removal").throw;
        });
        if(entry[\onsets] != entry[\onsets].copy.sort, { Error("Onsets must stay sorted").throw; });
        entry[\sensitivity] = 1.0;
        ~erroneusWaveformRecompute.value(entry);
        if(entry[\selected].size != 0, { Error("Recompute must clear selection").throw; });
        // Changing sensitivity through the setter keeps the selection: regions
        // split by new onsets stay selected, merged ones still cover it.
        ~erroneusWaveformSelect.value(entry, 1);
        probe = ~erroneusWaveformRegion.value(entry, 1);
        [0.0, 1.0].do({ |s|
            ~erroneusWaveformSetSensitivity.value(entry, s);
            if(entry[\sensitivity] != s, { Error("Setter must store the sensitivity").throw; });
            if(entry[\selected].size == 0, { Error("Sensitivity change must keep a selection").throw; });
            if(entry[\selected].any({ |i|
                var r = ~erroneusWaveformRegion.value(entry, i);
                (r[1] <= probe[0]) or: { r[0] >= probe[1] }
            }), { Error("Kept regions must overlap the old selection").throw; });
        });
        ~erroneusWaveformClearSelection.value(entry);
        ~erroneusWaveformSetSensitivity.value(entry, 0.5);
        if(entry[\selected].size != 0, { Error("An empty selection must stay empty").throw; });
        // Selection sets and the A/B morph, on ten equal regions.
        probe = (status: \ready, frames: 1000, onsets: (1..9) * 100, detected: (1..9) * 100, selected: Array.new);
        ~erroneusWaveformSetsInit.value(probe);
        probe[\selected] = [0, 1, 2, 3];
        ~erroneusWaveformSetSave.value(probe);
        probe[\selected] = [2, 3, 6, 7, 8, 9];
        ~erroneusWaveformSetSave.value(probe);
        if(probe[\sets].collect(_[\name]) != ["Set 1", "Set 2"], { Error("Sets get numbered names").throw; });
        if(probe[\sets][0][\spans] != [[0, 100], [100, 200], [200, 300], [300, 400]], { Error("Sets store spans").throw; });
        if(~erroneusWaveformSetRecall.value(probe, 0).not or: { probe[\selected] != [0, 1, 2, 3] }, {
            Error("Recall must select the set's regions").throw;
        });
        if(~erroneusWaveformSetMorph.value(probe, 0.7), { Error("Morph without A or B must not change the selection").throw; });
        ~erroneusWaveformSetSlot.value(probe, \a, 0);
        ~erroneusWaveformSetSlot.value(probe, \b, 1);
        if(probe[\selected].any({ |r| (6..9).includes(r) }).not, { Error("Slot change must re-apply the morph").throw; });
        ~erroneusWaveformSetMorph.value(probe, 0);
        if(probe[\selected] != [0, 1, 2, 3], { Error("Morph 0 must be set A").throw; });
        ~erroneusWaveformSetMorph.value(probe, 1);
        if(probe[\selected] != [2, 3, 6, 7, 8, 9], { Error("Morph 1 must be set B").throw; });
        cols = (0, 0.05 .. 1).collect({ |x|
            ~erroneusWaveformSetMorph.value(probe, x);
            probe[\selected].copy
        });
        cols.do({ |sel, i|
            if(sel.includes(2).not or: { sel.includes(3).not }, { Error("Regions in both sets must stay selected").throw; });
            if(i > 0, {
                // Each step only drops A-only regions and adds B-only ones.
                if((cols[i - 1].select({ |r| [0, 1].includes(r) }).includesAll(sel.select({ |r| [0, 1].includes(r) }))).not
                    or: { sel.includesAll(cols[i - 1].select({ |r| [6, 7, 8, 9].includes(r) })).not }, {
                    Error("Morph must move monotonically from A to B").throw;
                });
            });
        });
        ~erroneusWaveformSetMorph.value(probe, 0.5);
        if(probe[\selected].select({ |r| [0, 1].includes(r) }).size != 1
            or: { probe[\selected].select({ |r| (6..9).includes(r) }).size != 2 }, {
            Error("Morph 0.5 must hold half of each set's own regions: " ++ probe[\selected]).throw;
        });
        cols = probe[\selected].copy;
        ~erroneusWaveformSetMorph.value(probe, 0.9);
        ~erroneusWaveformSetMorph.value(probe, 0.5);
        if(probe[\selected] != cols, { Error("A morph position must always give the same selection").throw; });
        // Sets survive onset edits: a split region is still covered.
        ~erroneusWaveformAddMarker.value(probe, 50);
        if(~erroneusWaveformSetIndices.value(probe, 0) != [0, 1, 2, 3, 4], {
            Error("A set must cover both halves of a split region: " ++ ~erroneusWaveformSetIndices.value(probe, 0)).throw;
        });
        ~erroneusWaveformRemoveMarker.value(probe, 50);
        // Updating and deleting; a deleted set leaves its slot.
        probe[\selected] = [5];
        ~erroneusWaveformSetUpdate.value(probe, 1);
        if(probe[\sets][1][\spans] != [[500, 600]], { Error("Update must store the current selection").throw; });
        ~erroneusWaveformSetDelete.value(probe, 0);
        if(probe[\setA].notNil or: { probe[\sets].size != 1 }, { Error("Delete must empty a slot holding the set").throw; });
        ~erroneusWaveformSetSave.value(probe);
        if(probe[\sets].last[\name] != "Set 1", { Error("New sets reuse the lowest free name").throw; });
        // An empty slot morphs toward no selection.
        ~erroneusWaveformSetMorph.value(probe, 0);
        if(probe[\selected] != [], { Error("An empty A slot is an empty set").throw; });
        ~erroneusWaveformSetMax.do({ ~erroneusWaveformSetSave.value(probe); });
        if(probe[\sets].size != ~erroneusWaveformSetMax, { Error("Sets must stop at the maximum").throw; });
        "ERRONEUS_WAVEFORM_TEST_OK".postln;
    }, { |error|
        error.reportError;
        "ERRONEUS_WAVEFORM_TEST_FAILED".postln;
        status = 1;
    });
    File.delete(path);
    status.exit;
});
)
