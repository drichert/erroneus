# Erroneus

An open-source experimental performance instrument written in SuperCollider. Erroneus is built for granular transformation, rhythmic manipulation, live capture, sample mangling, modulation, and productive musical accidents.

**Status:** v0.6 stereo sample/stem experiment (pending CI and hardware listening). The earlier engine baseline was accepted after local audio, capture, sample and modulation checks on the Latitude 7300 (approximately 23% reported peak server CPU); reported peak rose toward 30% during subsequent clock experiments. The clock and new stereo transport still require hardware validation.

## Design direction

Erroneus explores **gesturally induced chaos**: musical structures that arise through the interaction of audio, modulation, feedback, and performance gestures. Stereo sample channels, native-rate stem launching and beat synchronization are now experimental features. Pitch-preserving time stretching, glitch-heavy cutting engines and radical A/B configuration interpolation remain design goals.

The instrument favors unexpected results that can be discovered, captured, and developed. It is not intended as a clone of any particular hardware sampler.

## Start playing

1. Install SuperCollider on Linux and configure a working audio server (PipeWire/JACK/ALSA).
2. Open `erroneus-v0.scd` in SuperCollider IDE and evaluate the main parenthesized block.
3. Wait for `Erroneus v0.6 running` in the post window.
4. Evaluate any of the control examples at the end of the file.
5. For live slider testing, open `erroneus-gui.scd` in the SuperCollider IDE and evaluate the parenthesized block after the four tracks are running. The GUI opens automatically.
6. For audio files, evaluate `erroneus-sample-gui.scd` (it loads `erroneus-waveform.scd` itself) to open the four-track sample manager with waveform displays.
7. Stop using `~erroneusStop.value;`.

No audio files required: each track has its own simple built-in source. You can switch a track to live stereo input with `~erroneusTracks[3].set(\sourceMode, 1);`.

**Safety:** Start with low headphone/speaker volume. Feedback is clipped and limited, but the instrument is experimental.

## Features in the first prototype

- Four independently controllable stereo-output tracks with eight-second mono circular capture buffers.
- A shared server-side 4/4 musical clock (30–300 BPM) with opt-in synchronized grain triggering and common native-rate stem launch/reset.
- Per-track full-file mono/stereo sample loading with a configurable session memory budget, paired stereo file buffers and preserved mono live capture.
- Granular playback with position, scan speed, random drift, density, duration, and pitch.
- An eight-mode per-track resonator bank, smooth distortion, and stereo reverb.
- Filtered and bounded recirculation of processed audio into the recording buffer.
- Capture freeze, independently of the read-head scan.
- A usable self-generating sound source for testing without samples or external hardware.

### Key controls

| Parameter | Meaning |
| --- | --- |
| `freeze` | 1 stops recording, 0 resumes |
| `position` | Live input capture: delay behind recording head (0 = recent, 0.5 = about 4 s ago); sample and internal synth capture: absolute buffer position. |
| `scanHz` | Relative scan offset, in signed cycles per second. Default 0 holds a constant live-input look-back delay. |
| `spray` | Random position drift as buffer fraction |
| `density` | Average grains per second |
| `grainDur` | Grain duration in seconds |
| `pitch` | Signed grain playback rate |
| `grainMix` | Direct material versus granulated material |
| `ringMix` | Resonator bank mix |
| `root` | Base resonator frequency |
| `ringTime` | Resonator decay |
| `drive` | Distortion strength |
| `space` | Reverb wet mix |
| `feedback` | Bounded return level to the capture buffer |
| `evolve` | Built-in random modulation depth |
| `amp` | Per-track level |
| `sourceMode` | 0 = synthesized internal source; 1 = live stereo input |
| `inputGain` | Live-input gain only, 0–2×; default 0.25× (approximately -12 dB). Smoothed over 40 ms. |

## Main panel (all four tracks)

`erroneus-main-gui.scd` opens a consolidated panel: one column per track (capture freeze, source, grain sync, reset, and all 16 sliders), with master BPM/transport and SILENCE ALL on top. The **Samples...** and **Modulation...** buttons open the existing sample and modulation dialogs. It keeps its own state, so it can run alongside or instead of `erroneus-gui.scd`, which is unchanged.

## Slider testing panel

The optional `erroneus-gui.scd` opens a simple track-selectable control panel, no extra dependencies. It contains 16 continuously adjustable sliders with current numeric values, plus capture freeze, source selection, reset track, and SILENCE ALL buttons.

Choose a track with the top-left menu. Drag sliders and listen to whether changes feel smooth, stepped, or abrupt. The panel keeps separate parameter values for each track when you switch, but it **does not poll the server** for commands changed elsewhere, so it should be the sole control surface during a fluidity test.

**Recommended listening sequence:** isolate grains with `ringMix = 0`, `drive = 0`, `feedback = 0`, `space = 0`, then sweep grain length, pitch, scan, and density. Add resonance, drive, and feedback back one at a time. The SILENCE ALL button sets all track levels and feedback to zero; Reset track restores initial levels and parameters for the selected track. Start at low monitoring volume.

### Live input gain staging

Each track now has its own **Input gain x** slider in `erroneus-gui.scd`. It applies **only to `SoundIn`**, before the live signal is blended with the internal source, recorded into the circular buffer, granulated, or sent through processing and feedback. It does **not** change the built-in synth level or the track's final `Level` control.

- `0` mutes live input; `0.25` is the default (about -12 dB); `1.0` is unity; `2.0` is +6 dB.
- A 40 ms server-side ramp avoids abrupt level changes when moving the slider.
- Select **Source: Input**, start with Input gain at 0.25 or lower, and bring up the track level cautiously. Every track receives the same two hardware input channels, so assigning multiple tracks to live input adds their processed outputs together.
- **Important:** this gain control cannot repair distortion that has already clipped at your audio interface's ADC or earlier in the OS audio path. If a quiet setting still sounds flattened or crunchy with `grainMix = 0`, `ringMix = 0`, `drive = 0`, `feedback = 0` and `space = 0`, reduce the hardware/OS input gain instead.

Direct control example:

```supercollider
~erroneusTracks[0].set(\sourceMode, 1, \inputGain, 0.25);
```

## Four-modulator system (v0.2 experiment)

Each track has **four independent, server-side control-rate modulators**. Every slot has its own waveform, destination, speed, and depth. The modulation GUI is a second panel, so you can keep the original base-parameter sliders visible.

With the audio engine running, open `erroneus-mod-gui.scd` in SuperCollider IDE and evaluate its parenthesized block (the same procedure as `erroneus-gui.scd`). Use the track menu to select an independent set of four slots.

- **Sources:** sine LFO, triangle LFO, stepped random, smoothly interpolated random, and periodically triggered positive decay envelope.
- **Destinations:** Off, position, density, grain length/pitch, scan speed, position drift, grain mix, resonance mix, resonator pitch/decay, drive, reverb, and feedback.
- **Range:** speed 0.03–12 Hz in the GUI (20 Hz max in the engine), depth 0–1. For the envelope, speed is the repeat-trigger rate. Stepped random is intentionally discontinuous.
- **Safety:** all slots start Off, depth 0. Matching destinations sum and clip to +/-1. Final destinations enforce safe ranges, including feedback at 0–0.85.
- **Architecture:** LFO generation and routing run in scsynth; moving GUI widgets sends parameter updates but no high-rate modulation events.

The panel retains only GUI-originated values; direct `Synth.set` commands do not sync the display. If you restart the engine, re-evaluate the modulation panel to reinitialize its state.

### First listening exercise

On track 1, route sine to **Position**, set rate **0.12 Hz** and depth **0.2**. Slowly increase depth toward 0.5, then compare **Smooth random** and **Stepped random**. Route a **Pulse envelope** to resonance mix at 1–2 Hz for periodic swelling.

Equivalent control message:

```supercollider
~erroneusTracks[0].set(
    \mod1Wave, 0, \mod1Target, 1,
    \mod1Rate, 0.12, \mod1Depth, 0.2
);
```

Set `\mod1Depth` or `\mod1Target` to zero to silence/disconnect that slot. The **Disable track** button zeros all four depths of the selected track; **Reset track mods** restores its defaults. Work at low output level when exploring feedback and drive.

Modulation of other modulators, freeze, input selection, and clock sync are outside this first milestone.

## Sample loading, stereo channels and native-rate stems (v0.6 experiment)

Open `erroneus-sample-gui.scd` after starting the engine. Each track has **Load file**, **Use sample**, **Use capture**, and **Unload** controls.

`erroneus-waveform.scd` is a library with no window of its own; the sample GUI loads it. Loaded samples are drawn as waveforms with detected onsets as orange vertical lines; the spans between lines are regions. Click a region to select it, **ctrl-click** to add or remove regions (non-adjacent selections are fine), **shift-click** to extend from the last clicked region. The **Onset sens.** slider re-runs detection (and clears the selection); **Select all** and **Clear** act on the whole track. **Zoom** is horizontal only: the mouse wheel zooms around the cursor, shift-wheel or right-drag (or alt-drag) pans, and the **+**, **-**, **Fit** and **Sel** buttons zoom in, out, to the whole file, and to the selected regions. A scrollbar under each waveform shows where the visible range sits in the file: drag the bar to scroll, drag its ends to zoom. Files longer than 30 seconds open on their first 30 seconds; **Fit** shows the whole file. Selected spans are available to other code as `~erroneusWaveformSelectedSpans.value(track)`, a list of `[startFrame, endFrame]` pairs. Selection does not yet change playback.

- WAV/AIFF files load **in full, without truncation**. Mono files use one buffer for both output channels (dual mono). Stereo files load separate left/right mono buffers so both direct playback and granulation retain the source's stereo information. Files with more than two channels use the first two.
- Erroneus uses a configurable **768 MiB default sample-memory budget**, counting all active, loading and retiring buffers. Set `~erroneusSampleMemoryBudgetMiB = 1024;` before starting (or change it while running) to raise the limit. A file that would exceed the budget is rejected, not partially loaded. A 48 kHz, 5-minute stereo file consumes about 110 MiB; four consume about 440 MiB before replacement headroom. Audio buffer contents are 32-bit floats regardless of original file bit depth.
- `BufRd` uses floating-point frame positions and is limited to **16,777,216 frames per file** in this implementation (about 5 minutes 50 seconds at 48 kHz). Larger files are explicitly rejected, not silently clipped. Disk streaming / segmented long-file playback is future work.
- Loading is asynchronous. Stereo channel buffers are installed together after both complete. A superseded load cannot replace the latest file; retired buffers are released only after server synchronization.
- Selecting Sample lets direct playback and grain processing use the file; selecting Capture restores the preserved eight-second **mono** ring buffer. Writing into capture is paused while a sample plays and resumes on return when freeze is off. Feedback still downmixes to mono for capture.
- Source replacement and mode changes are not crossfaded or quantized yet, so clicks remain possible. No persistence, sample normalization or disk streaming yet.

**Stem mode** plays the entire file at its original pitch and speed, with the same server-side downbeat across all tracks. It loops at the original file length rather than at the clock's 64-beat cycle. Pause holds its playhead, resume continues, and Reset clock returns all stems to frame zero. Importantly, different-length stem files will eventually drift apart after their respective loop boundaries; use aligned, equal-length exports for full-track remixes.

Use **Launch loaded stems** in the sample panel or evaluate:

```supercollider
~erroneusLoadSample.value(0, "/absolute/path/to/drums.wav");
~erroneusLoadSample.value(1, "/absolute/path/to/bass.wav");
~erroneusLoadSample.value(2, "/absolute/path/to/vocals.wav");
~erroneusLoadSample.value(3, "/absolute/path/to/music.wav");
// After all four show Sample loaded:
~erroneusLaunchStems.value; // Select Stem for loaded tracks + shared reset
~erroneusSetClockRunning.value(0); // Hold all stem playheads
~erroneusSetClockRunning.value(1); // Resume in sync
~erroneusResetClock.value;         // Rewind to shared downbeat
~erroneusUseCapture.value(0);      // Switch only track 1 to mono capture
~erroneusUseSample.value(0);       // Switch back to its retained file
~erroneusUnloadSample.value(0);    // Free that track's file buffers
```

**Memory note:** while replacing a sample, old and new buffers overlap temporarily, so a replacement near the memory limit may be rejected. Unload or raise the budget if sufficient physical RAM is available. This is an in-RAM instrument, not a disk-streaming stem player.

### Position reference by source (v0.4 experiment)

- **Input + Capture:** Position is a look-back distance behind the continually advancing eight-second circular recording head. At Position 0.5, the granular reader targets about four seconds behind the latest recording. At Scan Hz 0, that time delay remains steady as new audio arrives.
- **Synth + Capture:** Position remains an absolute fraction of the circular capture buffer, matching the original behavior.
- **Loaded sample:** Position stays absolute within the loaded file, regardless of the Source button.
- **Freeze:** Stops both buffer writing and the mirrored recording-head reference. Position then navigates the preserved audio relative to the frozen head.
- **Scan and drift:** These still offset the granular read location. The default Scan Hz is now 0, rather than 0.015.

Near Position 0, grains can collide with the active recording location and produce unstable fragments. The recording-head reference is derived from a separate audio-rate phasor using the identical run gate as RecordBuf, not by querying RecordBuf's internal cursor. Verify alignment, freeze behavior and source switching with real audio before treating it as sample-accurate.

**Hands-on test:** Set Source to Input, Use capture, Scan Hz to 0, Position to 0.5, and Grain mix to 1; play a transient, then listen approximately four seconds later. Freeze and move Position to explore the held eight-second window. Repeat with a file and verify Position 0.5 finds its midpoint.

### Performance input direction

Keyboard and mouse are baseline devices for the next gesture surface. An older Wacom Bamboo/Intuos tablet should initially act through mouse-compatible X/Y movement, with pressure and pen buttons explored later through an optional Linux input-to-OSC adapter if supported by the model. Physical MPD32 mapping remains optional. Avoid hard-wiring device events into SynthDefs: gesture sources should converge on a shared set of performance commands and parameters. See ARCHITECTURE.md.
## Shared musical clock (v0.5 experiment)

Erroneus has **one audio-server transport** for all four tracks. The clock publishes shared beat phase, fixed 4/4 bar phase, a reset pulse and a running gate on four private audio-bus channels. All four tracks use that same clock. Grain onsets and each of four modulation slots may be synchronized independently; the default remains free-running.

The default is **120 BPM in 4/4**. With the engine running, evaluate these commands in the SuperCollider IDE:

~~~supercollider
~erroneusSetTempo.value(128);                  // Global tempo, 30–300 BPM
~erroneusSetTrackDivision.value(0, 4);         // Track 1 grains on sixteenth notes
~erroneusSetTrackDivision.value(1, 2);         // Track 2 grains on eighth notes
~erroneusSetModSyncDivision.value(0, 0, 4);    // Track 1 mod 1: one cycle per beat
~erroneusSetModSyncDivision.value(0, 1, 1);    // Track 1 mod 2: one cycle per bar
~erroneusSetModSyncDivision.value(0, 0, 0);    // Mod 1 back to free-running Hz
~erroneusSetTrackDivision.value(0, 0);         // Track 1 grains free-run again
~erroneusSetClockRunning.value(0);             // Pause quantized events, not audio
~erroneusSetClockRunning.value(1);             // Resume at held phase
~erroneusResetClock.value;                     // Reset all synced tracks to downbeat
~~~

**Grain divisions:** 0 (free) or 1, 2, 4, 8, 16 *grains per beat*. **Modulator divisions:** 0 (free-running Hz) or 1, 2, 4, 8, 16 *cycles per four-beat bar*. Track and modulation slot indices both start at zero. Set a modulation destination and nonzero depth in the existing modulation GUI before trying a synchronized modulator; the sync command changes timing, not routing.

Tempo changes preserve the current beat/bar phase. Reset produces a new downbeat while playing; resetting while paused positions the clock at the bar start without sounding an event. Pause holds musical phase and stops quantized grain triggers and new synced random/envelope events. Direct playback, capture and free-running modulations continue; existing envelope and smoothing tails can decay. Engine restart resets the musical phase. Subdivision changes mid-beat are not quantized and may cause an immediate additional event.

Direct loaded sample playback can lock to the shared clock; full-length native-rate stereo stems can also launch together. Granular position, capture, scan, pitch-preserving stretching and external MIDI sync remain separate work.

### Clock listening checklist

Load percussive material on two tracks, use mostly wet grains, and set divisions 2 and 4. Check shared beat boundaries while changing tempo 80 → 128 → 170 BPM. Pause/resume/reset, then return one track to free-running grains. Route an audible modulator and compare 1 versus 4 cycles/bar. Finally check capture/sample switching and CPU. The headless math-reference test is **not** proof of sample-accurate real-time behavior.

### Master transport in the main panel

Master BPM is global (30–300 BPM); type a value and press Enter or adjust the number box. Pause/Resume clock holds or resumes the shared phase, and Reset clock returns synchronized paths to the downbeat. Free-running audio is not muted by clock pause. Track selection and Reset track do not change the global tempo.

### Grain sync in the main panel

Choose Grain sync for the selected track: Free (Dust), quarter, eighth, sixteenth, 1/32 or 1/64. The density slider is disabled while clocked and its prior setting is retained when returning to Free. Reset track restores Free. Grain sync controls onset timing only; sample playback sync is a separate control in the sample panel.

### Deterministic sample playback

The sample panel includes Free, Sync (resample), Retrigger and Stem (native) modes. Sync/Retrigger support loop lengths of 1, 2, 4, 8, 16, 32 or 64 beats. Free retains the original independent loop. Sync fits the entire loaded sample into the chosen duration, changing pitch with speed. Retrigger waits for the next matching grid boundary and plays the file at its original rate, truncating at the next boundary or leaving silence if it ends early. Stem loops the complete file at native rate, including beyond 64 beats. Sync, Retrigger and Stem follow transport pause. Clock reset also rewinds stems. The click is off by default; use Click on and Reset clock in the sample panel.

For timing tests, load a trimmed drum loop, set Grain Mix, resonance mix, reverb, feedback and modulation depths to zero, select Sync and the correct number of beats, turn on the click, then reset the clock. Use a second loop with the same or another supported beat length. Change BPM and listen for alignment. Switch to Retrigger to compare native-rate playback. Direct sample playback is independent of the grain position, pitch, density and Dust trigger controls. Sync is resampling, not pitch-preserving stretching. Mode/length changes can jump the playhead and click; the current implementation is not a quantized launch system. Loop lengths are deliberately restricted to powers of two.

```supercollider
~erroneusSetSamplePlayback.value(0, 1, 4); // track 1, Sync, four beats
~erroneusSetSamplePlayback.value(1, 2, 8); // track 2, Retrigger, eight beats
~erroneusSetMetronome.value(0.07);
~erroneusResetClock.value;
```

## Validation

The repository includes `tests/compile.scd` and a GitHub Actions workflow.

From the repository root with `sclang` installed:

```bash
QT_QPA_PLATFORM=offscreen sclang -D tests/compile.scd
```

It compiles the actual `\erroneusTrack` and `\erroneusClock` SynthDefs, including its UGen graph, parses all three GUI sources, and opens/closes all three windows under a virtual display. It checks `ERRONEUS_CLOCK_COMPILE_OK`, `ERRONEUS_CLOCK_REFERENCE_OK`, `ERRONEUS_COMPILE_OK`, `ERRONEUS_GUI_COMPILE_OK`, `ERRONEUS_MOD_COMPILE_OK` and `ERRONEUS_MOD_GUI_SMOKE_OK`, `ERRONEUS_SAMPLE_COMPILE_OK`, and `ERRONEUS_SAMPLE_GUI_SMOKE_OK`. This does not prove audible modulation, disk-loading behavior, or real-time CPU performance; those need a real audio server.

## Hardware baseline

Initial target: Dell Latitude 7300, 32 GB RAM, Linux, 48 kHz, 256-sample audio buffer. Increase to 512 samples or lower grain density if audio breaks up.

## What is not implemented yet

Scene recall, modulation-to-modulation routing, cross-track sends, per-stage audio buses, persistent projects, and a production performance GUI. Live capture buffers remain mono even when audio inputs are stereo. Stereo file playback/granulation is experimental and unverified on hardware. The resonator bank has eight modes, not an S-4-equivalent spectral bank.

See [ARCHITECTURE.md](ARCHITECTURE.md) for design principles and next steps.

## References

- [Torso S-4 overview](https://docs.torsoelectronics.com/s4/what-is-the-s4/s4-overview/)
- [SuperCollider GrainBuf](https://doc.sccode.org/Classes/GrainBuf.html)
- [SuperCollider RecordBuf](https://doc.sccode.org/Classes/RecordBuf.html)

## Step sequencer

Press **Sequencer...** in the main window (or evaluate `erroneus-sequence-gui.scd`). Each track has one sequence. Regions you select in the Samples window appear as steps in file order; later selections slot in beside their time neighbours, and deselecting removes them. Click a step to edit it, drag to reorder, and use **+ Rest**, **Duplicate** and **Delete** (all undoable, Ctrl+Z / Ctrl+Y; deleting a still-selected region keeps it out until **Restore deleted**). Choose the step length (1/4 to 1/64) and either let the length follow the steps (auto) or fix it. Per step, **Tail** keeps playing past the region end, and **Roll** repeats the step faster than its length with acceleration, jitter, chance, per-hit level and pitch change, and a seed. Press **Sequence on** to play the track from its sequence (requires a loaded sample); it follows the master clock, tempo and reset.

If you never use the sequencer and want zero overhead (or are chasing xruns), set `~erroneusSequencerInSynth = false;` before starting the engine; the track SynthDef is then built without any sequencer UGens.
