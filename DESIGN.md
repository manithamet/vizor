# Vizor design rules

What every Vizor screen should follow. Rules marked **HIG** come from Apple's
Human Interface Guidelines; the rest are Vizor's own. If code and this file
disagree, the file wins for new work. Change the file first if a rule is wrong.

## Principles

1. **Stay out of the way.** Vizor is as small as it can be until someone clearly
   asks for more. Lingering on a small control never expands it.
2. **Part of the hardware.** The notch is solid black. No glass, no frosting, no
   outlines, and no shadow around it.
3. **The music brings the colour.** Colour comes from the album (or the colour
   picked in Settings), never from Spotify's brand. Spotify green appears only
   in the Connect Spotify windows.
4. **Movement means something.** Things move because the music plays or because
   someone did something.
5. **Looks are choices.** A new look also gets a setting where that makes sense,
   with the new design as the default.

## Closed notch

- Content sits snug against the camera housing, with no wide empty gaps. (HIG)
  The notch is only as wide as the song needs.
- Both sides read as one piece: same text size, same colour, balanced weight. (HIG)
- Margins are even on both sides, and inner corners follow the outer curve:
  inner radius = outer radius − margin. (HIG)
- Text is medium weight or heavier. (HIG)
- When the notch opens, things keep their relative places. (HIG)
- One small illustration (such as the disco ball) is the limit. It may be
  skeuomorphic, but must read at 20 pt.

## Type

System font only. Use these sizes and nothing in between:

| Role | Size | Weight |
|---|---|---|
| Current lyric line | 18 | Bold |
| Player title | 15 | Semibold |
| Text in the player: artist, rows, messages | 13 | Regular; Semibold when selected, or for a button |
| Closed notch, and the artist under a 13 pt title | 11 | Semibold title, Medium artist |
| Times and small notes | 10 | Medium, monospaced digits |

- The notch, title and lyrics sizes can be changed in Settings; these are the
  defaults, and related text and row heights scale with them.
- Emphasise with weight, colour or scale. Two neighbouring sizes 1–2 pt apart
  look like a mistake.
- Windows use text styles (`.body`, `.caption`, `.title2`), never point sizes.

## Colour on black

| Role | Value |
|---|---|
| Primary: text, main controls | White |
| Secondary: supporting text, inactive icons | White 60% |
| Disabled | White 35% |
| Tracks and discs | White 15% |
| Hover disc | White 12% (20% on the play button's disc) |
| On, playing, played | Album or chosen colour |

- Readable text needs a contrast of at least 4.5:1: white 50% or brighter. Large
  bold text (18 pt, or 14 pt bold) needs 3:1: white 35% or brighter.
- Any colour used on black, picked or from a cover, is lightened until it reaches
  4.5:1. Every shade of white is brighter with Increase Contrast on.
- Coloured text in windows uses `Color.goodNews` and `Color.warning`, which have a
  light and a dark version.
- VoiceOver gets the words of anything drawn as a picture (the scrolling text), and
  can open, use and close the player without the pointer.
- Colour is never the only sign that something is on. Pair it with a filled
  symbol, a dot or a label. (HIG)

- The closed notch's text takes the album colour. In the player the title is white
  and the artist secondary, so colour is left for progress and whatever is on.

## Space and shape

- Tight and light: use the smallest gap that still separates things. Gaps are 4,
  8, 12, 16, 20 or 24 pt (2 between a title and its artist). Related things sit closer than unrelated ones.
- One side margin per screen; text, art and icons all line up with it. Align the
  visible glyph, not its hit area.
- Clickable areas are at least 28 × 28 pt.
- Empty and error states shrink to fit. They never hold open a blank panel.
- Rounded rectangles use continuous corners.

## Symbols

- SF Symbols, Semibold. 12 pt in the top strip, 14 for secondary controls, 18 for
  main ones. Pick symbols that are still clear at 12 pt.
- Outline when off, filled when on.

## Motion

- Springs. Opening may bounce slightly; closing never does.
- Under half a second, except celebrations such as the heart.
- Glows are soft, follow the thing that glows, and show no box or hard edge.
- With Reduce Motion on, fade instead of moving, and nothing loops.
- When saving battery only scrolling text moves. The player opens and closes with a plain fade run by Core Animation.
- Idle animation stays cheap: Core Animation or a low frame rate (30 frames a second
  for scrolling text, 10 for the ball), and none while paused.

## Settings and windows

- Real macOS controls in a grouped form. No custom imitations.
- One toolbar tab per topic, and each fits without scrolling where possible.
- Two or three short choices: segmented control. Four or more: pop-up menu.
- Explanations go in the section footer, not in a row of their own, and take one
  or two short sentences.
- Hide or disable settings that can't have any effect right now.
- Sentence case and British spelling. Say what a thing does, not how it works.

## Checking a design

1. Run `./render.sh` (or `./render.sh open` for one group) and look at the PNGs in
   `.build/renders`. They are the app's real views with made-up songs.
2. Check them against this file, including long titles, missing artwork, paused
   and empty states.
3. Get the pictures approved before installing the change, unless asked to go ahead.

The pictures can't show motion or hover. Windows are drawn as if in the
background, so switches and default buttons look grey. The dashed outline is the
camera housing. Penpot is for rough ideas and illustration, not final layouts.
