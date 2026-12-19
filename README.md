# Erroneus

An open-source experimental performance instrument written in SuperCollider. Erroneus is built for granular transformation, rhythmic manipulation, sample/stem playback, sample mangling, modulation, and productive musical accidents.

**Status:** four-track sample instrument prototype with independent stereo sample sources, a shared clock, modulation, waveform/onset analysis and a per-track step sequencer; live hardware input has been removed (#31). Hardware listening and profiling are pending (see the roadmap in `ARCHITECTURE.md`). The earlier engine baseline was accepted after local audio, sample and modulation checks on the Latitude 7300 (approximately 23% reported peak server CPU); reported peak rose toward 30% during subsequent clock experiments. The clock and new stereo transport still require hardware validation.

## Design direction

Erroneus explores **gesturally induced chaos**: musical structures that arise through the interaction of audio, modulation, feedback, and performance gestures. Stereo sample channels, native-rate stem launching and beat synchronization are now experimental features. Pitch-preserving time stretching, glitch-heavy cutting engines and radical A/B configuration interpolation remain design goals.

The primary workflow combines four independently chosen audio files, potentially with different lengths, tempos and musical content. Each track can run freely or relate to a shared clock. Aligned stem remixing is a secondary workflow.

The instrument favors unexpected results that can be discovered, captured, and developed. It is not intended as a clone of any particular hardware sampler.

## Start playing

1. Install SuperCollider on Linux with sc3-plugins (Debian/Ubuntu: `sc3-plugins`), and configure a working audio server (PipeWire/JACK/ALSA). Without sc3-plugins everything runs except the Multimode 12 filter.
2. Open `erroneus-v0.scd` in SuperCollider IDE and evaluate the main parenthesized block.
3. Wait for `Erroneus v0.6 running` in the post window.
4. Evaluate any of the control examples at the end of the file.
5. For live control, open `erroneus-main-gui.scd` in the SuperCollider IDE and evaluate the parenthesized block after the four tracks are running. The panel opens automatically.
6. For audio files, evaluate `erroneus-sample-gui.scd` (it loads `erroneus-waveform.scd` itself) to open the four-track sample manager with waveform displays.
7. Stop using `~erroneusStop.value;`.

Each track needs a loaded audio file to make sound; an unloaded track is silent.

**Safety:** Start with low headphone/speaker volume. Track Level ranges from silence to unity gain (1.0), with a default of 0.25 for mix headroom. Use Level for loudness and Drive for saturation. The summed stereo mix, including the click, is peak-limited before reaching the hardware outputs.

## Features in the first prototype

- Four independently controllable stereo-output tracks.
- A shared server-side 4/4 musical clock (30–300 BPM) with opt-in synchronized grain triggering and common native-rate stem launch/reset.
- Per-track full-file mono/stereo sample loading with a configurable session memory budget, paired stereo file buffers.
- Granular playback with position, scan speed, random drift, density, duration, and pitch.
- An eight-mode per-track resonator bank, smooth distortion, and stereo reverb.
- Per-track filter and EQ insert slots with switchable modules: three filter models (multimode 12 dB, 24 dB ladder, comb) and a stepped four-band EQ inspired by the API 550B.

### Key controls

| Parameter | Meaning |
| --- | --- |
| `position` | Absolute position in the loaded file. |
| `scanHz` | Relative scan offset, in signed cycles per second. Default 0 holds the position. |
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
| `evolve` | Built-in random modulation depth |
| `amp` | Per-track level |

## Main panel (all four tracks)

`erroneus-main-gui.scd` opens a consolidated panel: one column per track (grain sync, reset, mute, a vertical level fader with stereo meters, 14 sound-shaping sliders, a filter box and an EQ box), plus master stereo meters, with master BPM/transport, PANIC and SILENCE ALL on top. The **Samples...**, **Modulation...** and **Sequencer...** buttons open the other windows. It loads `erroneus-meter-gui.scd` from the same folder (evaluate that file first if the IDE cannot resolve the panel's path).

Every window shows the engine's current values and follows changes made anywhere else (another window, a project load, code, eventually MIDI). PANIC mutes every track (levels kept), stops the sequencers and pauses the clock; SILENCE ALL sets every level to zero. Reset track restores the track's 14 parameters, free grain sync and its default filter and EQ.

Track meters display measured post-fader, pre-mute stereo sample peaks, including while muted, and the master meters display peaks after the master limiter, on a -60 to 0 dBFS scale with numeric left/right peak readings. The fader uses a dB scale with silence at the bottom and unity at the top. Mute silences a track without changing its fader or interrupting its playback and processing; unmute restores its previous level. Mute survives Reset track.

**Selected track and keys.** One track is selected at a time; the Modulation and Sequencer windows show it, and their track menus change it for every window. In any Erroneus window: **Esc** panic, **1–4** select a track, **M** mute or unmute the selected track, **P** pause or resume the clock. Keys typed into a focused number or text box go to that box.

**Smoothing.** Continuous sound parameters glide to new values over 50 ms, so knob and fader steps don't zipper. To try another time, set `~erroneusSmoothTime = 0.1;` (or one parameter: `~erroneusSmoothOverrides[\pitch] = 0.1;`, 0 for off), then restart with `~erroneusStop.value; ~erroneusStart.value;`.

**Recommended listening sequence:** isolate grains with `ringMix = 0`, `drive = 0`, `space = 0`, then sweep grain length, pitch, scan, and density. Add resonance and drive back one at a time. Start at low monitoring volume.

### Filter

Below the sliders, each track column has a tinted **Filter** box. The menu picks the track's filter model (or **Off**), and the button beside it switches the filter in or out. Cutoff and the other knobs are continuous.

- **Multimode 12** (default): 12 dB/oct lowpass, bandpass, highpass or notch (the **Mode** button cycles them), with Cutoff and Res. It is a state-variable filter, so fast cutoff sweeps stay clean; like an analog one, resonance peaks the band in BP mode too. Turned fully up, the lowpass is fully open (no filtering at all). Needs sc3-plugins.
- **Ladder 24**: a 24 dB/oct ladder lowpass with Cutoff, Res (up to the edge of self-oscillation) and Drive.
- **Comb**: a tuned comb with Freq, Fdbk (negative feedback sounds an octave down and hollower) and Mix.

The filter sits after the reverb and before the EQ. Every track starts with Multimode 12 as a fully open lowpass, which leaves the sound unchanged. **Reset track** reopens it. Like the EQ, each track remembers every model's settings, and filter settings are saved in projects. From code:

```supercollider
~erroneusSetFilterParam.value(0, \cutoff, 800);   // track 1: cutoff at 800 Hz (clipped to 20 Hz-20 kHz)
~erroneusSetFilterParam.value(0, \res, 0.6);      // resonance 0-1
~erroneusSetFilterParam.value(0, \mode, 2);       // multimode: 0 LP, 1 BP, 2 HP, 3 notch
~erroneusSetFilterModule.value(0, \ladder);       // switch model; each keeps its own settings
~erroneusSetFilterModule.value(0, \off);          // empty slot: no filter synth at all
```

Filter cutoff is a modulation destination (**Filter cutoff**, for every modulator and envelope): by default full depth moves it ±10 octaves around the knob setting, the whole 20 Hz–20 kHz range, so depth 1 opens the filter fully from any cutoff and −1 closes it fully (the range is adjustable, see *Modulation range*), on whichever model is in the slot (the comb's Freq). The other filter parameters cannot be modulated yet.

### EQ

Each track column in the main panel ends with a tinted **EQ** box. The menu picks the track's EQ module (or **Off**), and the button beside it switches the EQ in or out. The default module, **550 4-band**, is inspired by the API 550B:

- four bands (LF, LMF, HMF, HF), each with a frequency knob that steps through seven fixed frequencies and a gain knob that steps through 0, ±2, 4, 6, 9 and 12 dB;
- **Peak/Shelf** switches on LF and HF;
- bandwidth that narrows as gain grows, so small moves are broad and big boosts are focused.

The EQ sits after the filter and before the Level fader, so the track meters show its effect. Every track starts with the EQ in and all bands at 0 dB, which leaves the sound unchanged. **Reset track** flattens it again. Each track remembers the settings of every module, so switching modules and back loses nothing. EQ settings are saved in projects. From code:

```supercollider
~erroneusSetEqParam.value(0, \lmfFreq, 1000);  // track 1: LMF at 1 kHz
~erroneusSetEqParam.value(0, \lmfGain, 4);     // +4 dB (values snap to the nearest step)
~erroneusSetEqParam.value(0, \hfShelf, 1);     // HF band as a shelf
~erroneusSetEqParam.value(0, \on, 0);          // EQ out
~erroneusSetEqModule.value(0, \off);           // empty slot: no EQ synth at all
```

New filter models are added in `erroneus-filter.scd` and new EQ modules in `erroneus-eq.scd` (see *Insert slots* in ARCHITECTURE.md).

## Four-modulator system (v0.2 experiment)

Each track has **four independent, server-side control-rate modulators**. Every slot has its own waveform, destination, speed, and depth. The modulation GUI is a second panel, so you can keep the original base-parameter sliders visible.

With the audio engine running, open it with the main panel's **Modulation...** button, or evaluate `erroneus-mod-gui.scd` in the SuperCollider IDE. It shows the selected track; its track menu (or keys 1–4) selects another.

- **Sources:** sine LFO, triangle LFO, stepped random, smoothly interpolated random, and periodically triggered positive decay envelope.
- **Destinations:** Off, position, density, grain length/pitch, scan speed, position drift, grain mix, resonance mix, resonator pitch/decay, drive, reverb, grain sync (steps a synced grain grid between 1 and 16 grains per beat; no effect while grain sync is Free), and filter cutoff (±10 octaves by default, so full depth sweeps the whole range; the comb model's frequency; no effect with the filter slot Off).
- **Range:** speed 0.03–20 Hz, depth 0–1. For the envelope, speed is the repeat-trigger rate. Stepped random is intentionally discontinuous.
- **Modulation range:** the grid under the envelopes sets, per track, how far depth 1 moves each destination (for example Position 0.30 of the file, Grain pitch 1 octave, Filter cutoff 10 octaves, Grain sync 4 steps). Modulators and envelopes on that destination share it; 0 turns the destination's modulation off. From code: `~erroneusSetModRange.value(track, destination, value)` with destination IDs 1–14 in menu order. Ranges are saved in projects and **Reset track modulation** restores them.
- **Safety:** all slots start Off, depth 0. Matching destinations sum and clip to +/-1. Final destinations enforce safe ranges.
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

Set `\mod1Depth` or `\mod1Target` to zero to silence/disconnect that slot. The **Disable track** button zeros all modulator and envelope depths of the selected track; **Reset track modulation** restores their defaults and the destination ranges. Work at low output level when exploring drive.

### Envelopes

Below the modulators, each track has **four ADSR envelopes**, each with a destination (the same list, including grain sync) and a signed depth (−1 to +1). An envelope fires on one of three triggers:

- **Clock:** every 4 bars, 2 bars, bar, 1/2, 1/4, 1/8 or 1/16 of a bar, from the shared transport. Stops while paused; a reset fires on the new downbeat.
- **Free (Hz):** a free-running rate, 0.03–20 Hz.
- **Sequence step:** every step the track's sequencer plays (not rests).

After a trigger the gate is held for **Gate**, then the envelope releases; a new trigger restarts the attack from the current level. With **Times: beats (sync)** on, attack, decay, release and gate are in beats (1/64 to 16, powers of two) and follow tempo; with it off they are in seconds. Toggling converts the times at the current tempo. Envelopes start with destination Off. From code:

```supercollider
~erroneusSetEnvParam.value(0, 0, \target, 13);   // track 1, envelope 1 -> grain sync
~erroneusSetEnvParam.value(0, 0, \division, 4);  // every quarter note
~erroneusSetEnvSync.value(0, 0, 0);              // times in seconds
```

Modulation of other modulators, freeze, input selection, and clock sync are outside this first milestone.

## Sample loading, stereo channels and native-rate stems (v0.6 experiment)

Open `erroneus-sample-gui.scd` after starting the engine. Each track has **Load file** and **Unload** controls.

`erroneus-waveform.scd` is a library with no window of its own; the sample GUI loads it. Loaded samples are drawn as waveforms with detected onsets as orange vertical lines; the spans between lines are regions. Click a region to select it, **ctrl-click** to add or remove regions (non-adjacent selections are fine), **shift-click** to extend from the last clicked region. The **Onset sens.** slider re-runs detection and carries the selection over to the new regions (a new region stays selected when at least half of it was selected), so playback and the sequence keep going; **Select all** and **Clear** act on the whole track. **Zoom** is horizontal only: the mouse wheel zooms around the cursor, shift-wheel or right-drag (or alt-drag) pans, and the **+**, **-**, **Fit** and **Sel** buttons zoom in, out, to the whole file, and to the selected regions. A scrollbar under each waveform shows where the visible range sits in the file: drag the bar to scroll, drag its ends to zoom. Files longer than 30 seconds open on their first 30 seconds; **Fit** shows the whole file. Selected spans are available to other code as `~erroneusWaveformSelectedSpans.value(track)`, a list of `[startFrame, endFrame]` pairs. Selection does not yet change playback.

- WAV/AIFF files load **in full, without truncation**. Mono files use one buffer for both output channels (dual mono). Stereo files load separate left/right mono buffers so both direct playback and granulation retain the source's stereo information. Files with more than two channels use the first two.
- Erroneus uses a configurable **768 MiB default sample-memory budget**, counting all active, loading and retiring buffers. Set `~erroneusSampleMemoryBudgetMiB = 1024;` before starting (or change it while running) to raise the limit. A file that would exceed the budget is rejected, not partially loaded. A 48 kHz, 5-minute stereo file consumes about 110 MiB; four consume about 440 MiB before replacement headroom. Audio buffer contents are 32-bit floats regardless of original file bit depth.
- `BufRd` uses floating-point frame positions and is limited to **16,777,216 frames per file** in this implementation (about 5 minutes 50 seconds at 48 kHz). Larger files are explicitly rejected, not silently clipped. Disk streaming / segmented long-file playback is future work.
- Loading is asynchronous. Stereo channel buffers are installed together after both complete. A superseded load cannot replace the latest file; retired buffers are released only after server synchronization.
- Loading a file switches the track to it; unloading leaves the track silent.
- Source replacement and mode changes are not crossfaded or quantized yet, so clicks remain possible. No disk streaming yet.
- Individual files are peak-normalized by default, using one gain across both channels. To preserve recorded levels (including the balance of aligned stems), select **Load at original level** in the sample manager or call `~erroneusLoadSample.value(track, path, false)`. The setting applies to future loads; reload a file to change its gain policy.

**Stem mode** plays the entire file at its original pitch and speed, with the same server-side downbeat across all tracks. It loops at the original file length rather than at the clock's 64-beat cycle. Pause holds its playhead, resume continues, and Reset clock returns all stems to frame zero. Importantly, different-length stem files will eventually drift apart after their respective loop boundaries; use aligned, equal-length exports for full-track remixes.

Use **Launch loaded stems** in the sample panel or evaluate:

```supercollider
~erroneusLoadSample.value(0, "/absolute/path/to/drums.wav", false);
~erroneusLoadSample.value(1, "/absolute/path/to/bass.wav", false);
~erroneusLoadSample.value(2, "/absolute/path/to/vocals.wav", false);
~erroneusLoadSample.value(3, "/absolute/path/to/music.wav", false);
// After all four show Sample loaded:
~erroneusLaunchStems.value; // Select Stem for loaded tracks + shared reset
~erroneusSetClockRunning.value(0); // Hold all stem playheads
~erroneusSetClockRunning.value(1); // Resume in sync
~erroneusResetClock.value;         // Rewind to shared downbeat
~erroneusUnloadSample.value(0);    // Free that track's file buffers
```

**Memory note:** while replacing a sample, old and new buffers overlap temporarily, so a replacement near the memory limit may be rejected. Unload or raise the budget if sufficient physical RAM is available. This is an in-RAM instrument, not a disk-streaming stem player.

### Playback regions, rate and edge fades

Selected waveform regions decide what direct playback plays. With nothing selected the whole file plays (Retrigger starts at the snapped start position, as before).

- **Retrigger** plays one selected region per loop, cycling through them in file order, and stops at the region end (silence until the next boundary if the region is shorter than the loop).
- **Sync Each** stretches one region per loop to fill it, cycling the same way.
- **Sync All** plays every selected region in each loop, back to back in file order, and resamples the whole sequence to fill the loop; each region gets loop time in proportion to its length. Gaps between non-adjacent regions are skipped, and adjacent regions play through without an edge fade between them.
- **Free** loops from the start of the first selected region to the end of the last.
- **Stem** ignores regions and plays the whole file.

Changing the selection while playing (by clicking, recalling a set or morphing) never cuts the region that's playing. Retrigger and Sync Each finish the current region and then go on with the next selected region after it in file order, so a morph sweep feels like regions joining or leaving a running rotation. Sync All finishes its loop with the old selection. Free changes at its next wrap, and Stem at once. A clock reset starts on the first region. Up to 64 regions are used.

The **Rate** slider (-2 to 2, with **1** and **-1** buttons for native speed forwards and backwards) sets the direct playback speed for Free and Retrigger; a negative rate plays each region backwards from its end. Sync Each and Sync All use only its sign (Sync All then plays the sequence backwards, last region first). The **Fade in** and **Fade out** sliders (0-50 ms each, default 2) fade each region's start and end as heard, to remove clicks at cut points; 0 ("off") gives a hard cut. Playing backwards, the fade in is at the region's end in the file. Fade times are heard time in every mode, including the resampled ones. Neither affects the granular path or the step sequencer.

```supercollider
~erroneusSetDirectRate.value(0, -1);   // track 1 plays its regions backwards
~erroneusSetEdgeFade.value(0, 0);      // hard cuts
~erroneusSetEdgeFade.value(0, 0, 30);  // hard starts, 30 ms fade out
```

### Selection sets and morph

Each track can keep up to 16 saved selections ("sets") of its sample. In the **Sets** row of the Samples window, **Save** stores the current selection as a new set (named Set 1, Set 2, ...). Choosing a set from the menu, or **Recall**, selects its regions. **Update** replaces the chosen set's regions with the current selection, and **Delete** removes the set.

The **A** and **B** menus pick two sets, and the slider beside them morphs the selection from A (left) to B (right). Regions in both sets stay selected the whole way. As the slider moves right, regions only in A drop out and regions only in B come in, a few at a time, in a fixed shuffled order: halfway, half of each set's own regions are selected. The same slider position always gives the same selection. A slot left at **-** counts as an empty set, so with B empty the slider thins A out to nothing (and an empty selection plays the whole file). The morph changes the selection like a click does, so direct playback and the step sequencer follow it.

Sets store frame spans, not region numbers, so they survive onset edits and sensitivity changes: a region belongs to a set when its middle lies inside one of the set's spans. Sets belong to the loaded file and are cleared when the sample is replaced. They are saved in projects.

On the MPD32, faders 2, 4, 6 and 8 morph tracks 1–4 (see *MPD32 controller*). From code:

```supercollider
~erroneusSaveSelectionSet.value(0);             // save track 1's selection; returns the set id
~erroneusSetSelectionSlot.value(0, \a, 0);      // set id 0 in slot A (nil = none)
~erroneusSetSelectionSlot.value(0, \b, 1);
~erroneusSetSelectionMorph.value(0, 0.5);       // 0 = A, 1 = B
```

### MPD32 controller

With an Akai MPD32 connected over USB and its preset 1 set to "Erroneus" (see `MPD32.md`), the engine connects to it when it starts; evaluate `~erroneusMidiConnect.value` after plugging it in later. The map is provisional:

| Control (bank A unless noted) | Does |
|---|---|
| Faders 1, 3, 5, 7 | Level of tracks 1–4 (−60 to 0 dB, like the on-screen fader; bottom is silent) |
| Faders 2, 4, 6, 8 | Selection morph of tracks 1–4 |
| Knobs 1–8 | Selected track: Grains/sec, Grain length, Grain pitch, Position, Scan Hz, Position drift, filter Cutoff, filter Res. While the track's Grain sync is a division, knob 1 picks the division (1/4 to 1/64) instead of Grains/sec, which synced grains ignore; Free is set in the Grain sync menu. |
| Knobs 1–8, bank B | Selected track: filter Cutoff, filter Res, Mod 1 rate, Mod 1 depth, Mod 2 rate, Mod 2 depth, Env 1 depth; knob 8 the metronome |
| Pads, banks A–D | Tracks 1–4: pad N jumps to the track's Nth region and keeps playing; velocity sets that region's level |
| S1–S4 | Select track 1–4 |
| S5, S6, S8 | Mute/unmute the selected track, reset it, PANIC |
| Play, Stop, Rewind | Resume the clock; pause it (a second Stop goes to bar 1); bar 1 |

Knobs and faders **pick up**: after the value has changed elsewhere (a window, a project, another selected track), a control does nothing until you move it to the current value, and then follows. The main window's MIDI line lists controls waiting for pickup and which way to move them.

**Pads.** The pad bank is the track (A track 1 … D track 4). Pad N plays the track's Nth selected region, in file order, or with nothing selected the file's Nth region; a pad with no such region does nothing, and a track needs its waveform analysis first. A hit moves Position (the granular read point) to the region's start at once, and jumps direct playback there:

- Free and Stem carry on playing from the region's start.
- Sync, Retrigger and Sync All play from the region's start, at the mode's speed, until the next loop boundary. The rotation then continues with the region after it.

**Pad timing** (per track, in the Samples window beside Rate: *Pad: now* or *Pad: next*) chooses when direct playback jumps. *Now* jumps at once, fading the sound out and in with the track's Fade out and Fade in times; at 0 ms it cuts out and back in, with a gap of about 3 ms. *Next* lets the region playing finish and jumps at the track's next boundary: in Sync, Retrigger and Sync All the pad region takes the next loop in place of the next region; in Free the jump comes at the wrap, with the same fades; Stem has no boundary and jumps at once. Later hits before the boundary replace the waiting one. Pad timing is saved with the project.

Velocity sets the level of the region the pad starts, from 0 dB at full velocity down to −24 dB (`~erroneusPadVelocityRangeDb`). When playback moves on (the next loop boundary in Sync, Retrigger and Sync All; the end of the region in Free and Stem), the track plays at its normal level again. It affects direct playback only, and Level is left alone. While a step sequence plays, it controls direct playback and a pad moves only Position. Choosing pad regions in the Samples window comes later.

### Position reference

Position is an absolute fraction of the loaded file. Scan and drift offset it; Scan Hz defaults to 0.

### Performance input direction

Keyboard and mouse are baseline devices for the next gesture surface. An older Wacom Bamboo/Intuos tablet should initially act through mouse-compatible X/Y movement, with pressure and pen buttons explored later through an optional Linux input-to-OSC adapter if supported by the model. The MPD32 mapping (above) is optional. Avoid hard-wiring device events into SynthDefs: gesture sources should converge on a shared set of performance commands and parameters. See ARCHITECTURE.md.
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

Tempo changes preserve the current beat/bar phase. Reset produces a new downbeat while playing; resetting while paused positions the clock at the bar start without sounding an event. Pause holds musical phase and stops quantized grain triggers and new synced random/envelope events. Direct playback and free-running modulations continue; existing envelope and smoothing tails can decay. Engine restart resets the musical phase. Grain sync changes (by hand or by modulation) move to the new grid at the next sixteenth-beat tick, without an extra grain; modulator sync changes mid-beat are not quantized and may cause an immediate additional event.

Direct loaded sample playback can lock to the shared clock; full-length native-rate stereo stems can also launch together. Granular position, scan, pitch-preserving stretching and external MIDI sync remain separate work.

### Clock listening checklist

Load percussive material on two tracks, use mostly wet grains, and set divisions 2 and 4. Check shared beat boundaries while changing tempo 80 → 128 → 170 BPM. Pause/resume/reset, then return one track to free-running grains. Route an audible modulator and compare 1 versus 4 cycles/bar. Finally check CPU. The headless math-reference test is **not** proof of sample-accurate real-time behavior.

### Master transport in the main panel

Master BPM is global (30–300 BPM); type a value and press Enter or adjust the number box. Pause/Resume clock holds or resumes the shared phase, and Reset clock returns synchronized paths to the downbeat. Free-running audio is not muted by clock pause. Track selection and Reset track do not change the global tempo.

### Grain sync in the main panel

Choose Grain sync for the selected track: Free (Dust), quarter, eighth, sixteenth, 1/32 or 1/64. The density slider is disabled while clocked and its prior setting is retained when returning to Free. Reset track restores Free. Grain sync controls onset timing only; sample playback sync is a separate control in the sample panel.

### Deterministic sample playback

The sample panel includes Free, Retrigger, Sync Each, Sync All and Stem (native) modes. Sync Each, Sync All and Retrigger support loop lengths of 1/4, 1/2, 1, 2, 4, 8, 16, 32 or 64 beats. Free retains the original independent loop. With no regions selected, Sync Each fits the entire loaded sample into the chosen duration, changing pitch with speed. Retrigger waits for the next matching grid boundary and plays the file at its original rate, truncating at the next boundary or leaving silence if it ends early. Stem loops the complete file at native rate, including beyond 64 beats. Sync Each, Sync All, Retrigger and Stem follow transport pause. Clock reset also rewinds stems. The click is off by default; use Click on and Reset clock in the sample panel.

For timing tests, load a trimmed drum loop, set Grain Mix, resonance mix, reverb and modulation depths to zero, select Sync Each and the correct number of beats, turn on the click, then reset the clock. Use a second loop with the same or another supported beat length. Change BPM and listen for alignment. Switch to Retrigger to compare native-rate playback. Direct sample playback is independent of the grain position, pitch, density and Dust trigger controls. Sync is resampling, not pitch-preserving stretching. Mode/length changes can jump the playhead and click; the current implementation is not a quantized launch system. Loop lengths are deliberately restricted to powers of two.

```supercollider
~erroneusSetSamplePlayback.value(0, 1, 4); // track 1, Sync Each, four beats
~erroneusSetSamplePlayback.value(0, 4, 4); // track 1, Sync All, four beats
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

## Saving and opening projects

**Save...** and **Open...** in the main panel's top bar write and read the whole project as one file (`.erroneus`, JSON inside). The main window title shows the open project's name. A project holds:

- tempo, clock run/pause and the click level;
- for each track: its sample and whether it was peak-normalized, the 14 sound parameters, the filter and EQ modules and their settings, the four modulators (including sync divisions), the four envelopes, mute, grain sync, playback mode, loop length, rate, edge fades and onset snap;
- onset sensitivity, manually added, removed and dragged markers, the selected regions, the selection sets with their A/B slots and morph position, and the step sequence with its tails and rolls (and whether it was playing).

Audio is referenced, not copied into the project. Each sample is stored by a path relative to the project file and by its absolute path. Opening tries the relative path, then the absolute one, then a file with the same name beside the project, so a folder holding the project and its samples can be moved or copied as a whole. A sample that cannot be found leaves its track empty; every other setting still loads and a warning names the missing file. Opening a project replaces the current state. Samples that are already loaded the same way are kept, not reloaded.

Loading is asynchronous: settings apply at once, then samples load, onset analysis runs, and markers, selections and sequences are restored as each file is ready. The Samples window need not be open. Undo history, waveform zoom and window layout are not saved.

From code:

```supercollider
~erroneusSaveProject.value("~/music/erroneus/night.erroneus");
~erroneusLoadProject.value("~/music/erroneus/night.erroneus", { |warnings| warnings.postln; });
```

Only values set through the panels or the `~erroneusSet...` functions are saved. A direct `~erroneusTracks[i].set(...)` bypasses the parameter store. Use `~erroneusSetParam.value(i, \key, value)` to set a value and have it saved.

### Autosave

Erroneus autosaves for crash recovery. Every 30 seconds, if anything has changed since the engine started or since the last Save or Open, the whole project is written to a file of its own in `Platform.userAppSupportDir/erroneus-autosave` (on Linux, `~/.local/share/SuperCollider/erroneus-autosave`). The file is named by date, time and project name, for example `261215_180634-night.erroneus`. Autosave never writes over your project file, and it waits while a project, a sample or an onset analysis is still loading. Stopping the engine writes one last autosave. The newest 20 files are kept.

**Recover...** in the main panel's master column opens an autosave. It loads like any project, but as an unsaved one: use **Save...** to keep it. **Autosave on/off** below it turns autosave off for this session. From code:

```supercollider
~erroneusAutosaveList.value;                      // autosave files, newest first
~erroneusRecoverAutosave.value(~erroneusAutosaveList.value[0]);
~erroneusAutosaveEnabled = false;                 // also: ~erroneusAutosaveInterval, ~erroneusAutosaveKeep, ~erroneusAutosaveDir
```

## What is not implemented yet

Scene recall, modulation-to-modulation routing, cross-track sends, per-stage audio buses, and a production performance GUI. Stereo file playback/granulation is experimental and unverified on hardware. The resonator bank has eight modes, not an S-4-equivalent spectral bank.

See [ARCHITECTURE.md](ARCHITECTURE.md) for design principles and next steps.

## References

- [Torso S-4 overview](https://docs.torsoelectronics.com/s4/what-is-the-s4/s4-overview/)
- [SuperCollider GrainBuf](https://doc.sccode.org/Classes/GrainBuf.html)
- [SuperCollider RecordBuf](https://doc.sccode.org/Classes/RecordBuf.html)

## Step sequencer

Press **Sequencer...** in the main window (or evaluate `erroneus-sequence-gui.scd`). Each track has one sequence. Regions you select in the Samples window appear as steps in file order; later selections slot in beside their time neighbours, and deselecting removes them. Click a step to edit it, drag to reorder, and use **+ Rest**, **Duplicate** and **Delete** (all undoable, Ctrl+Z / Ctrl+Y; deleting a still-selected region keeps it out until **Restore deleted**). Choose the step length (1/4 to 1/64) and either let the length follow the steps (auto) or fix it. Per step, **Tail** keeps playing past the region end, and **Roll** repeats the step faster than its length with acceleration, jitter, chance, per-hit level and pitch change, and a seed. Press **Sequence on** to play the track from its sequence (requires a loaded sample); it follows the master clock, tempo and reset.

If you never use the sequencer and want zero overhead (or are chasing xruns), set `~erroneusSequencerInSynth = false;` before starting the engine; the track SynthDef is then built without any sequencer UGens.
