# GG Shinobi (Japan) - frame pacing / interpolation notes

ROM: "GG Shinobi, The (Japan).gg", 256 KB, md5 21d2e4e7c508e6abbb12bb96c7aac868
Mapper: standard Sega ($FFFD/$FFFE/$FFFF). IM1. Interrupt vector $0038 -> $110D.. (see below)

## Interrupt / VBlank
- $0038: push af; in a,($BF); or a; jp p,$D109 (line IRQ hook in RAM); else jp $0226 (VBlank handler)
- $0226 handler: increments $D110 (VBlank counter) every VBlank.
  - $D10E != 0 (main thread sitting in $04F7)  -> path (a) at $02EE: scroll regs ($D112 -> VDP r8/r9), SAT upload
  - $D10E == 0 and $D1AC != 0                  -> path (b) at $0272: SAT upload from $D980 (Y) / $D900 (X,tile),
                                                  flicker rotation offset $D1A9 += $D1AA (mod $36)
  - SAT uploads use computed `ret` jumps into unrolled outi/outd chains ($0679-$06B6, $0617-$0661 ...)
- $04F7: wait-for-VBlank (sets $D10E=$FF, spins until handler clears it)

## Main loop
- $107B: loop top. Saves $D110 -> $D111, increments $D203 (tick counter), calls $0C9B/$0951 (input),
  dispatches on game state $D200 via table at $10B4 (bit7 set -> $0E57 object update).
- Gameplay state $04 handler $186D:
    call $0E57        ; object update / sprite emit (about 0.8 of a frame of CPU)
    $1870: spin until $D110 != $D111   ; wait VBlank #1
    $1879: call $04F7                  ; wait VBlank #2   <- together these make 30 ticks/s
    $187C-$1895: copy sprite buffers ($7ED8/$7E28/$7EEC/$7E94 ldi chains), then $D1AC=$FF
    $18A6: jp $107B
- Measured: 99 ticks / 200 frames in gameplay. With both waits removed the loop free-runs at only ~1.2 ticks/frame,
  so true 60 Hz logic is not achievable (and would double game speed anyway).

## Sprite pipeline (as far as traced)
- Emitter at $0CE4-$0D0B: culls and writes Y to a table via (bc) and X,tile via (de'): objects -> $D880 (Y) / $D800 (X,tile)
- End-of-tick copy produces the shadow SAT: Y at $D980 (64 bytes), X/tile at $D900 (128 bytes)
- Both VBlanks of a tick upload a full SAT; slot order is rotated between uploads (flicker), so SAT-level
  interpolation by slot index does not work.  Match by tile id + proximity, or interpolate before rotation.

## Tools used
Genesis Plus GX libretro core, headless frontend with scripted input, VDP write trace and Z80 write watch.

## Update: what is and is not interpolated (v2)
- Sprites: matched between ticks by tile + slot (+-8 slot window, remembered offset). Clouds shift slot every tick as a new
  column is emitted; spinning projectiles change tile every tick (153->154->155) so a relaxed pass allows any tile within 16 px.
- Scroll register: halfway value on the second VBlank, true value restored after the first VBlank of the next tick.
- NOT interpolated: the parallax wall. It is drawn by rewriting tile patterns (VRAM $2F00-$307F) through the VRAM queue at
  $C700 (count $D1A7): entries are {bank, vram|$4000, src, len}; sources are precomputed pixel-shift variants in bank $0D
  (pointer steps $100 per px, or $20 cycling for some entries), processed only in the second VBlank. Showing an in-between
  wall would need a second queue pass per tick (about twice the VBlank VRAM traffic) and half-pixel variants that do not exist,
  so the wall stays at 30 Hz and shows a +-1 px shimmer against the smoothly scrolled layers while scrolling.

## Update v3 (fixes after testing in more stages)
- RAM: v2 stored its variables at $DE0C-$DED7 and a 192-byte save area at $DE10; the game uses $DD04-$DE12 (and more in other
  stages), so v2 corrupted level/object data (cut trees and item boxes, drifting scroll, attract-mode desync). v3 uses only
  $DFF0-$DFFB (above the initial SP) plus the stack.
- Sprite matching limits are now |dx|<24, |dy|<12 (relaxed pass: 12/12) so repeated tiles in different rows (the water log) are not confused.
- Vertical scroll is interpolated modulo 224 (the VDP's vertical wrap), not 256.
- Restore of the true scroll after the first VBlank is skipped if the scroll jumped (scene change).
- Verified: per-tick hash of the game's object RAM is identical to the original over a 30000-frame attract run (8 scenes),
  9000 frames of random play in the Valley stage and 6000 frames in the Port stage; tick counters are identical too.
- Save states made while an older hook version was running contain return addresses into old hook code: do not reuse them.

## Update v4 (rain level, helicopter scene)
- Port-level rain: the game installs an end-of-VBlank hook ($D106 -> $1CF1) running a 5-phase cycle ($D2A4). Phase 0 writes
  VDP reg 2 = $FD (rain name table), reg 9 = $38 and an accumulating reg 8 for one frame; the next phase restores reg 2 = $FF and
  the scroll from $D112. v3 rewrote the scroll right after phase 0 and showed garbage from the rain table. v4 skips its restore on
  phase 0 and leaves other unknown $D106 hooks alone (no interpolation).
- Helicopter scene: the big clouds are background tiles. Every tick the game rewrites about 94 name-table bytes to move each cloud
  by one tile column (8 px), so they step 8 px per tick; the small clouds and the helicopter are sprites and are interpolated.
  Rendered cloud centroids are identical in v2, v3 and v4. Smoothing them would need half-tile-shifted cloud graphics or per-line scroll.
- Test method: a per-tick hash of the game's object RAM (d200-d7ff) taken when the loop counter is written, compared with a build
  whose hook is disabled, in 5 scenes (attract demo, Valley, Port, rain level, helicopter) - all identical.

## Update v5 (bottom stripe, helicopter clouds, new ROM bank)
- The IPS now extends the ROM to 512 KB. The hook moved to bank 16 (slot 2, mapped by a 17-byte stub in the bank-1 gap, which the
  VBlank handler restores correctly because it saves/restores slots from the $DFFE mirror). Needs a mapper that decodes bank 16.
- Bottom stripe (name row 18, tiles $180-$183 at VRAM $3000): the game rolls a 32 px periodic pattern by 8 px per tick using four
  128-byte ROM windows (bank $0D, $8C92 + $20*k, k = -tick & 3). The halfway window is the next window nibble-shifted by 4 px:
  mid[i] = (w[i] << 4) | (w[(i+32) mod 128] >> 4). The four halfway windows are precomputed in bank 16 ($9000) and the game's own
  queue entry is retargeted to them for the second VBlank; the true window is uploaded by the main thread right after the first
  VBlank (12 scanlines, still inside VBlank). A tick tag guards against uploading stale data after a scene change.
- Helicopter clouds: each cloud is a 1-2 row block [blank, tiles...] rewritten from a RAM shadow ($C000+) every tick, always one
  cell to the right (8 px). Only 10 free VRAM tiles exist, so combined tiles do not fit; instead the sky band (display lines 0-127
  only holds clouds) is scrolled by -4 px on the halfway frame with a line interrupt (VDP reg0 bit 4, reg10 = 127, hook at $D109 ->
  LINE). The interrupt is enabled only while the queue contains cloud blocks (first source byte $A0) and vertical scroll is 0, and it
  disables itself if the game leaves gameplay (state != 4).
- Not done: the upper parallax wall (tiles $178-$17F, name rows 8-9). It follows the world scroll by 1-2 px per tick and still shows
  a +-1 px shimmer against the interpolated scroll; fixing it would need a second 256-byte upload per tick after the first VBlank.
- Test tooling note: an earlier version of my per-tick hash covered $C200-$C7FF instead of the object area; it was corrected to
  $D200-$D7FF + name-table shadow $C000-$C6FF and all builds were re-validated (demo, Valley, Port, rain, helicopter, stage 1).

## Update v6 (freeze in the helicopter fight)
- Symptom: random hard freeze while moving left/right in the helicopter scene, music stuck on one note.
- Cause: the line-interrupt routine LINE lived in the bank-1 gap ($7ACE, slot 1).  The main thread maps other banks into slot 1
  ($FFFE; bank 3 at the freeze) while it works, and the line interrupt (line 127, every frame while clouds are on screen) can arrive
  then: the CPU jumped to $7ACE in the wrong bank, executed data with interrupts disabled and never came back (iff1=0, pc wandering
  in $7A2x-$7A9x, $D10E=0, hook pointer $D10A/B = $7ACE).  Before the hard freeze the same thing silently corrupted game state
  ($D761 differs from a healthy run already ~1000 frames earlier).  Only code that runs asynchronously must not depend on a bank.
- Fix: the routine is stored in bank 16 (LINEIMG) and copied to RAM $DAB0-$DAD8 by LCOPY each time the interrupt is armed (once per
  tick while clouds are shown, so it also repairs itself).  LINE now equals $DAB0; the stub in bank 1 only keeps H4S and UPL1,
  which are called by the main thread (slot 1 is bank 1 there).  Same code size elsewhere: CLINS `ld hl,LINE` became `call LCOPY`.
- RAM choice: $DAB0 was never written in a cold-boot run of the original ROM (attract + play, 60000 frames) and no absolute reference
  to any address within +-24 bytes exists in the ROM (static scan of ld/st/call/jp operands).  Not proven for every stage.
- Test (Genesis Plus GX core, headless, savestate before the scene, random left/right/jump/attack input): v5 froze in 35 of 40 runs
  within 2400 frames; v6 froze in 0 of 260 runs of 3500-4000 frames.  The RAM copy was intact in every armed frame (222k frames).
- Savestates: made with v5 they still load with v6 (no code moved), but one taken while the line interrupt was armed holds hook
  pointer $7ACE and can crash; take new ones.
