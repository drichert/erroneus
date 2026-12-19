# Erroneus architecture

## Goal

Erroneus should behave like an instrument, not an effects-rack preset: combine and manipulate four independently chosen audio files through selectable engines. Gestures should be able to disturb a musical state and produce meaningful, sometimes unpredictable, consequences.

The design borrows broad behaviors from the Torso S-4 while leaving routing, modulation, and algorithms open to new experiments.

## v0.1 signal flow

```text
   sample file (L/R buffers)
              |
              v
   direct / granular playback
              |
        resonator bank
              |
          waveshaper
              |
         stereo reverb
              |
       private track bus
              |
   filter insert slot (model)
              |
     EQ insert slot (module)
              |
   output strip: level, limiter, meter, mute
              |
           mix bus
```

Each of the four tracks is a separate instance of the same SynthDef, writing pre-fader to its own private stereo bus. A filter insert and then an EQ insert (see *Insert slots*) process that bus in place, and a per-track output strip (`\erroneusTrackOut`) applies the smoothed Level control (0–1, default 0.25), the track limiter, the meter tap and mute. Tracks and metronome write to a shared private stereo mix bus; a master Synth at the tail of the group limits the summed output at 0.95 with 4 ms of additional lookahead latency.

The track and master SynthDefs report measured stereo peaks at 15 Hz through a shared OSC subscription when mixer panels are visible. Reports identify the source node and are disabled when the last panel closes. Track meters tap the post-insert, post-fader, post-track-limiter signal before mute. Master meters tap the final limited mix after track mutes.

## Emerging design principles

- Keep tempo synchronization optional: stable pulse, independently modulated timelines, and fully free-running behavior must coexist.
- Support four independent mono or stereo sources with different durations, source tempos and musical structures. Let each track run freely or follow the common musical clock. Support aligned stereo stem remixing as a secondary workflow.
- Treat A/B configuration interpolation as a primary performance gesture, not an afterthought.
- Preserve audio safety and the ability to capture happy accidents while allowing unpredictable musical results.

## Near-term decisions

1. The initial monolithic prototype established the sound; the next architectural milestone is modular track engines (see roadmap below).
2. Separate the language-level SynthDef factory from server startup using `~erroneusMakeTrackDef`; this allows headless compilation tests without an audio device.
3. Keep DSP on the server. In the SuperCollider prototype, manage buffers, scenes, MIDI/OSC, and persistence in `sclang`, but expose their behavior through a portable control contract rather than making `sclang` the permanent application runtime.
4. Add buses and deterministic group ordering as soon as cross-track and per-stage routing enter the engine.
5. Provide a budget for grains/partials and use bounded feedback, DC blocking, and output limiting.

## Cross-platform desktop application: design for portability

**Direction, not an immediate migration.** Continue experimenting and validating audio in SuperCollider (with sc3-plugins). Preserve the option to ship a standalone Erroneus application on Windows, macOS, and Linux without requiring the end user to install or operate the SuperCollider IDE.

The preferred incremental route is a native desktop shell/controller (C++ with Qt is a promising, **provisional** choice) that launches or manages a bundled `scsynth` server, loads compiled `.scsyndef` files, and communicates over OSC. An interim package may still run `sclang` internally if needed; that is a transitional option, not a requirement for the final app. Reimplementing DSP in native code is **not** a prerequisite. Reconsider a DSP rewrite only for demonstrated performance, integration, licensing, or distribution reasons. Do not commit to a particular UI toolkit or plugin format before a functioning end-to-end prototype.

### Boundaries to preserve now

- **DSP and musical timing belong to the audio engine.** Keep grains, modulation, feedback safety, timing-critical clock/transport phase, and sample-accurate decisions in `scsynth`. A GUI or controller may request tempo/transport changes or schedule musical events, but must not become the authoritative audio clock. Keep optional free-running operation.
- **Use a replaceable controller layer.** `sclang` may continue to orchestrate startup, buffers, routing, sample loading, and tests during exploration. Separate the *meaning* of those operations from `sclang` globals, GUI callbacks, and platform-dependent file paths so another process can perform them via OSC.
- **Specify stable commands and parameter metadata.** Define track/parameter IDs, units, ranges, defaults, smoothing, normalization, modulation destinations, and state changes in a documented interface. Commands should include track selection, parameter updates, sample load/use/unload, freeze, transport/tempo, panic/mute, and eventually scene recall and morph. Avoid different meanings for the same control in different GUIs.
- **One authoritative performance state.** Scene values, morph positions, base parameters, modulation routes, sample references, and transport state should have an explicit owner and a way to publish changes. Qt controls, keyboard, mouse/tablet, MIDI/NRPN, OSC, and automation should all dispatch through the same action model, so they cannot silently diverge after external input. The existing test GUIs need not implement this immediately.
- **Design clock and interpolation as engine-facing services.** Represent tempo, beat/bar phase, quantization, transport, and future external sync without tying them to an `AppClock`, window, or MIDI device. Keep A/B interpolation state independent of the gesture that drives it; apply bounded, appropriately smoothed parameter changes in the server and avoid per-sample messages from the UI.
- **Keep project files portable.** When persistence arrives, use an explicitly versioned, documented data format and separate stored musical settings from runtime handles such as Synth IDs, bus numbers, and buffer IDs. Resolve user sample paths through a configurable library/project location; handle missing samples and cross-platform path conventions.
- **Treat dependencies and audio backends as shipping concerns.** Stock SuperCollider UGens and sc3-plugins are both fine: they are GPL-3 like SuperCollider, so a standalone app can bundle the plugin binaries beside `scsynth`, and any single plugin UGen could be ported into the project as its own UGen if ever needed. Any other UGen or native dependency must be available and packageable on all intended targets or carry an explicit compatibility fallback. Account for bundled library licenses, Windows/macOS/Linux audio and MIDI backend differences, device loss, shutdown cleanup, and audio safety; do not assume successful compilation means a releasable instrument.

### Portability checkpoints

1. Continue developing and listening in SuperCollider; keep headless SynthDef compilation part of CI.
2. As the clock, modulation, and scene systems mature, write down their externally observable OSC command and state contracts before adding more device-specific GUI logic. In particular, preserve the server-owned musical clock introduced by the clock work.
3. Build a small **external-controller proof of concept**: from a non-`sclang` process, start or attach to `scsynth`, load exported SynthDefs, allocate buffers/groups in the correct order, change parameters/tempo, exercise panic, and shut down cleanly. This should work without the SuperCollider IDE and eventually without `sclang` at runtime.
4. Add contract tests for state synchronization and buffer lifetime, plus repeatable audio renders or captured reference output to catch behavioral changes. Validate timing, feedback safety, CPU budget, and real MIDI/audio I/O on actual hardware separately.
5. Only after that proof works, prototype a desktop shell and release build on each target OS. Investigate app packaging, signing/notarization on macOS, runtime dependencies, automated builds, and the applicable SuperCollider/GUI licensing obligations before making distribution promises.

**Guiding rule:** A future native application may replace the GUI and controller, but should not have to rediscover the instrument's musical semantics or rewrite its working DSP merely to ship.

## Near-term roadmap (2026-12-11)

This roadmap supersedes the original linear hardware-controller milestones. Erroneus is a four-track sample manipulation instrument. The primary workflow combines unrelated audio files into new musical structures; synchronized playback of aligned stems is a secondary use case. Live hardware input was removed in #31 and stereo live capture (#18) is no longer planned. The internal test source and capture mode were later removed.

### P0 — Establish a current performance baseline

- [x] Verify CI compilation, GUI smoke checks and offline sequence renders ([baseline run on main](https://github.com/drichert/erroneus/actions/runs/48834579743)).
- [ ] Validate four unrelated audio files of different durations and musical content on the Latitude 7300 (#12, #13, #17). Exercise free and native playback, clocked resampling/retriggering, mixed per-track timing modes, tempo changes, pause/reset, region sequencing, modulation and granulation.
- [ ] Record sample rate, block/device buffer size, source lengths, average/peak CPU, xruns and audible artifacts for representative and stress cases. Compare with the historical 23–30% peak readings without treating them as controlled benchmarks.
- [ ] Verify stereo separation, per-file normalization, original-level loading, and replacement/unload while other tracks play. Check aligned stem launch and relative balance when suitable stems are available; that secondary workflow is not required to establish the independent-source baseline.
- Exit: repeatable hardware baseline and identified blocking regressions, not merely a successful compile.

### P1 — Modular track engines and canonical state

- [ ] Give every track independently selectable buffer and granular engine slots, each with an Off option. These are musical roles, not restrictions on DSP technique.
- [ ] Extract existing direct playback (free, native, sync and retrigger), region sequencing and cloud granulation before adding major algorithms (#19).
- [ ] Keep shared sample buffers, region/onset data, server-owned clock, downstream effects and modulation accessible to engines. Preserve existing parallel blend behavior initially; consider serial processing later.
- [ ] Use replaceable DSP units and deterministic execution order; prefer separate SynthDefs/private buses where appropriate. Unselected engines should not consume their full DSP cost. Measure CPU and switching overhead; define safe transitions and crossfades, resource ownership and cleanup.
- [ ] Establish stable engine IDs, engine-specific parameter metadata, normalized mappings, modulation targets, state notifications and a common command dispatcher (#14). Retain each engine's settings across switches; GUI, OSC and future hardware must use the same authoritative state.
- [x] Introduce minimal versioned project save/load for sample references, engine selections/settings, sequences, modulation and transport configuration. Do not persist runtime buffer, synth or bus IDs. Handle missing samples safely. Version 1 is described under *Project files*; engine selections join it when engine slots exist (bump the version).
- Exit: existing musical behaviors survive the refactor; four tracks can independently select engines; state and GUI agree; tests cover lifecycle, timing, switching and offline output. Compare CPU with P0.

### P2 — Independent sample timing and transformation

- [ ] Complete onset editing, independent start/end snapping and region controls (#21); add engine-aware waveform overlays and actual server-derived playback/grain position telemetry (#23). Keep telemetry bounded and stop it when not needed.
- [ ] Make each track’s musical length and clock relationship independent of the other sources. Support free-running material, manually chosen loop/region beat lengths, and clocked launches/retriggers. A source tempo or beat count can inform alignment where known; unrelated and non-rhythmic files must also work.
- [ ] First new engine: pitch-preserving granular stretch in the buffer slot, with independent pitch/speed, stereo coherence and optional clock alignment. Evaluate transient behavior and CPU using sources with different tempos and lengths; no specific algorithm is mandated.
- [ ] Prototype algorithmic cutting/permutation (#22), periodic Impulse grain triggering (#32), and region-based granular scattering. Reuse DSP primitives where practical.
- [ ] Evaluate click-free source changes, retrigger fades, additional modulation routing and per-source envelopes according to listening results.

### P3 — Scenes, interpolation and gestural chaos

- [ ] Capture and recall A/B configurations; interpolate continuous values with appropriate scaling/smoothing and explicitly define discrete engine/region transitions (#16).
- [ ] Explore sequence mutation, roll/rest distribution, probability, macros, bounded randomization and reversible gestures. Capture happy accidents without losing the source state.
- [ ] Validate endpoints, state coherence and audio safety using mouse/keyboard first. MPD32 integration is not a prerequisite.

### P4 — Physical performance interfaces

- [ ] Develop mouse/keyboard gesture controls as the baseline; explore Wacom XY/pressure and recorded gestures.
- [ ] Integrate MPD32 (#15), MIDI/NRPN and OSC through the shared command layer, including pickup, rate limiting, track selection and panic. Avoid device-specific DSP dependencies. Captured MPD32 behavior and the current preset map are in [MPD32.md](MPD32.md).

### Deferred

Native desktop packaging, external MIDI clock following, long-file streaming, spectral experiments, cross-track recursive routing and elaborate MIDI mapping UI remain future directions, not prerequisites for the core instrument.

### Engine roles and initial roster

The buffer slot concerns temporal organization and playback: playheads, regions, musical timelines and transformations of source material. Granular stretching belongs here when used to preserve or reshape that timeline. The granular slot concerns sonic reconstruction: grain clouds, texture, scattering and distribution, with or without a timeline. Either slot may use grain generation, windowing, overlap-add, interpolation or other shared DSP primitives.

| Engine | Slot | Plan |
| --- | --- | --- |
| Off | Either | Disable slot |
| Direct playback / native / sync / retrigger | Buffer | Extract existing |
| Region sequencer | Buffer | Extract existing |
| Grain cloud | Granular | Extract existing |
| Granular stretch | Buffer | First new engine |
| Algorithmic cutter | Buffer | Prototype |
| Periodic granulation | Granular | Extend existing |
| Region scatter | Granular | Prototype |

Names and implementation boundaries are provisional. Avoid adding engines merely to fill the roster. Choose algorithms by musical usefulness, timing, stereo fidelity, CPU and maintainability.

### Issue reconciliation

#12 and #13 remain open for hardware validation, #17 for profiling. #19 and #14 cover the foundation of the engine/state refactor; #21, #22, #23 and #32 remain relevant to engine expansion and sample interaction. #16 no longer depends on #15 in this roadmap. #18 was closed as not planned. Existing issue text may retain historical dependencies until reconciled; this roadmap is the intended priority order.

## Control fluidity experiments

The basic Qt slider panel exists to expose discontinuities and zippering before choosing control smoothing. Keep GUI-driven values distinct from audio-engine smoothing: sliders send numerical Synth.set messages directly, and the engine does not yet apply a dedicated lag stage to every parameter. This is deliberate so audible discontinuities can be identified. The GUI retains the values commanded from that panel per track but does not query parameters back from the Synths.

## First modulation matrix (v0.2)

Each track SynthDef contains four modulation slots with four controls per slot: wave, target, rate, and depth. Default depth and target are zero to preserve the v0.1 sound.

Each slot produces a control-rate waveform. Its selected target determines where it is applied; slots with the same target are summed and clipped to a normalized +/-1. Destination-specific amounts are musical, not unrestricted offsets: relative buffer-position shifts, mix offsets, bounded scan and density changes, octave-like exponential pitch/length/frequency changes.

Final destination limits are enforced after summing modulation. No language-side high-frequency scheduling is required. Stepped random can intentionally produce discontinuities.

Limitations: envelope modes are free-running periodic decays, not audio-following or externally gated; no clock synchronization, modulation-to-modulation routing, phase reset, or persistent scenes. (Clock sync came in v0.5; the ADSR envelopes below replace the decay mode for triggered shapes.)

### Modulation range

How far full depth moves each destination is a per-track setting. `~erroneusModDestinations` in `erroneus-v0.scd` lists the destinations in ID order with a key, menu name, unit, default range and limits; the panel's destination menus and range grid are built from it. The track synth has one `\modRange<id>` control per destination: the bounded per-destination sum (−1..1) is multiplied by it, then applied additively (position, density, scan, drift, mixes, drive, reverb), in octaves (grain length and pitch, resonator pitch and decay, filter cutoff) or in whole grid steps (grain sync). The parameter's own final limits still apply. `~erroneusSetModRange` clips (and rounds grain sync) and records the value in the parameter store; projects store `modRanges` by destination key, so a reordered list still loads.

### Envelopes

Each track also has four ADSR envelopes (`env<n><Field>` controls; fields in `~erroneusEnvParamFields`). Each routes to one destination from the same list as the modulators, with a signed depth of −1 to +1, and is summed into the same bounded per-destination total. Triggers: **clock** (every `division`-th of a four-beat bar, 0.25–16, counted on the shared 64-beat phase, so intervals divide the cycle, follow pause, and a reset fires on the new downbeat), **free** (Hz), or **sequence step** (each played step's trigger, rests excluded). The gate is held for `gate` after a trigger and then released; it drops for the trigger's control block so a trigger during a held gate restarts the attack from the current level. With `sync` = 1, attack, decay, release and gate are beats, applied through `EnvGen`'s `timeScale` at 60/BPM; with 0 they are seconds. `~erroneusSetEnvParam` validates and snaps values (synced times to powers of two from 1/64 to 16 beats, divisions to the list); `~erroneusSetEnvSync` converts times between units at the current tempo. The Modulation Lab reads envelope values straight from the parameter store. `tests/envelope-render.scd` renders a track in NRT and checks clock and free envelope timing, a disconnected envelope, and the grain sync destination.

### Grain sync destination

Destination 13 (`~erroneusModTargetGrainSync`) moves a synced grain grid in whole doublings or halvings: the summed modulation × 4, rounded, is added to log2 of the base division, and the result is clipped to 1–16 grains per beat. Free grains (division 0) are unaffected; modulation cannot turn the grain clock on or off. The grid counts sixteenth-beat ticks of the 64-beat phase and fires on the ticks the current division lands on; because the divisions are nested powers of two, a change from modulation or the panel moves to the new grid at the next tick without an extra or a lost grain. This replaces the earlier per-division phase wrap, which could add a grain on a mid-beat change.

## Loaded samples (v0.3, extended in v0.6)

Each track plays one loaded sample. Capture mode, the built-in test source,
the eight-second capture buffer, `freeze` and the `feedback` return path were
removed. An unloaded track reads a short silent idle buffer, so it is quiet.
Mono samples use one mono file buffer for L/R
playback. Stereo samples use a pair of **independent mono** file buffers
(`sampleBuf` for left and `sampleRightBuf` for right), because stock
`GrainBuf` reads mono material. Both channel granulators receive the same
trigger, read position, pitch and envelope for coherent stereo processing.
`BufRd` separately reads the two file channels at a shared frame position
and original rate; direct and granular signals mix before the existing stereo
effects. The `loaded` parameter gates playhead telemetry and the sequencer.

`SoundFile` checks metadata; paired `Buffer.readChannel` operations load
the complete file into memory, with a configurable session budget (default
768 MiB) and a hard `BufRd` frame-addressing guard at 2^24 frames.
The budget reserves **new, resident, and retiring** sample allocations
so replacement does not silently exceed the intended cap. File loads
are asynchronous, with generation and engine-session tokens to reject
stale callbacks. Both stereo channel buffers are installed in a single
Synth parameter message only after both have loaded. Retired buffers
are freed after a server sync. A read failure before its completion
callback may need improved error recovery in a future iteration.

`samplePlayback = 3` adds native-rate stem mode. Its full-file Phasor is
driven by the shared transport running gate and the server clock reset
pulse; it does **not** wrap at the 64-beat rhythmic grid. The bundled
`~erroneusLaunchStems` control sets every loaded track to sample/stem
mode and triggers one shared clock reset to start their read cursors in
the same processing block. This is a common launch/reset for loaded
stems, not beat quantization of arbitrary future track switching.

`samplePlayback = 4` is Sync All: every playback region plays once per
loop, back to back, resampled as one sequence to fill the loop. A second
per-track table (`regionCumBuf`, 65 frames) holds each region's offset in
the regions laid end to end; `IndexInBetween` maps the loop phase to a
region and offset at audio rate. Edge fades are skipped where a region
ends exactly where the next begins.

**Waveform and onsets.** `erroneus-waveform.scd` analyzes each loaded file in `sclang` with `SoundFile` (chunked on AppClock; no server involvement) into a four-level min/max peak pyramid of the mono mix (32, 256, 2048 and 16384 frames per bin; drawing picks the coarsest level with at least one bin per pixel, and zooming past 32 frames per pixel reads the visible raw samples from disk and caches them) and a log-energy flux curve (dB rise per 512-frame hop). Onsets are local maxima of that curve above an adaptive threshold (local mean + k × deviation, k set by the sensitivity slider), at least 60 ms apart; positions are hop-resolution (~12 ms at 44.1 kHz) and fall on the hop containing the attack. This is an energy detector: it handles percussive material well and will miss soft or pitched, overlapping attacks. Regions are the spans between `0`, the onsets and the file length; the selection is a set of region indices, exposed as frame spans. A sensitivity change remaps the selection onto the new regions (selected when at least half covered by the old selection, else any overlap), so playback and the sequence are not cut off. Analysis is keyed by session, load generation and path, so replaced or unloaded samples discard their entry and late results are ignored.

**Selection sets.** A track can save its selection as named sets (at most 16, `~erroneusWaveformSetMax`), kept on the waveform entry, so they belong to the loaded file and go when it is replaced. A set stores frame spans; a region belongs to a set when its midpoint falls inside one of the spans, so a set survives onset edits (a split region stays covered on both sides). Two slots, A and B, each name a set or none (an empty set). The morph position x (0–1) gives the selection: regions in both sets always; of the regions only in A, the first round(x × n) in a fixed seeded shuffle are dropped; of those only in B, the first round(x × m) in the same kind of shuffle are added. The selection therefore changes monotonically from A to B, its size moves roughly linearly, the changes are spread across the file rather than sweeping it, and a position always gives the same selection. Only a changed selection is passed on: it reaches direct playback and the sequencer through the same path as a click (direct playback takes it at its next boundary, see *Region tables*), so a fader sweep makes as many region pushes (and sequence undo steps) as distinct selections it passes through. Steps of regions that drop out lose their tails and rolls, as with any deselection. The track-level API (`~erroneusSetSelectionMorph`, `~erroneusSetSelectionSlot`, `~erroneusSaveSelectionSet`, `~erroneusUpdateSelectionSet`, `~erroneusDeleteSelectionSet`, `~erroneusRecallSelectionSet`) is what a controller mapping should call.

**Limitations:** in-RAM audio only (no disk streaming), no crossfaded
source changes, no
pitch-preserving time stretching. The 2^24-frame guard prevents unsafe
long-file reads but rejects files longer than about 5m50s at 48 kHz.
For aligned stem remixing the source files should be aligned and the
same length: their independent full-length loops repeat on each
file's own boundary. Hardware listening, GUI responsiveness,
stereo separation, rapid reload/unload and four-track CPU remain to be
verified on the Latitude 7300. See issue #17 for controlled profiling.

### Region tables

Each track has two banks of region tables (pairs of frames, padded past the last pair, plus the Sync All offsets) and a count per bank. `~erroneusRegionPush` writes the bank the track is not playing and points `regionBank` at it; while a switch is pending it rewrites that pending bank. The track switches banks only at a boundary: the loop trigger in Sync Each, Retrigger and Sync All, the wrap in Free, at once in Stem, which reads no regions. It reports the bank it plays (`/erroneusRegionBank`), so the engine never writes that one; a write landing in the few milliseconds between a switch and its report is the remaining, rare, risk. A table therefore never changes under the playhead, which used to make every selection change a click.

Sync Each and Retrigger rotate: at each loop the track plays the first region starting after the one it just played (fed back through `LocalIn`), found with `IndexInBetween` in the bank in force, wrapping to the first. Before, the region was the loop count modulo the region count, so any change re-indexed the rotation mid-region. A clock reset starts on the first region. `tests/region-render.scd` checks rotation through a changed selection, regions added ahead, Free switching at its wrap, Sync All finishing its loop, and reset.

### Pads

A pad hit (`pad` command, `~erroneusPadHit`) resolves its region in the language (`~erroneusPadRegion`: the Nth selected region in file order, else the file's Nth region), sets Position, and sends the region's frames and velocity gain to the track with a trigger (`jumpStart`, `jumpEnd`, `jumpGain`, `t_jump`). The track's `padTiming` control (registry `padTiming`, saved with the project) decides when the jump happens: at once, or at the track's next boundary (the loop trigger in Sync, Retrigger and Sync All, the wrap in Free; Stem has none and jumps at once). A jump that cuts into sound (at once, or Free at its wrap) fades out over Fade out, jumps, and fades in over Fade in. At a loop boundary the pad region simply replaces the next region. Free and Stem reset their read position to the region's start and play on. Sync, Retrigger and Sync All hold the pad region (`pad[\active]`) from the jump to the next loop boundary: Sync and Sync All read it at their usual speed from a phase that starts at the jump (at a boundary, the loop's own phase), and Retrigger restarts its read there. The pad region is fed back as the region playing, so the rotation continues after it; Sync All runs on through its sequence from the pad region's place. A pad region that started mid-loop fades out before that boundary. The velocity gain multiplies direct playback for the pad region only: until that boundary, or in Free and Stem until playback passes the region's end or wraps. The pad signals live in one event (`pad`) in the track SynthDef, whose function is close to SuperCollider's limit of 255 variables. The track SynthDef is also too large for a single OSC message: the engine's `.add` loads it from a file, and the render tests do the same with `d_load`.

The region bounds are control rate and the read position audio rate, and SuperCollider interpolates a control input across the block when it mixes it into audio-rate math. When a bound jumps, the read position sweeps between the old and new region for one control block, about 1.3 ms of noise. The pad jump keeps the output silent for that block. Sync and Retrigger loop boundaries have the same glitch today, with or without pads: there the read position also wraps up to a block before the control-rate region switch. Fixing that means switching regions at audio rate. `tests/region-render.scd` checks what each mode plays after a pad at once and at the next boundary, that the jump does not click, a flam, and that the velocity gain lasts for the pad region only.

## Position reference

Live audio input was removed: the instrument focuses on playing back long samples, tracks and stems. Position is an absolute address in the loaded file. The server boots with zero hardware input channels. Scan Hz defaults to 0; modulation and scan are additive offsets.

### Device-independent performance controls

Design the next gesture layer around normalized actions, not assumptions about devices. Start with keyboard shortcuts for track selection, freeze, safe mute and scene/gesture engagement, and a mouse XY performance surface. Later, an Intuos/Bamboo pen can act as a mouse for XY and optionally feed pressure, pen-tip state, and available buttons into the same gesture dispatcher via a Linux-to-OSC bridge. Pressure, tilt and touch features must be detected rather than assumed for an older tablet.

Potential mappings (experiments, not fixed canon): X = state A/B morph, Y = chaos depth; pressure = grain intensity, distortion, or modulation gain; pen-down = engage, pen-up = hold/release; recorded drawn paths = loopable modulation trajectories. When we implement interpolation, that shared control state should be canonical so external MIDI or OSC does not desynchronize Qt sliders or other controllers.

Rate-limit/decimate incoming GUI or tablet events in the control layer, then smooth appropriate parameters on the audio server. Do not send per-sample OSC events. Keep a keyboard-accessible panic/mute action independent of controller focus whenever possible.

## Command layer and performance state (#14)

`erroneus-control.scd` (loaded by `erroneus-v0.scd`, no server needed) is the one way controls should read and change the instrument. It has four parts:

- **Parameter registry** (`~erroneusParams`, ordered by `~erroneusParamOrder`). Each entry has a key, scope (`global` or `track`), label, unit, kind (`continuous` with lo/hi/warp, `stepped` with ascending numeric steps, `toggle`, or `choice` with symbolic steps), optional step names, a default (per track where they differ) and, for modulation destinations, its destination ID. It covers transport (`bpm`, `running`, `metronome`), the selected track, the 14 main track parameters (defined once in `~erroneusTrackParamSpecs`), modulators, modulation ranges, envelopes, mute, grain sync, playback mode, loop length, direct rate, edge fades and the insert slots. Insert module parameters are addressed as `<slot>.<param>`, e.g. `filter.cutoff`, and always mean the slot's current module; their metadata comes from the module.
- **Reading**: `~erroneusGet.(key, track)` and `~erroneusGetNormalized.(key, track)`. Normalized values are 0–1 positions as a fader sees them: the warp for continuous values, the step index for stepped ones. Synced envelope times step through the beat lengths.
- **Notifications**: `~erroneusSubscribe.(name, { |key, track, value, source| })`. Every change is reported, whoever made it: the engine-side setters (`~erroneusSetParam`, `~erroneusSetTempo`, `~erroneusSetTrackMute`, the insert setters …) announce it after updating the store and the server. Actions run synchronously in the changing thread; a subscriber that touches views defers that itself. `source` is the dispatcher's caller (e.g. `\mainPanel`, `\keyboard`, `\mpd32`) or `\api` for direct calls, so a controller can recognize its own changes, for example for pickup.
- **Dispatcher**: `~erroneusDispatch.(command, args, source)` answers true, or false with a warning, leaving state untouched, for an unknown command, parameter or track or an invalid value. Values are clamped, snapped to steps, or rejected when they cannot be a valid value (a choice that does not exist, a track selection outside 0–3). A track argument may be `\selected`.

| Command | Arguments | Effect |
|---|---|---|
| `set` | track, key, value | Set a parameter (track `nil` for global ones) |
| `setNormalized` | track, key, 0–1 | Set from a fader/knob position |
| `selectTrack` | track | The track keyboard, MIDI and the single-track windows act on |
| `resetClock` | | Bar 1, beat 1 |
| `resetTrack` | track | Main parameters, grain sync and inserts to defaults; modulators, envelopes, mute and playback kept |
| `pad` | track, pad 0–15, velocity 0–1 | Jump to the pad's region (see *Pads*), played at a gain from velocity |
| `panic` | | Mute every track (levels kept), stop sequencers, pause the clock |

The stores behind the registry are still the existing ones (`~erroneusTrackParams`, `~erroneusInsertStates`, `~erroneusTrackMutes`, …); the registry's accessors are the only intended path to them. `tests/control.scd` checks that every store key is registered and is a synth control, that defaults are valid, normalization round trips, dispatch, validation, notifications, selection, insert addressing, panic and reset.

**Windows.** The main, Modulation, Sequencer and Samples windows read the store and change it only through the dispatcher, each with its own source tag; none keeps a copy of the values. The main, Modulation and Sequencer windows subscribe on open and unsubscribe on close; the Samples window is redrawn by the engine setters it uses, as before. The main panel updates just the widgets a change affects: at once for changes made in the GUI thread, otherwise once per AppClock tick (`~erroneusRefreshLater`), so a burst of controller messages costs one redraw. The Modulation and Sequencer windows show the shared selected track. Every window handles the performance keys (`~erroneusPerformanceKey`): Esc panic, 1–4 select, M mute selected, P pause/resume; keys with Ctrl, Alt or Cmd, and keys a focused text or number box takes, are left alone. Onset snap is engine state (`~erroneusSetSnapOnsets`): the store keeps the raw position and `~erroneusSetParam` sends the snapped one. The single-track lab panel (`erroneus-gui.scd`) was retired.

**Smoothing and rate limit.** Changes reach the synths in two steps, so a hardware knob or a fast slider neither floods the server nor steps audibly:

- *Rate limit (language).* The store takes every value at once (so displays and controller pickup see it immediately), but `~erroneusSetParam` sends at most `~erroneusParamSendHz` (60) messages per second per track parameter. A value arriving sooner is held and the latest one is sent when the interval ends, so the last value always arrives, within about 17 ms. A new engine session cancels sends still waiting.
- *Smoothing (server).* Continuous track synth controls glide to new values. Registry entries marked `smooth` get the glide time as their control lag when the engine starts (`~erroneusControlLags`): the main sound parameters, modulator rate and depth, and envelope depth. The time is provisional and configurable until it has been judged by ear on hardware: `~erroneusSmoothTime` (default 0.05 s) for all of them, `~erroneusSmoothOverrides[key]` per parameter, 0 for off; restart the engine to apply. Position is not smoothed, so jumps and onset snap stay jumps; Level is smoothed on the output strip (20 ms) and the insert modules smooth their own controls. Random evolve is unchanged. Discrete controls (destinations, waves, divisions, triggers) switch at once.

`tests/control.scd` checks that every track synth control's lag matches its glide time, that the settings reach the SynthDef, and, with a stand-in synth, the rate limit's timing.

### MIDI controller adapter (#15)

`erroneus-midi.scd` (loaded by `erroneus-v0.scd`, no server or device needed) turns MIDI input into dispatcher commands with the source `\mpd32`. It adds no semantics of its own: a controller map (`~erroneusMidiMaps[name]`) is plain data, a list of bindings from a message (`cc`, `note`, `touch` or `mmc`, channel, number) to a registry parameter (track 0–3, `\selected` or none; the 0–127 value is a normalized position) or to a command or named action run on press. `~erroneusMidiUse.(name)` switches maps; `~erroneusMidiHandle.(msg, chan, num, value)` is the whole input path, so `tests/midi.scd` drives it without a device. `~erroneusMidiConnect` finds the map's device by ALSA client and port name and listens to that source only; the engine calls it at start (`~erroneusMidiAutoConnect = false` skips that). Device loss is not detected: reconnect by calling it again.

- *Pickup.* Bindings are `\catch` (default) or `\jump`. A catching control is released by any change to its parameter from another source, by a change of selected track (for `\selected` bindings), by a new insert module (for that slot's parameters), and, as a fallback for state that changes without a notification, when the value no longer matches what the control last set. It catches again when its position comes within 0.02 of the value or moves across it. `selectionMorph` is a registry parameter (it reads 0 and ignores sets without a ready waveform), so morph faders pick up like the others.
- *Rate limit.* Each binding dispatches at most `~erroneusMidiMaxHz` (60) times per second, holding the latest value as the engine's own limiter does; track parameters are also limited and smoothed on their way to the server.
- *Transport and clock.* Only MMC transport is used (the MPD32 also sends realtime Start/Stop). MIDI clock and other realtime messages are not listened to: the internal clock stays the only timing authority until external sync is built on purpose.
- *Status.* `~erroneusMidiStatusText` gives one line, the device and controls moved but still waiting for pickup with the direction to move them; the main window shows it.

- *Pads.* A binding with `velocity: true` appends the press value (0–1) to its command's arguments; the MPD32 pads use it with the `pad` command.

The provisional MPD32 map is in README.md and MPD32.md. NRPN and relative (INC/DEC) knob modes are not used yet: all factory presets and the Erroneus preset send plain CC.

### OSC contract (specified, not implemented)

When an OSC interface is added it should map one-to-one onto the dispatcher and registry, so it adds no semantics of its own. It should listen on localhost only unless explicitly configured. Tracks are 0-based (the panels show 1–4); global parameters use track -1. Values are floats; toggles are 0/1; choices (insert modules) are strings.

| Address | Arguments | Meaning |
|---|---|---|
| `/erroneus/set` | track, key, value | `set` |
| `/erroneus/setNormalized` | track, key, 0–1 | `setNormalized` |
| `/erroneus/selectTrack` | track | `selectTrack` |
| `/erroneus/resetClock` | | `resetClock` |
| `/erroneus/resetTrack` | track | `resetTrack` |
| `/erroneus/panic` | | `panic` |
| `/erroneus/get` | track, key | Reply `/erroneus/value track key value normalized` |
| `/erroneus/params` | | One reply `/erroneus/param key scope kind label unit lo hi warp default` per registry entry |
| `/erroneus/subscribe`, `/erroneus/unsubscribe` | | Start or stop change reports to the sender |
| `/erroneus/changed` (sent) | track, key, value, normalized, source | One per change, for subscribers |

A rejected command replies `/erroneus/error command message`. Clients should send at most about 60 messages per second per parameter; smoothing happens on the audio server. Tempo, running and reset are requests: the server-owned clock stays the only timing authority, and no clock or timing signal is sent over OSC. Sample loading, sequences, selection sets and projects are not part of this first contract.

## Shared master tempo clock (v0.5)

The four tracks share a single server-side fixed-4/4 musical timeline. A dedicated \erroneusClock SynthDef advances a 64-beat Phasor at audio rate using BPM / 60 and SampleDur. The clock publishes five *non-audible* audio-bus signals: normalized beat phase, normalized bar phase, a reset downbeat pulse, the transport running gate, and a 64-beat cycle phase. The clock Synth is the head node of the execution group, before every track Synth, so their grid boundaries use the same block-aligned timebase. These buses must never be routed to hardware outputs.

Global tempo is 30–300 BPM (120 default). A tempo change adjusts the phasor increment without resetting its phase. Pause stops musical-phase advancement and suppresses quantized grain events; resume continues from the held phase. An explicit reset trigger moves phase to bar 1, beat 1. When playing, reset generates a downbeat event; when paused, it sets phase to the downbeat without firing events. Engine stop/restart initializes a new transport at phase zero. Meter is fixed at four beats per bar in this prototype.

Each track defaults to clockDivision=0 and keeps its original probabilistic Dust.kr grain triggering. Clock divisions of 1, 2, 4, 8 or 16 specify evenly spaced *grains per beat*. Grain onsets are audio-rate sixteenth-beat ticks of the shared phase that land on the division's grid (see *Grain sync destination*), so changing a division mid-beat no longer adds a trigger; parameter changes are not yet bar-quantized. Free-mode direct file playback, scan and granular read position remain independent of transport.

Each of four per-track modulators independently defaults to *free-running Hz* mode. Optional modNSyncDivision controls accept 1, 2, 4, 8 or 16 **cycles per four-beat bar** (or 0 for Hz mode). Sine/triangle waves derive phase from the shared clock; step/smooth-random and decay-envelope sources trigger on shared subdivisions. Smooth-random interpolation time and envelope decay are fixed in seconds for now; they do not scale with tempo. During transport pause, periodic phase is held and new grid events cease, but existing envelopes and smoothing tails may decay.

Public sclang functions: ~erroneusSetTempo, ~erroneusSetClockRunning, ~erroneusResetClock, ~erroneusSetTrackDivision and ~erroneusSetModSyncDivision. This is intentionally device independent. MPD32, keyboard, GUI, OSC and external synchronization must eventually call these common transport APIs, not introduce independent clocks.

The internal clock remains the only timing authority. An eventual MIDI clock follower (24 PPQN) should estimate/filter external tempo and phase, translate start/continue/stop/song-position messages into transport commands, and discipline the single server clock rather than giving each track its own scheduler. Latency, jitter, dropout/relock and phase-reset policy need hardware measurements before promising external sync accuracy. Future work also includes configurable meter, bar-quantized scenes/capture, pitch-preserving time stretching, phase offsets and swing. Native-rate stem playback now uses the clock reset/run signals without inheriting the 64-beat loop length.

### Deterministic direct playback

The clock phase now spans 64 beats and is published on a fifth private audio bus channel; beat and four-beat bar phase remain normalized. Supported loop lengths divide the master cycle exactly. Direct sample Sync maps loop phase onto sample frames, while Retrigger uses grid boundaries and a native-rate frame counter with end-of-file silence. Both obey transport pause; Free mode remains independent. The optional accented click reads the same clock and has matching output limiter latency. Granular reading and direct playback remain separate paths, mixed by Grain Mix. This is varispeed, not pitch-preserving time stretch; switching modes or lengths is not launch-quantized.

## Clock verification boundaries

The headless compiler and pure math reference test cover graph construction, command existence and intended subdivision arithmetic; they do not verify scsynth trigger timing or hardware latency. On Latitude 7300, compare audible transients at 80, 128 and 170 BPM; verify pause/resume/reset; confirm unsynced grains and modulators remain independent; and record CPU/headroom. Hardware verification is required before claiming timing accuracy.

## Testing strategy

The CI check compiles the actual SynthDef with `.asBytes`, which catches language parsing and SynthDef graph construction errors. Since CI has no reliable audio device, real-time signal behavior and audible feedback stability must be checked separately on a configured SuperCollider server.

## Step sequencer (in progress)

`erroneus-sequence.scd` is the sclang side: a per-track data model (`tests/sequence.scd`) and the upload of its compiled hits. Steps are regions (identified by their frame span, not index), rests and duplicates; each step has a tail and an optional roll (repeat rate above the step rate, ramp, jitter, chance, decay, pitch, seeded). Selection sync inserts new regions beside their time neighbours and never undoes manual edits; deleting a still-selected region suppresses it until restored. Every edit is one undo step and re-pushes the track's tables.

Playback lives in the track SynthDef and is off by default (`seqOn = 0` leaves all existing paths untouched). Two fixed-size buffers carry the sequence: ascending hit times in beats (row 0 is a silent sentinel at -1), and 8 floats per hit (start/end fraction, tail beats, amp, pitch ratio, slot length, region flag). The synth advances its own sequence position from the increments of the shared 64-beat phase, so any sequence length loops cleanly and follows pause, tempo and reset. A hit starts when the position reaches its time (or on wrap, transport reset or enable), never on a table or length swap, and latches its row, then plays the region at its own rate for min(region, slot), or region + tail when a tail is set; the granular layer scans from the same region start. A later hit retriggers the voice (monophonic per track). Requires a loaded sample (sample mode). `tests/sequence-render.scd` renders the synth offline with scsynth and checks timing, rests, loop, tail, roll decay, and that a table swap mid-play (an edit while playing) never starts a hit: new steps sound only when the sequence reaches them.

Limits for now: at most 1023 hits per sequence (extra roll hits are dropped); retriggering a still-sounding hit has no crossfade.

## Insert slots

Every track has two insert slots between its sound and its output strip: **Filter**, then **EQ**. Each slot holds one module at a time, chosen per track; **Off** runs no synth, so the track bus passes straight on. A module is a SynthDef that reads the track's stereo bus and writes it back with `ReplaceOut`. It must add no latency, so stems stay aligned across tracks.

The slots are listed in `~erroneusInsertSlots` (in chain order) in `erroneus-v0.scd`. Each has its own module file, `erroneus-filter.scd` and `erroneus-eq.scd`, whose modules register with `~erroneusInsertRegister.value(kind, module)`. `erroneus-eq.scd` documents the contract: an id stored in project files, a menu name, a SynthDef factory, and parameter metadata, plus a band layout for the panel. A parameter is either **stepped** (`steps`: allowed values, snapped to the nearest; optional `names` draw it as a button) or **continuous** (`spec`: a `ControlSpec`, values clipped to its range). The engine (`~erroneusSetInsertModule`, `~erroneusSetInsertParam`, `~erroneusResetInsert`, with per-slot shorthands such as `~erroneusSetFilterParam` and `~erroneusSetEqParam`), the project file and the main panel's slot boxes work only from that metadata. A new module therefore needs no engine or GUI changes, and a new slot kind needs one entry in `~erroneusInsertSlots` plus a panel look. Each track keeps the settings of every module in every slot, so switching modules and back restores them.

Switching modules frees the old synth and starts the new one in a single bundle, placed right after the nearest running insert earlier in the chain (or after the track synth), so the slots keep their order whichever are Off. The change is not crossfaded, so a click is possible.

Filter cutoff is the first insert modulation destination (`~erroneusModTargetFilterCutoff`, 14). The track synth sums that destination like any other and writes it, in octaves, to a per-track control bus, `~erroneusInsertModBuses`, passed to the track as `insertModBus`. A slot lists the controls its modules must have in `modControls` (the filter slot: `cutoffMod`); when an insert synth starts, the engine maps those controls to the track's bus channels in order (`"c<index>"` arguments in the same bundle), and the compile test checks every module has them. The insert runs after the track synth in the same block, so it reads the current value with no extra latency. The value on the bus is already in octaves (the summed modulation times the track's Filter cutoff range, 10 by default: the whole 20 Hz–20 kHz range, so full depth opens or closes the filter from any setting); each filter model adds `cutoffMod` octaves to its frequency after the knob glide (the comb applies it to Freq), clipped to the model's range. Other insert parameters are not destinations yet; adding one means a bus channel, an entry in `modControls`, a destination ID and a menu name.

### Filter models

All are stereo and have a 20 ms in/out crossfade. Cutoff is continuous, 20 Hz–20 kHz on an exponential knob, and glides over 20 ms in octaves rather than Hz, so a jump moves evenly in pitch instead of covering most of the range in the first control block. The default model is **Multimode 12** with its lowpass fully open, which is transparent.

Filters that will be swept fast (by hand now, by modulation later) need a topology that stays stable while its cutoff moves. Direct-form biquads do not: the first Multimode, built from `BLowPass`/`BBandPass`/`BHiPass`/`BBandStop`, spiked to 10–650× the input when the cutoff jumped across the range, and no short lag fixed it (60 ms in octaves still left 10–50× with resonance). The `RLPF` family is worse: it is also inaccurate and unstable once freq × rq nears Nyquist. Stock SuperCollider has no state-variable filter, so Multimode uses `SVF` from **sc3-plugins**. CI installs the plugins; without them the model is not registered and a warning says so.

- **Multimode 12** (`multimode`, default): two-pole lowpass, bandpass, highpass and notch from one `SVF`, mode changes crossfading over 20 ms. `SVF`'s own resonance is dull (Q 0.5) at 0 and flat near 0.02, so Res 0–1 maps to 0.02–0.97, short of self-oscillation. As on analog state-variable filters, resonance peaks the band in BP mode as it peaks the lowpass. `SVF` dulls the top end slightly even at 20 kHz (−1.7 dB at 10 kHz), so in LP mode the filter fades to the dry signal over the top octave of cutoff (10–20 kHz): fully open is exactly transparent.
- **Ladder 24** (`ladder`): four-pole transistor-ladder lowpass (`MoogFF`). Resonance reaches the edge of self-oscillation; the passband thins as it rises, as on the hardware, partly made up. Drive feeds up to 24 dB into a `tanh` stage before the ladder, blended in so drive 0 is exactly clean.
- **Comb** (`comb`): tuned feedback comb (`CombC`) at 20 Hz–5 kHz, feedback −98 % to +98 % (negative sounds an octave down with odd harmonics only), and a dry/wet mix. The wet level is scaled by √(1 − g²) to hold broadband loudness steady; tones near the comb's pitch still ring loud and the track limiter catches them.

`tests/filter-render.scd` measures each model: transparency at default settings, slopes, modes, resonance, drive and bypass, and checks that fast cutoff jumps are no louder than a slow sweep.

### EQ modules

**550 4-band** (`eq550`, the default), inspired by the API 550B. It has four bands with seven switched frequencies each (LF 30–400 Hz, LMF 75 Hz–1 kHz, HMF 800 Hz–12.5 kHz, HF 2.5–20 kHz), gain in steps of 0, ±2, 4, 6, 9 and 12 dB, and a peak/shelf switch on LF and HF. Bandwidth is proportional to gain: Q 0.5 when flat, rising to about 1.9 at ±12 dB. Shelves have a slight bump near the corner. The EQ in/out switch crossfades over 20 ms, and frequency and gain changes glide over 30 ms. It is built from stock biquads (`BPeakEQ`, `BLowShelf`, `BHiShelf`) and is linear: there is no model of the console amplifier's saturation. At 0 dB on every band it is transparent. `tests/eq-render.scd` measures boost, cut, bypass, and peak versus shelf.

## Project files (v1)

`erroneus-project.scd` saves and loads the whole instrument state as one JSON document (extension `.erroneus`). It stores musical settings only. Synth, bus and buffer IDs are never written. `~erroneusSaveProject` captures live state, `~erroneusProjectNormalize` turns it into a canonical, validated structure, and a small writer emits it with sorted keys, so saving the same state twice gives the same file. Loading goes through the same normalizer: unknown keys are ignored, missing values take their defaults and out-of-range values are clamped to the panel ranges. A file whose `format` is not `"erroneus-project"`, or whose `version` is newer than the reader, is rejected without changing anything.

```text
format          "erroneus-project"
version         1
transport       bpm (30-300), running (bool), metronome (0-0.15)
tracks[4]
  sample        null | { path (relative to the project file, "/" separators),
                         absolutePath, normalize (bool) }
  params        amp grainMix density grainDur pitch position scanHz spray
                ringMix root ringTime drive space evolve
  mods[4]       wave (0-4) target (0-14) rate (Hz) depth (0-1) syncDivision
  modRanges     { <destination key>: full-depth range }, optional, defaults when absent
  envs[4]       target (0-14) depth (-1..1) trigger (0 clock | 1 free | 2 sequence)
                division (0.25-16 per bar) rate (Hz) sync (0 seconds | 1 beats)
                attack decay sustain (0-1) release gate; optional, defaults when absent
  mute, grainDivision
  filter        module (id, e.g. "multimode" | "ladder" | "comb" | "off"),
                settings { <module id>: { <param key>: value } } for every module
  eq            module (id, e.g. "eq550" | "off"),
                settings { <module id>: { <param key>: value } } for every module
  playback      mode (free | syncEach | retrigger | stem | syncAll), beats,
                rate (-2..2), fadeInMs, fadeOutMs, snapToOnsets
  onsets        sensitivity, added[], removed[] (frames),
                moved[] ([detectedFrame, currentFrame]), selected[] (spans)
  selectionSets sets[] { name, spans[] }, a, b (index into sets, absent = none),
                morph (0-1)
  sequence      stepDiv, autoLength, length, playing, suppressed[] (spans),
                steps[] { kind (region | rest), span, tail, roll }
```

Positions are integer source frames, and regions are identified by `[startFrame, endFrame]` spans, not by index. Onset detection is deterministic, so the same file at the same sensitivity gives the same detected onsets. Manual edits are stored as differences from detection. A saved selection whose span no longer exists, for example because the file changed on disk, is dropped with a warning. Sequence step IDs and undo history are runtime state and are not saved.

Parameter values come from an engine-side store, `~erroneusTrackParams`, written by `~erroneusSetParam` whichever panel sends the value (see *Command layer and performance state*). Open windows follow a load through change notifications. A load proceeds in stages: transport and track settings apply first; then the samples are loaded, keeping any already loaded from the same file with the same normalization; once each file's analysis is ready, its markers, selection (which drives direct playback), snap and sequence are restored. A new load, or an engine restart, cancels one in progress. `tests/project.scd` covers JSON writing, validation, path resolution and a save, change, load round trip without a server.

Autosave writes the same format, one file per engine session (and per Save or Open), to `~erroneusAutosaveDir`. It writes only when the encoded project differs from the state at the session start or at the last Save or Open, and skips ticks while a project load, a sample load or an onset analysis is running. Sample paths in an autosave are relative to the autosave folder, so they resolve through the absolute path. Recovering loads the file and leaves the project untitled, so a Save never targets the autosave folder by accident.

Not yet: collecting samples into the project folder, a configurable sample library search path, and saving undo history or waveform view state. Scenes (P3) will need their own section in this format.
