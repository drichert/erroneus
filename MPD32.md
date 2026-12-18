# Akai MPD32: captured MIDI behavior

Groundwork for #15. These notes record what the MPD32 sent when captured with `aseqdump` on Linux (2026-12-17/18). They describe the presets as loaded at the time, not fixed hardware behavior. Notes, channels and CC numbers are per-control preset settings on the unit. The mapping adapter must therefore read them from a replaceable map, not hardcode them.

To capture again: `aseqdump -p "Akai MPD32"`.

## Connection

- USB class-compliant, ALSA client `Akai MPD32` (client number varies) with three ports.
- In every capture, all traffic arrived on **Port 1**. Ports 2 and 3 were silent.

## Working preset: preset 21 (generic factory preset)

| Control | Message (MIDI channel 1) | Notes |
|---|---|---|
| Pads, banks A–D | Note on/off 36–99, chromatic, 16 per bank (A 36–51, B 52–67, C 68–83, D 84–99) | Only 84–87 seen in bank D |
| Pad pressure | Channel aftertouch | 0–127 |
| Faders 1–8 | CC 20–27 | 0–127 (attribution inferred from message counts) |
| Knobs, control bank A | CC 3, 9, 14–19 | 0–127 (inferred) |
| Knobs, control bank B | CC 52–55, 57–60 | 0–127 (inferred) |
| Knobs, control bank C | CC 83, 85–91 | 0–127 (inferred) |
| Switches S1–S8 | CC 28, 29, 30, 31, 35, 41, 46, 47 | Momentary: 127 on press, 0 on release |
| Transport | MMC SysEx `F0 7F 7F 06 xx F7` | `05` rewind, `04` fast forward, `01` stop, `02` play, `06` record |
| Transport (also) | Realtime Start / Stop, Song Position 0 | Play sends Start, stop sends Stop, a second stop sends Song Position 0 |
| Clock | none | |

"Inferred" means the capture can't show which physical control sent a CC. Fader sweeps produced about 25 messages; knob sweeps produced 80–160. The three knob groups assume the control bank button was used to cycle through banks A–C. Check this before relying on it.

## Behavior that matters for the adapter

- **Knobs send absolute values and remember their own position.** After a preset change or a GUI edit, a knob's next value can jump away from the software's current value, so pickup (soft takeover) is needed. This applies to faders as well.
- **Transport arrives twice,** as MMC and as realtime Start/Stop. Listen to one source, or each press acts twice.
- **Some presets send MIDI clock continuously** (an earlier preset did, with no Start/Stop; preset 21 does not). The internal clock is the only timing authority (see ARCHITECTURE.md), so the adapter must drop incoming clock until external sync is implemented on purpose.
- **Pad velocity works, but sensitivity is a unit setting and can be high.** Full Level was off. With lowered sensitivity, 95 hits ranged 5–127 (median 48, 13% at 127). In preset 21, 57 of 100 hits were 127, so sensitivity appears to be stored per preset. A gentle velocity curve in software may still help in the 64–111 range.

## Writing presets from the computer

The MPD32's preset SysEx format is undocumented. Akai's Vyzex editor is the official way to edit presets, and no reverse-engineered format for this model turned up. Never send guessed SysEx to the unit, since it can overwrite presets. Until writing presets is worked out, edit them on the unit itself; the adapter's map should follow whichever preset is in use (currently 21).

Decoding the unit's own dumps looks feasible and is planned:

1. Back up every preset. Global mode has a SysEx TX option that sends a preset out over USB, and capturing it only listens.
2. Change one setting on the unit at a time, dump again and compare, to find each setting's byte position and encoding. Akai's message layout on sibling models (e.g. the MPK261 notes at github.com/nsmith-/mpk2) is a guide, but every byte must be confirmed against MPD32 dumps.
3. Find the byte that holds the preset slot number. On sibling models, sending a dump back writes to the slot it came from.
4. Test writes in order of risk: an unchanged backup to its own slot, then an edited dump to an unused slot. Watch for a checksum, and for a load command byte that differs from the dump's.

If this works, the Erroneus preset can be kept in the repo as a SysEx file.
