# Akai MPD32: captured MIDI behavior

Groundwork for #15. These notes record what the MPD32 sent when captured with `aseqdump` on Linux (2026-12-17/18). They describe the presets as loaded at the time, not fixed hardware behavior. Notes, channels and CC numbers are per-control preset settings on the unit. The mapping adapter must therefore read them from a replaceable map, not hardcode them.

To capture again: `aseqdump -p "Akai MPD32"`.

## Connection

- USB class-compliant, ALSA client `Akai MPD32` (client number varies) with three ports.
- In every capture, all traffic arrived on **Port 1**. Ports 2 and 3 were silent.

## Working preset: preset 1, "Erroneus"

Preset 1 is preset 21 (the generic factory preset) with only the slot, the name, the pad notes and the switch modes (all momentary) changed, written from [mpd32/erroneus-preset.syx](mpd32/erroneus-preset.syx) (see *Writing presets from the computer*). Control assignments below are read from the preset dump, so they no longer depend on inference from captures.

| Control | Message (MIDI channel 1) | Notes |
|---|---|---|
| Pads, banks A–D | Note on/off 36–99, chromatic, 16 per bank (A 36–51, B 52–67, C 68–83, D 84–99) | Factory preset 21 instead uses A 36–51, B 48–63, C 60–75, D 72–87 |
| Pad pressure | Channel aftertouch | 0–127 |
| Faders 1–8, control bank A | CC 20–27 | 0–127 |
| Faders 1–8, control bank B | CC 61–63, 70–74 | |
| Faders 1–8, control bank C | CC 92–95, 102–105 | |
| Knobs, control bank A | CC 3, 9, 14–19 | 0–127 |
| Knobs, control bank B | CC 52–55, 57–60 | |
| Knobs, control bank C | CC 83, 85–91 | |
| Switches S1–S8, control bank A | CC 28, 29, 30, 31, 35, 41, 46, 47 | Momentary: 127 on press, 0 on release |
| Switches S1–S8, control bank B | CC 75–82 | |
| Switches S1–S8, control bank C | CC 106–113 | |
| Transport | MMC SysEx `F0 7F 7F 06 xx F7` | `05` rewind, `04` fast forward, `01` stop, `02` play, `06` record |
| Transport (also) | Realtime Start / Stop, Song Position 0 | Play sends Start, stop sends Stop, a second stop sends Song Position 0 |
| Clock | none | |

## Performance map

The adapter (`erroneus-midi.scd`, see ARCHITECTURE.md) maps the Erroneus preset as follows; the map is provisional until playtested, and the user-facing table is in README.md.

| Controls | CC | Target |
|---|---|---|
| Faders 1, 3, 5, 7 (bank A) | 20, 22, 24, 26 | Level, tracks 1–4 |
| Faders 2, 4, 6, 8 (bank A) | 21, 23, 25, 27 | Selection morph, tracks 1–4 |
| Knobs, bank A | 3, 9, 14–19 | Selected track: density, grain length, pitch, position, scan Hz, drift, filter cutoff, filter res. Knob 1 sets grain sync (1/4–1/64) instead of density while the track's grains are synced. |
| Knobs, bank B | 52–55, 57–60 | Selected track: filter cutoff, filter res, mod 1 rate/depth, mod 2 rate/depth, env 1 depth; metronome |
| Pads, banks A–D | Notes 36–99 | Tracks 1–4, pads 1–16: jump to the track's Nth region; velocity sets its level |
| S1–S4 (bank A) | 28–31 | Select track 1–4 |
| S5, S6, S8 (bank A) | 35, 41, 47 | Mute selected (toggle), reset selected, panic |
| Transport (MMC) | | Play: resume. Stop: pause, or bar 1 when paused. Rewind: bar 1 |

Pad pressure (aftertouch), knob and fader bank C and switch banks B–C are unmapped.

## Behavior that matters for the adapter

- **Knobs send absolute values and remember their own position.** After a preset change or a GUI edit, a knob's next value can jump away from the software's current value, so pickup (soft takeover) is needed. This applies to faders as well.
- **Transport arrives twice,** as MMC and as realtime Start/Stop. Listen to one source, or each press acts twice.
- **Some presets send MIDI clock continuously** (an earlier preset did, with no Start/Stop; preset 21 and the Erroneus preset do not). The internal clock is the only timing authority (see ARCHITECTURE.md), so the adapter must drop incoming clock until external sync is implemented on purpose.
- **Pad velocity works, but sensitivity is a unit setting and can be high.** Full Level was off. With lowered sensitivity, 95 hits ranged 5–127 (median 48, 13% at 127). In preset 21, 57 of 100 hits were 127, so sensitivity appears to be stored per preset. A gentle velocity curve in software may still help in the 64–111 range.

## Writing presets from the computer

Akai doesn't document the preset SysEx format; the layout below was decoded on 2026-12-18 by comparing dumps of all 30 presets, and writing was confirmed on the unit. Back up a preset before overwriting it (Global mode → SysEx TX sends one preset at a time over USB Port 1; capture with `amidi -p hw:X,0,0 -r file.raw`).

**Preset dump** (1033 bytes; the unit sends it, and sending it back writes it):

| Offset | Size | Contents |
|---|---|---|
| 0 | 7 | `F0 47 00 6C 10 08 01`: SysEx, Akai, device 0, MPD32, preset dump, length 1025 (two 7-bit bytes) |
| 7 | 1 | Preset slot, 1–30. Writing goes to this slot |
| 8 | 8 | Name, ASCII, space-padded |
| 16 | 28 | Preset-wide settings, mostly undecoded; 16–17 appear to be tempo (`00 78` = 120) |
| 44 | 64 × 8 | Pads, banks A–D: `03`, channel (0 = ch 1), note, `00`, flag, `00 00 00` |
| 556 | 24 × 7 | Knobs, control banks A–C: type, channel, CC, min, max, 2 more bytes |
| 724 | 24 × 5 | Faders, control banks A–C: type, channel, CC, min, max |
| 844 | 24 × 7 | Switches, control banks A–C: type, channel, CC, mode (0 momentary, 1 toggle: the switch latches, its light stays on, and it sends 127 and 0 on alternate presses), value, `00 00` |
| 1012 | 20 | Undecoded (probably transport or note repeat) |
| 1032 | 1 | `F7` |

There is no checksum: the factory "Generic" presets 21–30 differ only in byte 7.

**Writing.** Send the dump unchanged in form (command `10`) on Port 1, e.g. `amidi -p hw:X,0,0 -s file.syx`. The unit stores it in the slot named by byte 7 and replies `F0 47 00 6C 11 00 02 <slot> 00 F7`; resending a dump identical to what the slot already holds produced no reply. Start a separate reader first to catch the reply (`amidi -p hw:X,0,0 -r reply.raw -t 10 &`), and check for it: on 2026-12-19 a send through the ALSA sequencer (`aseqsend`) and one with `amidi -s file -d` were not stored and got no reply, for reasons not found, while the same file sent with the reader running was stored. The raw port must be free (in SuperCollider, `~erroneusMidiDisconnect.value`). The unit keeps playing its previous copy of a preset after a write, even with the new name on screen, until you switch to another preset and back. Only change fields whose meaning is known; leave undecoded bytes as dumped.

The Erroneus preset was made this way from preset 21. Factory backups are kept locally (`mpd32/dumps/`, git-ignored), not in the repository.
