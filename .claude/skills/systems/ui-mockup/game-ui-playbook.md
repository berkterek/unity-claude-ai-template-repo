# Game UI Playbook

How a casual or puzzle game screen looks and behaves. `SKILL.md` makes a mockup portable to USS; this file makes it
look like a game. Numbers are for a 1080 x 1920 frame.

**Order of authority:** the user's decisions and the project's approved mockups → the GDD's UI look section → this
file. A decision the user made stays made, even when this file or a publisher's playbook says something else.

**Which rules fit the game:** a rule marked *(single-model games)* is for a game where the player works on one central
object (build, paint, take apart, sort onto it). In any other genre skip it, and take the play area's proportions from
the GDD or the reference game.

## 1. Before drawing

1. Read the GDD's UI look and art direction, and look at every approved mockup in `docs/ui/mockups/`.
2. If the project or the task names a reference game, open its screenshots. For each screen note what share of the
   width the play area takes, how tall the top row is, how large the texts are, and what is dark or lit. Take
   proportions and clarity from it, never its art.
3. Write the **piece recipe** in Notes, one line for each: face, rim, lip, text style, meaning of each colour. Every
   button, panel, pill, bar and icon on every screen follows it.

## 2. The piece recipe

A game button is a small toy, not a form field.

- **Face:** saturated colour, lighter at the top, a soft highlight in the upper part. **Rim:** light and thick
  (8 to 12 px). **Lip:** a darker band of the same hue at the bottom (10 to 16 px).
- **How it stays portable:** draw face, rim, lip and highlight as one inline SVG sprite (9-slice). Gradients inside a
  sprite are fine; CSS gradients and shadows are not.
- **Text on a colour or on the scene:** heavy rounded display font, light fill, thick outline in the dark tone of the
  face, hard offset shadow without blur. Text on a light plate: plain dark, no outline. Embed the project's font as a
  data URI; if there is none, use the heaviest rounded font on the machine and name the intended one in Notes.
- **Colour has one meaning in the whole game.** Default: green = go on or claim, purple = rewarded ad, red = lose or
  close, yellow = neutral or currency.
- **Every button that can be pressed is filled**, the second one too. Importance comes from size, colour and place.
- **Icons** (coin, gear, hand, close) are little objects with volume, a rim and a clean silhouette. The coin carries a
  motif of the game's theme in the coin's own gold tones, and nothing on it is cut off.

### Browser stand-ins and what the builder writes in USS

The left column draws the recipe in a browser, but USS does not have it. Each one used goes into Notes with its USS
counterpart and its values; a missing line is an unlisted deviation.

| In the mockup | In USS |
|---|---|
| `border-image: url(...)` for a 9-slice | No such property. `background-image` + `-unity-slice-left/right/top/bottom`, or the borders set in the sprite import. Write the four slice values in Notes |
| `-webkit-text-stroke` | `-unity-text-outline-width` + `-unity-text-outline-color`. The CSS stroke is centred on the letter edge, so with `paint-order` only its outer half is visible: write the visible width in Notes and compare it in Play mode |
| `paint-order: stroke fill` | No such property; drop it. Browser only |
| `text-shadow` | `text-shadow`, same offset, blur 0 |

## 3. Every screen

- **One focus.** Name the one thing the player looks at first; it is the largest or the only bright thing.
- **Calm background:** one plain mid-to-dark tone with at most a soft vignette, so the bright pieces carry the colour.
- **One family of sizes.** Pieces in one row share one height and one centre line. Text cap height is about half the
  height of the pill beside it. An icon may stand out of its pill by at most a quarter.
- **Centred means centred on the screen**, not between two neighbours of different width.
- **Nothing overlaps by accident:** text, play area, hand and buttons keep at least 24 px between them. A badge on a
  corner is deliberate; name it in Notes.
- **Few words.** A title has 1 to 3 words, a hint at most 8.
- **An optional part can go away.** Without an ad, a bar or a tier, the rest still looks complete: draw that state.

## 4. Screen by screen

Draw only the parts the game has. A speed button, goal picture, queue or tier named here is not a reason to add one.

### Game HUD
- The play area comes first; the HUD stays at the edges. *(single-model games)* The model fills **at least 70 % of the
  screen width**.
- **One top row**, 72 to 100 px tall: currency left, level text in the middle, settings right. Extra pieces such as a
  goal picture or a speed button sit in the upper corners of the play area, over the background, and take no row of
  their own.
- The visible piece may be smaller than its touch area: draw a 72 to 100 px piece inside a touch area of **at least
  144 px** (48dp). Touch areas do not overlap.
- Things the player taps are fully saturated; what cannot be tapped yet (such as rows behind in a queue) gets darker,
  not paler.
- A difficulty tier shows in the background colour and a band at level start, not in another HUD element.

### Tutorial
- The screen gets dark (black or navy at 65 to 80 %) and **exactly one target is lit**, cut to its own shape with a
  soft or rounded edge. Everything else is dark, including HUD buttons.
- A well-drawn hand shows the gesture. The fingertip touches the target's edge, the hand covers none of its middle.
  For a drag, the path runs beside or below the object, not across it.
- One short line in a small bubble or as outlined text, outside the target and outside the thing it talks about.
- One gesture per step. The player does the real action to go on: the step has only the lit target, the hand and the
  line.

### New booster or new obstacle
- Dark screen, the new thing lit, the hand on it, a small window with its picture, its name and one line of effect.

### Win
- **Dark, dramatic scene:** near-black tone of the game's colour, over the whole screen, with no sheet or card.
- From top to bottom: big outlined title (cap height at least 90 px), the hero with a glow, the reward (coin and "+N",
  both large), the buttons. The hero is what the player achieved: the finished model *(single-model games)*, else the
  character, the trophy or the stars.
- Celebration is drawn: confetti, light rays or glow, a happy mascot if the game has one. Mark them "C# tween" or VFX.
- Claim is large and green. A rewarded-ad button shows icon, coin and amount, not a sentence. If the project does not
  say which stands first, put the ad button above Claim.

### Lose
- Everything is dark except the currency. The title says what happened ("Out of Space!", "Out of Moves!").
- The revive button shows its price, and a small picture shows what the player gets. How close the player was stands
  near it, in the game's own measure ("72% built", "3 left").

### Settings and other popups
- A panel with a coloured header in the piece recipe, title centred in it, a red close button on the corner in the same
  recipe, rows with equal height and centred text.

## 5. Look check (before anybody sees it)

Render each main frame alone at full size, look at it, and fill this table in Notes. **Measure from the picture; write
the number or what you see.** A "no" is fixed and rendered again. A row about something the screen does not have gets
"n/a".

| Check | Result |
|---|---|
| Play area width in % of the screen (single-model HUD ≥ 70; else the GDD's or reference game's share) | |
| Heights of the pieces in the top row (equal), and of any corner button below it (same) | |
| Smallest touch area in px (144 or more) | |
| Smallest gap in px: title to hero, play area to the pieces below it, hand to target's middle (24 or more) | |
| The first thing the eye goes to, and is it the intended focus | |
| Tutorial: every lit thing, listed (exactly one) | |
| Every button filled, in the piece recipe | |
| Any overlap, cut-off or off-centre element | |
| Win: dark scene, glow or confetti, title cap height | |
| Every browser stand-in (section 2) listed in Notes with its USS counterpart | |
| Shrunk to 270 px wide: title, level and amounts still readable | |
| Beside the reference or an approved mockup: which looks more finished, and why | |

## 6. Showing it to the user

The full sheet with states and tokens is for the builder. The user gets a small page: only the frames to decide on, large
enough to read on one screen, one short caption each in the user's language, and one question. For a revision, show old
and new side by side.

## Common mistakes

| Mistake | Fix |
|---|---|
| Looks like a banking app: white cards, outlined second button, thin plain text | Section 2 on every piece |
| Large coin beside tiny level text | One family of sizes, section 3 |
| Two header rows, small play area | One row, corners over the play area |
| Lit strip across the screen in the tutorial | One target in its own shape |
| "Step 1 of 2", "Skip", explaining paragraphs | Hand, lit target, one line |
| Pastel pieces on a cream background | Calm mid-to-dark background, saturated pieces |
| `border-image` or text stroke handed over as if USS had it | Stand-in table in section 2, one line each in Notes |
| A removed element comes back because "the playbook says so" | The user's decision wins |
