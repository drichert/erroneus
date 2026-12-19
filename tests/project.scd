// Headless checks of project save/load (erroneus-project.scd): JSON writing,
// validation, sample path resolution, onset/selection and sequence restore, and
// a full save -> change everything -> load round trip. Placeholder tracks stand
// in for the synths (nil ignores .set), so no server or audio device is needed;
// the sample counts as already loaded, so loading the project keeps it.
(
var rate = 44100, seconds = 4, hits = [0.5, 1.0, 1.75, 2.5, 3.2];
var fail = { |msg| Error(msg).throw };
var root, sampleDir, projectDir, samplePath, data, file;
var seqShape = { |seq|
    ~erroneusSeqCompile.value(seq).collect({ |s| [s[\kind], s[\span], s[\beat], s[\tailBeats], s[\hits]] })
};

root = Platform.defaultTempDir +/+ "erroneus-project-test";
sampleDir = root +/+ "samples";
projectDir = root +/+ "songs";
[root, sampleDir, projectDir].do({ |d| File.mkdir(d); });
samplePath = sampleDir +/+ "hits.wav";
data = FloatArray.newClear(rate * seconds * 2);
hits.do({ |t|
    var start = (t * rate).asInteger;
    (rate * 0.25).asInteger.do({ |i|
        var v = sin(i * 0.1) * exp(i / -3000.0) * 0.8;
        data[(start + i) * 2] = v;
        data[((start + i) * 2) + 1] = v * 0.5;
    });
});
file = SoundFile.new.headerFormat_("WAV").sampleFormat_("float").numChannels_(2).sampleRate_(rate);
file.openWrite(samplePath);
file.writeData(data);
file.close;

~erroneusCompileOnly = true;
thisProcess.interpreter.executeFile("erroneus-v0.scd");
thisProcess.interpreter.executeFile("erroneus-waveform.scd");
thisProcess.interpreter.executeFile("erroneus-sequence.scd");
~erroneusAutosaveDir = root +/+ "autosave";
(~erroneusAutosaveDir +/+ "*").pathMatch.do({ |f| File.delete(f) });
File.mkdir(~erroneusAutosaveDir);
thisProcess.interpreter.executeFile("erroneus-project.scd");

// Autosave: writes only changes, only when idle, to its own folder; prunes old
// files; and an autosave reopens as an unsaved project. Runs after the load.
~autosaveTest = {
    var written, old, saved;
    try({
        if(~erroneusAutosaveNow.value.notNil, { fail.("opening a project is not a change to autosave") });
        ~erroneusSetParam.value(0, \amp, 0.25);
        ~erroneusProjectLoading = ~erroneusProjectToken;
        if(~erroneusAutosaveNow.value.notNil, { fail.("autosave must wait for a project load") });
        ~erroneusProjectLoading = nil;
        ~erroneusAutosaveEnabled = false;
        if(~erroneusAutosaveNow.value.notNil, { fail.("autosave can be turned off") });
        ~erroneusAutosaveEnabled = true;
        // Older files beyond the limit go; the current one stays.
        3.do({ |i| File.use(~erroneusAutosaveDir +/+ ("000000_00000" ++ i ++ "-old.erroneus"), "w", { |f| f.write("{}") }); });
        ~erroneusAutosaveKeep = 2;
        written = ~erroneusAutosaveNow.value;
        if(written.isNil or: { written.dirname != ~erroneusAutosaveDir } or: { written.endsWith("-song.erroneus").not }, {
            fail.("autosave file: " ++ written) });
        if(~erroneusAutosaveList.value != [written, ~erroneusAutosaveDir +/+ "000000_000002-old.erroneus"], {
            fail.("autosave pruning: " ++ ~erroneusAutosaveList.value) });
        saved = ~erroneusProjectDecode.value(File.use(written, "r", _.readAllString));
        if(saved.isNil or: { saved[\tracks][0][\params][\amp] != 0.25 }, { fail.("autosave content") });
        if(saved[\tracks][0][\sample][\path] != "../samples/hits.wav", { fail.("autosave sample path: " ++ saved[\tracks][0][\sample][\path]) });
        if(~erroneusAutosaveNow.value.notNil, { fail.("an unchanged state is not written again") });
        ~erroneusSetParam.value(0, \amp, 0.3);
        if(~erroneusAutosaveNow.value != written, { fail.("a session keeps writing its own file") });
        // A new engine session starts from its own baseline and file.
        ~erroneusSampleSession = ~erroneusSampleSession + 1;
        if(~erroneusAutosaveNow.value.notNil, { fail.("a new session starts unchanged") });
        if(~erroneusAutosaveFile.notNil, { fail.("a new session gets a new file") });
        ~erroneusSetParam.value(0, \amp, 0.9);
        ~erroneusRecoverAutosave.value(written, { |warnings|
            try({
                if(warnings.isNil or: { warnings.size > 0 }, { fail.("recover warnings: " ++ warnings) });
                if(~erroneusTrackParams[0][\amp] != 0.3, { fail.("recover did not restore the autosave") });
                if(~erroneusProjectPath.notNil, { fail.("a recovered autosave is unsaved, not the autosave file") });
                if(~erroneusAutosaveNow.value.notNil, { fail.("recovering is not a change to autosave") });
                "ERRONEUS_PROJECT_TEST_OK".postln;
            }, { |e| e.errorString.postln; "ERROR: project test failed".postln; });
            0.exit;
        });
    }, { |e| e.errorString.postln; "ERROR: project test failed".postln; 0.exit; });
};

~erroneusWaveformAnalyze.value(samplePath, nil, { |original|
    try({
        var text, project, again, entry, seq, before, fresh, track, projectPath, raw;

        // ---- JSON writer ----
        text = ~erroneusJsonEncode.value((s: "quote \" back\\ tab\t nl\n é", n: [1, 2.5, -0.75, nil, true, false], e: [], o: ()));
        again = text.parseJSON;
        if(again["s"] != "quote \" back\\ tab\t nl\n é", { fail.("string escaping: " ++ again["s"].cs) });
        if(again["n"] != ["1", "2.5", "-0.75", nil, "true", "false"], { fail.("scalars: " ++ again["n"].cs) });
        if(~erroneusJsonEncode.value((b: 1, a: 2)) != "{\n  \"a\": 2,\n  \"b\": 1\n}", { fail.("keys must be sorted") });

        // ---- Paths ----
        if(~erroneusProjectRelativePath.value("/a/b/c.wav", "/a/d") != "../b/c.wav", { fail.("relative path up") });
        if(~erroneusProjectRelativePath.value("/a/d/s/c.wav", "/a/d/") != "s/c.wav", { fail.("relative path down") });
        if(~erroneusProjectCleanPath.value("/a/./b/../c//d.wav") != "/a/c/d.wav", { fail.("clean path") });
        if(~erroneusProjectResolveSample.value((path: "../samples/hits.wav", absolutePath: "/nowhere/hits.wav"), projectDir) != samplePath, {
            fail.("resolve by relative path") });
        if(~erroneusProjectResolveSample.value((path: "gone/hits.wav", absolutePath: samplePath), projectDir) != samplePath, {
            fail.("resolve by absolute path") });
        if(~erroneusProjectResolveSample.value((path: "elsewhere/hits.wav"), sampleDir) != samplePath, {
            fail.("resolve by file name beside the project") });
        if(~erroneusProjectResolveSample.value((path: "gone.wav", absolutePath: "/nowhere/gone.wav"), projectDir).notNil, {
            fail.("missing sample must resolve to nil") });

        // ---- Validation ----
        if(~erroneusProjectDecode.value("{bad").notNil, { fail.("garbage must be rejected") });
        if(~erroneusProjectDecode.value("{\"format\": \"other\", \"version\": 1}").notNil, { fail.("wrong format must be rejected") });
        if(~erroneusProjectDecode.value("{\"format\": \"erroneus-project\", \"version\": 99}").notNil, { fail.("newer version must be rejected") });
        project = ~erroneusProjectDecode.value(
            "{\"format\": \"erroneus-project\", \"version\": 1, \"transport\": {\"bpm\": 900},"
            ++ " \"tracks\": [{\"params\": {\"amp\": 5, \"root\": \"x\"}, \"playback\": {\"mode\": \"bogus\", \"beats\": 8}, \"grainDivision\": 3}]}"
        );
        if(project.isNil, { fail.("minimal file must load") });
        if(project[\transport][\bpm] != 300, { fail.("bpm must clamp") });
        track = project[\tracks][0];
        if(track[\params][\amp] != 1 or: { track[\params][\root] != 55 }, { fail.("params must clamp or default") });
        if(track[\playback][\mode] != \free or: { ~erroneusLoopBeats.includes(track[\playback][\beats]).not }, {
            fail.("playback must validate (beats must be the list's own value)") });
        if(track[\grainDivision] != 0, { fail.("invalid grain division must default") });
        if(track[\eq][\module] != \eq550 or: { track[\eq][\settings][\eq550][\lmfGain] != 0 }, {
            fail.("a file without EQ loads the default module, flat") });
        track = ~erroneusProjectDecode.value(
            "{\"format\": \"erroneus-project\", \"version\": 1, \"tracks\": [{\"eq\": {\"module\": \"nope\","
            ++ " \"settings\": {\"eq550\": {\"hfGain\": \"5\", \"lfFreq\": 99999}, \"nope\": {\"x\": 1}}}}]}"
        )[\tracks][0][\eq];
        if(track[\module] != \eq550 or: { track[\settings][\nope].notNil }, { fail.("unknown EQ modules must be dropped") });
        if(track[\settings][\eq550][\hfGain] != 4 or: { track[\settings][\eq550][\lfFreq] != 400 }, {
            fail.("EQ values must snap to their steps") });
        if(project[\tracks][0][\filter][\module] != \multimode
            or: { project[\tracks][0][\filter][\settings][\ladder][\cutoff] != 20000 }, {
            fail.("a file without a filter loads the default model, open") });
        track = ~erroneusProjectDecode.value(
            "{\"format\": \"erroneus-project\", \"version\": 1, \"tracks\": [{\"filter\": {\"module\": \"comb\","
            ++ " \"settings\": {\"comb\": {\"freq\": 99999, \"feedback\": \"-0.5\"}, \"multimode\": {\"mode\": 2.7}}}}]}"
        )[\tracks][0][\filter];
        if(track[\module] != \comb or: { track[\settings][\comb][\freq] != 5000 } or: { track[\settings][\comb][\feedback] != -0.5 }
            or: { track[\settings][\multimode][\mode] != 3 }, { fail.("filter values must clip or snap: " ++ track) });
        if(project[\tracks][3][\params][\pitch] != -0.75, { fail.("missing tracks must take their defaults") });
        if(project[\tracks][0][\envs][3][\division] != 0.5 or: { project[\tracks][0][\envs][0][\target] != 0 }, {
            fail.("a file without envelopes loads their defaults") });
        track = ~erroneusProjectDecode.value(
            "{\"format\": \"erroneus-project\", \"version\": 1, \"tracks\": [{\"mods\": [{\"target\": 13}],"
            ++ " \"envs\": [{\"target\": 99, \"depth\": -3, \"division\": 3, \"attack\": 0.3, \"trigger\": \"x\"},"
            ++ " {\"sync\": 0, \"attack\": 0.3, \"gate\": 100}]}]}"
        )[\tracks][0];
        if(track[\mods][0][\target] != 13, { fail.("Grain sync is a modulation destination") });
        ~ranges = ~erroneusProjectDecode.value("{\"format\": \"erroneus-project\", \"version\": 1, \"tracks\": [{\"modRanges\":"
            ++ " {\"filterCutoff\": 99, \"grainSync\": 2.6, \"position\": \"x\"}}]}")[\tracks][0][\modRanges];
        if(~ranges[\filterCutoff] != 10 or: { ~ranges[\grainSync] != 3 } or: { ~ranges[\position] != 0.3 } or: { ~ranges[\density] != 20 }, {
            fail.("modulation ranges must clip, round or default: " ++ ~ranges) });
        if(~erroneusProjectDecode.value("{\"format\": \"erroneus-project\", \"version\": 1, \"tracks\": [{\"mods\": [{\"target\": 14}]}]}")
            [\tracks][0][\mods][0][\target] != 14, { fail.("Filter cutoff is a modulation destination") });
        if(track[\envs][0][\target] != 14 or: { track[\envs][0][\depth] != -1 } or: { track[\envs][0][\division] != 4 }
            or: { track[\envs][0][\attack] != 0.25 } or: { track[\envs][0][\trigger] != 0 }, {
            fail.("envelope values must clip, snap or default: " ++ track[\envs][0]) });
        if(track[\envs][1][\sync] != 0 or: { track[\envs][1][\attack] != 0.3 } or: { track[\envs][1][\gate] != 16 }, {
            fail.("envelope times in seconds must not snap to beats: " ++ track[\envs][1]) });

        // ---- A running session, faked ----
        ~erroneusTracks = Array.fill(4, nil);
        ~erroneusSampleSession = 1;
        ~erroneusSampleGeneration = [1, 0, 0, 0];
        ~erroneusSamplePaths = [samplePath, nil, nil, nil];
        ~erroneusSampleStatus = ["Sample: hits.wav", "No sample loaded", "No sample loaded", "No sample loaded"];
        ~erroneusSampleNormalized = [false, true, true, true];
        ~erroneusTrackMutes = [0, 1, 0, 0];
        ~erroneusTrackDivisions = [4, 0, 0, 0];
        ~erroneusPlaybackModes = [4, 0, 0, 0];
        ~erroneusPlaybackBeats = [8, 4, 4, 4];
        ~erroneusDirectRates = [-0.5, 1, 1, 1];
        ~erroneusEdgeFades = [[10, 20], [2, 2], [2, 2], [2, 2]];
        ~erroneusSnapOnsets = [true, false, false, false];
        ~erroneusPadTimings = [1, 0, 0, 0];
        ~erroneusSetTempo.value(133.5);
        ~erroneusClockRunning = 0;
        ~erroneusMetronomeLevel = 0.07;
        ~erroneusSetParam.value(0, \amp, 0.5);
        ~erroneusSetParam.value(2, \grainDur, 0.9);
        ~erroneusSetParam.value(0, \mod2Target, 3);
        ~erroneusSetParam.value(0, \mod2Depth, 0.4);
        ~erroneusSetModSyncDivision.value(0, 0, 8);
        ~erroneusSetModRange.value(0, ~erroneusModTargetFilterCutoff, 3.5);
        ~erroneusSetModRange.value(0, 1, 0.05);
        ~erroneusSetEnvParam.value(0, 1, \target, 13);
        ~erroneusSetEnvParam.value(0, 1, \depth, -0.6);
        ~erroneusSetEnvParam.value(0, 1, \trigger, 2);
        ~erroneusSetEnvParam.value(0, 1, \division, 8);
        ~erroneusSetEnvParam.value(0, 1, \attack, 0.2); // synced: snaps to 1/4 beat
        ~erroneusSetEnvSync.value(0, 3, 0);              // 1 beat at 133.5 BPM -> seconds
        if(~erroneusTrackParams[0][\env2Attack] != 0.25, { fail.("synced envelope times snap to beat steps") });
        if((~erroneusTrackParams[0][\env4Attack] - (0.25 * 60 / 133.5)).abs > 1e-6 or: { ~erroneusTrackParams[0][\env4Sync] != 0 }, {
            fail.("switching an envelope to seconds converts its times at the tempo") });
        ~erroneusSetEqParam.value(0, \lmfGain, 9);
        ~erroneusSetEqParam.value(0, \hfShelf, 1);
        ~erroneusSetEqModule.value(2, \off);
        ~erroneusSetEqParam.value(2, \lfFreq, 40, \eq550);
        ~erroneusSetFilterModule.value(1, \ladder);
        ~erroneusSetFilterParam.value(1, \cutoff, 812.5);
        ~erroneusSetFilterParam.value(1, \res, 0.3, \multimode);

        entry = original;
        entry[\key] = [1, 1, samplePath];
        ~erroneusWaveforms = [entry, nil, nil, nil];
        entry[\sensitivity] = 0.7;
        ~erroneusWaveformRecompute.value(entry);
        if(entry[\onsets].size < 4, { fail.("test file needs onsets: " ++ entry[\onsets]) });
        ~erroneusWaveformAddMarker.value(entry, (0.25 * rate).asInteger);
        ~erroneusWaveformMoveMarker.value(entry, entry[\detected][1], entry[\detected][1] + 900);
        ~erroneusWaveformRemoveMarker.value(entry, entry[\detected][2]);
        ~erroneusWaveformSelect.value(entry, 1);
        ~erroneusWaveformSelect.value(entry, 3, \toggle);
        ~erroneusWaveformSetSave.value(entry);
        ~erroneusWaveformSelect.value(entry, 2);
        ~erroneusWaveformSetSave.value(entry, "Fills");
        ~erroneusWaveformSetSlot.value(entry, \a, 0);
        ~erroneusWaveformSetSlot.value(entry, \b, 1);
        ~erroneusWaveformSetMorph.value(entry, 0.25);
        before = (sets: entry[\sets].collect({ |s| [s[\name], s[\spans]] }),
            onsets: entry[\onsets].copy, selected: entry[\selected].copy, moves: entry[\moves].collect(_.copy));

        seq = ~erroneusSeqFor.value(0);
        ~erroneusSeqSync.value(seq, ~erroneusWaveformSelectedSpans.value(0));
        ~erroneusSeqInsertRest.value(seq, 1);
        ~erroneusSeqDuplicate.value(seq, seq[\steps][0][\id]);
        ~erroneusSeqSetTail.value(seq, seq[\steps][0][\id], 1.5);
        ~erroneusSeqSetRepeat.value(seq, seq[\steps].last[\id], (rate: 6, decay: 0.8, seed: 3));
        ~erroneusSeqSetStepDiv.value(seq, 2);
        before[\seq] = seqShape.value(seq);

        // ---- Save, and the file reads back to the same project ----
        projectPath = ~erroneusSaveProject.value(projectDir +/+ "song");
        if(projectPath != (projectDir +/+ "song.erroneus"), { fail.("save must add the extension: " ++ projectPath) });
        text = File.use(projectPath, "r", { |f| f.readAllString });
        project = ~erroneusProjectDecode.value(text);
        if(~erroneusJsonEncode.value(project) ++ "\n" != text, { fail.("a saved file must read back unchanged") });
        raw = text.parseJSON;
        if(raw["tracks"][0]["sample"]["path"] != "../samples/hits.wav", { fail.("sample path must be relative: " ++ raw["tracks"][0]["sample"]["path"]) });
        if(raw["tracks"][0]["playback"]["mode"] != "syncAll", { fail.("modes are stored by name") });
        if(raw["tracks"][1]["sample"].notNil or: { raw["tracks"][1]["sequence"].notNil }, { fail.("an empty track stores no sample state") });
        if(text.contains("bufnum") or: { text.contains("nodeID") }, { fail.("runtime IDs must not be saved") });
        if(raw["tracks"][0]["selectionSets"]["sets"].collect(_["name"]) != ["Set 1", "Fills"]
            or: { raw["tracks"][0]["selectionSets"]["a"] != "0" } or: { raw["tracks"][0]["selectionSets"]["b"] != "1" }, {
            fail.("selection sets not saved: " ++ raw["tracks"][0]["selectionSets"]) });
        if(raw["tracks"][1]["selectionSets"].notNil, { fail.("an empty track stores no selection sets") });
        track = ~erroneusProjectDecode.value(
            "{\"format\": \"erroneus-project\", \"version\": 1, \"tracks\": [{\"sample\": {\"path\": \"x.wav\"},"
            ++ " \"selectionSets\": {\"sets\": [{\"spans\": [[5, 2], [0, 10]]}], \"a\": 3, \"b\": 0, \"morph\": 7}}]}"
        )[\tracks][0][\selectionSets];
        if(track[\sets] != [(name: "Set 1", spans: [[0, 10]])] or: { track[\a].notNil } or: { track[\b] != 0 } or: { track[\morph] != 1 }, {
            fail.("selection sets must validate: " ++ track) });

        // ---- Restore onto a fresh analysis of the same file ----
        ~erroneusWaveformAnalyze.value(samplePath, nil, { |freshEntry|
            try({
                var missing;
                fresh = freshEntry;
                missing = ~erroneusProjectRestoreOnsets.value(fresh, project[\tracks][0][\onsets]);
                if(missing != 0, { fail.("selection lost " ++ missing ++ " regions") });
                if(fresh[\onsets] != before[\onsets], { fail.("onsets differ: " ++ fresh[\onsets] ++ " vs " ++ before[\onsets]) });
                if(fresh[\selected] != before[\selected], { fail.("selection differs") });
                if(fresh[\moves] != before[\moves], { fail.("moved markers differ") });

                // ---- Change everything, then load the project file ----
                ~erroneusSetTempo.value(90);
                ~erroneusClockRunning = 1;
                ~erroneusSetParam.value(0, \amp, 0.1);
                ~erroneusSetParam.value(2, \grainDur, 0.22);
                ~erroneusSetParam.value(0, \mod2Target, 0);
                ~erroneusSetModSyncDivision.value(0, 0, 0);
                ~erroneusResetEnv.value(0, 1);
                ~erroneusResetModRanges.value(0);
                if(~erroneusTrackParams[0][\modRange14] != 10, { fail.("ranges reset to defaults") });
                ~erroneusSetEnvSync.value(0, 3, 1);
                ~erroneusResetEq.value(0);
                ~erroneusResetEq.value(2);
                ~erroneusResetFilter.value(1);
                ~erroneusSetTrackMute.value(1, 0);
                ~erroneusSetTrackDivision.value(0, 0);
                ~erroneusSetSamplePlayback.value(0, 0, 4);
                ~erroneusSetDirectRate.value(0, 1);
                ~erroneusSetEdgeFade.value(0, 2, 2);
                ~erroneusSnapOnsets[0] = false;
                ~erroneusSetPadTiming.value(0, 0);
                entry[\sensitivity] = 0.2;
                ~erroneusWaveformRecompute.value(entry);
                entry[\added] = []; entry[\removed] = []; entry[\moves] = [];
                ~erroneusSequences[0] = nil;
                entry[\sets] = []; entry[\setA] = nil; entry[\setB] = nil; entry[\morph] = 0;

                ~erroneusLoadProject.value(projectPath, { |warnings|
                    try({
                        var restored;
                        if(warnings.isNil or: { warnings.size > 0 }, { fail.("load warnings: " ++ warnings) });
                        if(~erroneusBPM != 133.5 or: { ~erroneusClockRunning != 0 }, { fail.("transport not restored") });
                        if(~erroneusTrackParams[0][\amp] != 0.5 or: { ~erroneusTrackParams[2][\grainDur] != 0.9 }, { fail.("params not restored") });
                        if(~erroneusTrackParams[0][\mod2Target] != 3 or: { ~erroneusTrackParams[0][\mod1SyncDivision] != 8 }, {
                            fail.("modulators not restored") });
                        if(~erroneusTrackParams[0][\env2Target] != 13 or: { ~erroneusTrackParams[0][\env2Depth] != -0.6 }
                            or: { ~erroneusTrackParams[0][\env2Trigger] != 2 } or: { ~erroneusTrackParams[0][\env2Division] != 8 }
                            or: { ~erroneusTrackParams[0][\env2Attack] != 0.25 } or: { ~erroneusTrackParams[0][\env4Sync] != 0 }
                            or: { (~erroneusTrackParams[0][\env4Attack] - (0.25 * 60 / 133.5)).abs > 1e-6 }, {
                            fail.("envelopes not restored") });
                        if(~erroneusTrackParams[0][\modRange14] != 3.5 or: { ~erroneusTrackParams[0][\modRange1] != 0.05 }
                            or: { ~erroneusTrackParams[0][\modRange2] != 20 }, { fail.("modulation ranges not restored") });
                        if(~erroneusInsertStates[\eq][0][\settings][\eq550][\lmfGain] != 9 or: { ~erroneusInsertStates[\eq][0][\settings][\eq550][\hfShelf] != 1 }
                            or: { ~erroneusInsertStates[\eq][2][\module] != \off } or: { ~erroneusInsertStates[\eq][2][\settings][\eq550][\lfFreq] != 40 }, {
                            fail.("EQ not restored: " ++ ~erroneusInsertStates[\eq]) });
                        if(~erroneusInsertStates[\filter][1][\module] != \ladder
                            or: { ~erroneusInsertStates[\filter][1][\settings][\ladder][\cutoff] != 812.5 }
                            or: { ~erroneusInsertStates[\filter][1][\settings][\multimode][\res] != 0.3 }, {
                            fail.("filter not restored: " ++ ~erroneusInsertStates[\filter][1]) });
                        if(~erroneusTrackMutes != [0, 1, 0, 0] or: { ~erroneusTrackDivisions[0] != 4 }, { fail.("mute/grain sync not restored") });
                        if(~erroneusPlaybackModes[0] != 4 or: { ~erroneusPlaybackBeats[0] != 8 } or: { ~erroneusDirectRates[0] != -0.5 }
                            or: { ~erroneusEdgeFades[0] != [10, 20] } or: { ~erroneusSnapOnsets[0].not }
                            or: { ~erroneusPadTimings != [1, 0, 0, 0] }, { fail.("playback not restored") });
                        if(~erroneusWaveforms[0] !== entry, { fail.("a kept sample must keep its analysis") });
                        if(entry[\sensitivity] != 0.7 or: { entry[\onsets] != before[\onsets] } or: { entry[\selected] != before[\selected] }, {
                            fail.("onsets/selection not restored") });
                        if(entry[\sets].collect({ |s| [s[\name], s[\spans]] }) != before[\sets]
                            or: { entry[\setA] != entry[\sets][0][\id] } or: { entry[\setB] != entry[\sets][1][\id] }
                            or: { entry[\morph] != 0.25 }, { fail.("selection sets not restored") });
                        restored = ~erroneusSequences[0];
                        if(restored.isNil or: { seqShape.value(restored) != before[\seq] }, { fail.("sequence not restored") });
                        if(restored[\undo].size != 0, { fail.("a loaded sequence starts with no undo history") });
                        ~autosaveTest.value;
                    }, { |e| e.errorString.postln; "ERROR: project test failed".postln; 0.exit; });
                });
            }, { |e| e.errorString.postln; "ERROR: project test failed".postln; 0.exit; });
        });
    }, { |e| e.errorString.postln; e.dumpBackTrace; "ERROR: project test failed".postln; 0.exit; });
});
AppClock.sched(50, { "ERROR: project test timed out".postln; 0.exit; });
)
