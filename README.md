![noiz manifold](doc/banner.png)

# noiz manifold

v1.0 · a norns script by SPIKE the Percussionist · [manipulate.net](https://manipulate.net)

noiz manifold wraps three closed strings around Calabi–Yau worlds: the curled-up six-dimensional shapes string theory hides inside every point of space. Each string is eight tuned resonators. The world a string sits on decides how it rings: how many modes it has, how in tune they are, how long they ring, how bright it is and how much it drifts.

There are 128 worlds, laid out on a map by their two Hodge numbers, **h11** and **h21**. These count the ways a world can bend: h11 the ways it can change its size, h21 the ways it can change its shape. In noiz manifold, h11 gives a string its body and h21 its warp (more in [the worlds](#the-worlds)). Roam them from the screen, play them from a grid, or give each string a world of its own. Feed the strings your live input, a sample, dust or plucks, and run them through delay, folding, autopan and a shared reverb. Grid and arc are supported, and it follows MIDI clock.

**Prefer paper?** The whole manual is also a PDF: [doc/noiz_manifold_manual.pdf](doc/noiz_manifold_manual.pdf)

---

- [requirements](#requirements)
- [install](#install)
- [quick start](#quick-start)
- [the screen](#the-screen)
- [encoders and keys](#encoders-and-keys)
- [the worlds](#the-worlds)
- [the strings](#the-strings)
- [grid](#grid)
- [arc](#arc)
- [what makes them ring](#what-makes-them-ring)
- [LFOs](#lfos)
- [effects and the bulk](#effects-and-the-bulk)
- [live / strings and sample / strings](#live--strings-and-sample--strings)
- [params](#params)
- [saving](#saving)
- [MIDI](#midi)
- [credits](#credits)

---

## requirements

- norns (or norns shield)
- optional: a varibright 128 grid (in portrait)
- optional: an arc (4 rings)
- optional: something plugged into the norns input, to play the strings with
- optional: MIDI clock

## install

From maiden, type:

```
;install https://github.com/SPIKE-the-Percussionist/noiz_manifold
```

Or copy the whole `noiz_manifold` folder into `dust/code/` on the norns. From a Mac: in Finder pick **Go > Connect to Server**, enter `smb://norns.local`, user `we`, password `sleep`, and drag the folder into `dust/code`.

noiz manifold has its own SuperCollider engine, so after installing (and after every update) run **SYSTEM > RESTART** once before you load it. Until you do, norns can't find the engine: on a first install the script fails to load (norns may say *load audio failed* and freeze; if it does, switch the norns off and on again, which counts as the restart), and after an update the screen says *engine out of date*.

Load it from **SELECT**. It opens with the NoiZ Temple logo, which derezzes into the strings after a couple of seconds. Any key, encoder, grid press or arc turn derezzes it straight away. The strings are already listening underneath.

## quick start

1. Plug something into the input and play. The strings ring with whatever goes in.
2. **K2** plucks the strings one at a time. **K1 + K2** plucks all three.
3. **E1** turns to the MAP page. **E2** and **E3** roam the map: every step lands on a new world and the strings change shape.
4. **K3** on the MAP page flips to the world's mirror twin. Body and warp trade places.
5. Back on the STRINGS page, **E2** tangles the strings (more or less warp) and **E3** sets how long they ring.

## the screen

![the STRINGS page](doc/strings.png)

**STRINGS page.** The three strings, one closed loop each, shaped by its world. They breathe with their own sound, flash when plucked, and dim as you turn a string's level down. Top left is the world's name. When the strings are on different worlds, each string's world is written above it (a `~` in front means a mirror world). **FROZEN** shows while the strings are frozen: press **K3** on the STRINGS page to freeze them, and again to let them go. Along the bottom: **tangle** and **ring**, and between them the arc and drift icons (see below).

![the MAP page](doc/map.png)

**MAP page.** The shield of worlds. Every dot is a world. Up is height (h11 + h21, the bigger the world, the higher), left and right is the Euler number (more warp on the left, more body on the right). The cross is your cursor. Each box is a string's world, numbered by string. Top left is the world in focus, or **worlds apart** when the strings are spread out. Top right shows the **target**: what roaming, home, mirror and grid taps move (**ALL**, or **string 1**, **2** or **3**). Along the bottom: the Hodge numbers h11 (left) and h21 (right) of the world in focus, with the arc and drift icons between them.

## encoders and keys

| control | STRINGS page | MAP page |
|---|---|---|
| E1 | page | page |
| E2 | tangle | roam left / right |
| E3 | ring | roam up / down |
| K2 | pluck the next string | home (the quintic) |
| K1 + K2 | pluck all three | target: ALL / 1 / 2 / 3 |
| K3 | freeze | mirror |
| K1 + K3 | next arc page | next arc page |
| hold K3 | drift on / off | drift on / off |

**Freeze** makes the strings ring almost forever. Press K3 again to let them go. K3 acts when you let go of it, so a K1 + K3 that catches K3 first still turns the arc page and never freezes. Hold K3 for a little over half a second and it turns **drift** on or off instead.

**Mirror** flips each targeted string to its own world's mirror twin. With the target on ALL and the strings apart, each one flips to its own twin.

## the worlds

A Calabi–Yau world has two Hodge numbers. **h11** counts the ways the shape can change its size, and **h21** the ways it can change its shape. Every world (almost) has a mirror twin with the two numbers swapped, which string theory says gives the same physics. noiz manifold uses them like this:

- **h11 = BODY.** More resonant modes, closer to harmonic, longer ring, brighter.
- **h21 = WARP.** Fewer modes, out of tune, drifting pitch, wider stereo.
- **h11 + h21 = HEIGHT.** How busy the dust is.

So the mirror twin of a world is the same world with body and warp trading places. The quintic (1, 101) is a slippery two-mode warp. Its mirror (101, 1) is a six-mode bell.

**128 worlds.** The first 27 are famous ones: the quintic, the sextic, octic and dectic, wp18, complete intersections, the bicubic, Tian–Yau and its quotient, the giant (11, 491) at the edge of the known shield, all with their mirror twins, plus the Schoen manifold (19, 19), its own mirror. The other 101 are Fermat hypersurfaces in weighted projective space, named by their degree (d84a, d84b…), with their mirror twins.

**Self-mirror worlds.** Twelve worlds sit on the centre line with h11 = h21: d966, d1806, d714, d156b, d462, d210, d120b, d60c, d84a, d420b, schoen and d60a. They are their own mirror, so they light no twin on the grid and K3 leaves them where they are.

## the strings

Three strings, each with:

- **its own world.** A string carries its whole world: modes, ring, brightness, warp, stereo spread and dust. Put them on one world, or spread them out (see the grid's hold-and-tap chord and the MAP target).
- **an interval** from the root note. Default 0, +7 and +12 (root, fifth, octave).
- **a level.** Default 1, 0.8 and 0.6.
- **an effect** (see [effects and the bulk](#effects-and-the-bulk)).

All of these live in **PARAMS > strings** and **PARAMS > effects**. **PARAMS > world (all strings)** puts all three on one world at once.

## grid

![grid layout](doc/grid.png)

noiz manifold uses a varibright 128 grid in portrait: 8 across and 16 down, with the USB at the top right. If yours comes up the wrong way round, set **PARAMS > grid** to *portrait flipped* or *landscape*.

Every key is a world, 128 keys for 128 worlds, laid out like the map:

- **Rows are height.** The smallest worlds are on the row nearest you, the giants on the far edge.
- **Columns are the Euler number.** More warp to the left, more body to the right. A world's mirror twin always sits mirrored across its own row.
- Unlit worlds glow dim, a little brighter the more body they have.
- Each string's world is lit bright and breathes with that string's own sound. The mirror twin of the world in focus glows at half brightness.

**Tap a world** and the target goes there: all three strings, or just the targeted one (set on the MAP page with K1 + K2).

**Tap a lit world** to pluck the strings that are on it.

**Hold a world and tap more** to make a chord of worlds, in the order you press them. The held key is string 1, the next tap is string 2, the next string 3. With only two keys, string 3 stays on the held world. Let go of the held key to finish.

## arc

![arc rings](doc/arc.png)

The arc has four pages. **K1 + K3** steps through them. While an arc is plugged in, four small icons along the bottom of the screen show the pages, with the one you're on lit: **worlds** (a world), **voice** (a wave), **levels** (three faders) and **space** (a room). Rings 1 to 3 are always one per string, ring 4 is something shared.

- **worlds.** Rings 1 to 3 walk each string through the worlds, from the smallest to the giants. A bright dot shows where the string is, a faint dot its mirror twin (often right next to it: twins have the same height). Ring 4: **tangle**, filled out from the top. Its tip shimmers faster as the warp rises.
- **voice.** Rings 1 to 3 set each string's interval, ±24 semitones. Unison and the octaves are marked bright, the fifth above each octave dim. Ring 4: **ring** time.
- **levels.** Rings 1 to 3 set each string's level. Ring 4: the **live / strings** balance, or **sample / strings** (see **ring 4, page 3**).
- **space.** Rings 1 to 3 set how much of each string's effect you hear. Ring 4: **the bulk**.

On every page, the string rings breathe with each string's sound.

In **PARAMS > arc**:

- **arc.** *portrait* (default), *landscape* or *portrait flipped*. Turns the ring displays so up is up the way you hold it.
- **arc speed.** *slow*, *medium* or *fast* (the default).
- **ring 4, page 1** and **ring 4, page 2.** What ring 4 does on the worlds and voice pages: *tangle*, *ring*, *glide* or *root*. While drift is on, *glide* sets the **drift glide**.
- **ring 4, page 3.** What ring 4 does on the levels page: *live/strings* (default) or *sample/strings*.

## drift

Drift moves the strings from world to world on their own, sliding from one to the next over the **drift glide**. Hold **K3** to turn it on or off (on either page), or use **PARAMS > drift**. While it's on, four small staggered squares sit at the bottom of the screen, one of them lit and hopping from square to square at random.

- **drift path.**
  - *chosen* (default): round and round the worlds you chose. A world counts as chosen once a string has stayed on it for a second, so roaming past worlds on the MAP page or the arc doesn't add them. Tap a few worlds on the grid (or land on them any way you like), then hold K3. On the grid, the chosen worlds glow a little while drift is on. With fewer than two chosen, the strings stay put.
  - *wander*: each step goes to a neighbouring world on the shield, as the worlds sit on the grid, so the strings slowly roam.
- **drift strings.** *each its own* (default): the strings move one at a time and each finds its own way. *all together*: all three move to the same world at once.
- **drift timing.** *clock* (default): a step every **drift every (bars)** of the norns clock (any count from 1 to 16 bars, odd ones too, default 2). With *each its own*, the strings take turns, one per step. *free*: each string holds its world for about **drift hold (free)** seconds, longer on the giants and shorter on the small worlds.
- **drift glide.** How long each move takes, 0 to 20 seconds (default 4). This replaces **glide** while drift is on.
- **chosen worlds (max).** How many of your latest chosen worlds the path remembers, 2 to 8 (default 4). The oldest drops off when you choose a new one.

## what makes them ring

The strings don't make a sound of their own: they ring with whatever goes in. Everything below excites all three strings, straight into the resonators.

- **live input.** Whatever is plugged into the norns. You'll hear its rhythm and shape come through the strings, like a vocoder made of tuned bands. Strings tuned higher pick up more of it.
- **sample.** Load any wav, aif or flac in **PARAMS > exciters**. It loops, with its own level and speed. To hear it dry as well, use **sample / strings** (below).
- **plucks.** K2, tapping a lit world on the grid, or **auto pluck**, which plucks the strings in turn every so many beats of the norns clock.
- **dust.** Little bursts of noise. Turn up **dust noise** to hear them, then pick a **dust timing**:
  - *world*: the world sets the rate, taller worlds busier. Scale it with **dust rate (world)**.
  - *free*: you set the rate with **dust rate (free)**, in hits per second.
  - *clock*: hits land on the norns clock every **dust every (beats)**, with a **dust chance** per string each step. A bit of chaos, but still in time.
  - **dust depth**: 0 makes every hit the same size, 1 makes them random.

## LFOs

Four LFOs, each on its own page in **PARAMS > LFOs** (LFO 1 to LFO 4). They're all off until you turn one on.

- **on/off.**
- **target.** What it moves: *pitch*, *brightness*, *ring*, *tangle*, *level*, *effect* (the string's effect amount), *the bulk*, *live/strings*, *dust rate* or *sample/strings*.
- **shape.** *sine*, *triangle*, *saw up*, *saw down*, *square*, *S&H* (a new random value each cycle) or *smooth random* (glides from one random value to the next).
- **depth.** How far it swings. For level, effect, the bulk, live/strings and sample/strings, depth 1 swings half the full range either way of your setting (so from a setting of 0.5 it sweeps the whole range). For pitch, all the way up is an octave either way, and S&H on pitch lands on semitones.
- **offset.** Pushes the whole swing up or down.
- **sync.** *clock*: the rate follows the norns clock, from 1/4 beat to 16 bars. *free*: the rate is in Hz, from 0.01 to 10.
- **rate.** How fast. Only the one that fits the sync setting shows.
- **strings.** *all together*, *each its own* (the strings a third of a cycle apart, each with its own random values), or just *string 1*, *2* or *3*. The bulk, live/strings and sample/strings are shared, so these follow the LFO as a whole.

Two LFOs on the same target add up.

**Seeing them.** On the arc, an LFO shows as a **ghost**: a lit dot swinging around the value you set, while the track and the bright tip stay where you put them. Ghosts show for pitch (voice page), level (levels page), effect (space page), and on ring 4 for tangle, ring, the bulk, live/strings and sample/strings. On the STRINGS page, a tangle LFO speeds the loops' shimmer up and down, and level and brightness LFOs dim and brighten them. The numbers along the bottom always show your settings.

## effects and the bulk

Each string has one effect, picked in **PARAMS > effects**: *delay*, *fold* or *autopan* (string 1 starts on delay, string 2 on fold, string 3 on autopan). Each string's **amount** starts at 0, so nothing changes until you turn it up. Switching effects crossfades, no clicks.

- **delay.** Ping-pong. **delay time (beats)** follows the norns clock (1/4, 1/3, 1/2, 3/4 or 1 beat). **delay feedback** is shared. The amount adds the echoes on top of the string.
- **fold.** A wavefolder. **fold drive** is shared. The amount blends from clean to folded.
- **autopan.** Swings the string across the stereo field, once every **autopan cycle (beats)**. The amount is how far it swings.

**The bulk** is one reverb all three strings share: from a small room to a huge wash. **bulk damping** darkens its tail. In string theory the bulk is the bigger space the curled-up dimensions live in.

## live / strings and sample / strings

**PARAMS > output > live / strings** blends your dry input into the output. *strings* (the default) is the strings only, *live* is only your dry input, and it's an equal-power blend in between. It's also ring 4 on the arc's levels page.

**PARAMS > output > sample / strings** does the same for the sample: *strings* (the default) is the strings only, *sample* is only the dry sample, playing as loaded at its sample speed. The two work side by side, each trading the strings for its own source. To put it on ring 4 of the arc's levels page, set **PARAMS > arc > ring 4, page 3** to *sample/strings*.

The norns' own input monitor (in LEVELS) would play your input dry no matter what, so noiz manifold mutes it while it runs and gives LEVELS its setting back when you leave. To keep it, set **norns monitor** to *as in LEVELS*.

## params

Besides everything above:

- **root note.** Default A2.
- **tangle.** Adds or takes away warp on all strings (also E2 on the STRINGS page).
- **ring.** How long the strings ring (also E3 on the STRINGS page).
- **glide.** How long a string takes to slide to a new world. Slow it right down and a world change becomes a long morph.
- **auto pluck (beats).** Off, or every 1/4 to 4 beats.
- **screen sleep.** norns dims the screen after 15 minutes without a key or encoder touch. *grid/arc wake* (default) counts grid and arc playing too. *never sleep* keeps it on while the script runs. *norns default* leaves it to the norns.
- **drive** and **level.** On the master, before a limiter.

## saving

Everything saves with norns PSETs (**PARAMS > PSET**), including each string's world and the drift settings. The chosen worlds aren't saved: choose them again after loading.

## MIDI

**Clock.** Go to **PARAMS > CLOCK** and set **source** to **midi**, and make sure the incoming device has clock enabled in **SYSTEM > DEVICES > MIDI**. Auto pluck, clocked dust, the LFOs on clock rate, the delay time and the autopan cycle all follow the tempo. Your gear's START and STOP start and stop the auto pluck.

## credits

noiz manifold by SPIKE the Percussionist · the NoiZ Temple · [manipulate.net](https://manipulate.net)

Hodge numbers: the classic manifolds from the published literature. The 101 Fermat hypersurfaces were computed with Vafa's orbifold formula, checked against the known values for the quintic, sextic, octic, dectic and wp18. Made with norns by monome.
