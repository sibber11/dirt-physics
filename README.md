# Dirt Blast

Destructible dirt sandbox. Official Godot 4.7.2, Jolt physics, dirt simulated on the GPU.

Download Godot for Mac or Linux from https://godotengine.org/download/archive/4.7.2-stable/ and unzip it. Clone this
repository, or `git pull` to update it, run `<godot> --headless --path game --import` once, then `<godot> --path game`.
The dirt needs a graphics card with working Vulkan on Linux, or Metal on a Mac.

On this Mac: `tools/godot-official/Godot.app/Contents/MacOS/Godot --path game`

Map: hills to dig in the middle, a river below the northern cliff and a side canal in the west.
Each has a shallow ford, and a ramp north of the river ford climbs to the plateau. The layout is in
`game/scripts/world_map.gd`; `dirt.gdshader` repeats the canal curves, so change both together.
The ground is diggable everywhere. Grass and shrubs go where it is dug or buried, and vehicles flatten shrubs. Trees fall when blasted, rammed
or dug out, and sink away after 20 s. Water slows vehicles but does not flow: a breached bank floods
only a strip beside the canal.

Tests: `game/tests/run_all.sh /full/path/to/godot`. Dirt needs the GPU, so its scenarios run one by one in a minimized window;
the rest run headless.

Time per tick, opens a window: `<godot> --path game --fixed-fps 60 --disable-vsync -s tests/cost.gd`
Frame times, opens a window for about 35 s: `<godot> --path game -s tests/bench.gd`

Dirt: the ground is a grid of 384 x 384 columns, each firm below and loose on top. Digging and blasting turn it into clods, which
the GPU moves (`clod_step.glsl`, `ground_step.glsl`; `gpu_dirt.gd` runs them). Clods that come to rest melt back into loose ground.
`dirt_terrain.gd` keeps the copy that vehicles and the player stand on. A column has one height, so there are no caves or overhangs.
Machines dig at most 1 unit below the original ground; only blasts go deeper.

Clod limits: `[dirt]` in `game/project.godot`, `clod_limit` in all and `awake_limit` moving at once. Mac 100,000 and 40,000,
Linux 30,000 and 10,000 (Linux is untested).

On foot: WASD walks, Shift runs, Space jumps, and walking into a wall of dirt climbs it. Blasts knock you down but never
hurt. B detonates the dynamite. V switches to a free camera and back. The body is in `player.gd`, its looks in `player_model.gd`.

Dozer: F gets in when you stand next to a vehicle, and out again. WASD drives, Q/E lowers or raises the blade, X flips it upright. Lowered digs,
level spreads, raised only pushes, but still breaks a bank it is driven into.
Gears are 1 (slow, strong), 2 and 3 (fast, weak). Too much dirt for the gear bogs the engine down to a crawl;
it recovers when you back up, drop some dirt or use a lower gear.

Breaking ground: anything heavy that hits the ground hard enough breaks it into loose clods: vehicles ramming a
bank or landing, and falling trees. Rolling, skidding and lying still break nothing.
`earth_breaker.gd` decides from the impact energy; `STRENGTH` sets how tough the ground is.

Blasts: a blast breaks the ground into an uneven bowl and leaves part of the dirt in it, as clods and loose ground. Nothing is
thrown out except crumbs for looks. `BOWL` and `RUBBLE` in `dirt_terrain.gd` set its shape and how much dirt stays.

Sliding edges: walls left too steep by digging or blasting slide down (`ground_step.glsl`). `FIRM_SLOPE` in `soil.gd`
is the steepest wall firm soil holds, `REPOSE` the steepest for loose soil. Slopes the map came with never slide.

Dust: cut, blasted, sliding and landing dirt raises dust and throws grit in the colour of its soil. The GPU reports where dirt
moves (`GpuDirt.shifted`), and dust and sound follow it. Dust, grit and the crumbs of blasts are for looks only: they carry no
dirt and touch nothing. `dust.gd` has the amounts, `DUST` in `soil.gd` how dusty each soil is,
`soil_colors.gdshaderinc` the colours that ground, clods and dust share.

Sound: every sound is made in code when the game starts, by `sound_maker.gd`; there are no sound files. `sound.gd` plays them
where they happen: blasts, splashes, and a loop per soil that gets louder the more dirt moves.
`default_bus_layout.tres` holds a limiter, so many blasts at once do not distort.

Engines: `engine_sound.gd` plays the machine being driven. The pitch follows the rpm in `vehicle_engine.gd`, a load makes it
louder and rougher, and every track pad that passes under the dozer or loader clanks. `tone` and `fuel` set each machine's voice.

World: `world_sound.gd` plays footsteps (one per stride, by soil), falling trees, splashes, crashes and a faint wind that grows
with the height of the camera. `earth_breaker.gd` reports hard hits as `bumped`; `BUMP_SPEED` there is how hard counts as a crash.

Loose ground: dirt that was dug, blasted or dumped stays loose where it lands. Tracks and wheels press ruts into it,
push it aside and pack it, so ruts get deeper for a few passes and then hold. A full truck sinks deeper than an empty
one. Untouched ground is firm. A loose bed and two heaps lie ready near the parked machines (`LOOSE_BED` and
`LOOSE_HEAPS` in `world_map.gd`). `loose_ground.gd` keeps the depth and compactness of every spot.

Dump truck: WASD drives and steers like a car. Clods that fall into the
bed stay there: push dirt off a ledge with the dozer. On flat ground, back up to a
pile and hold E to load from behind. Hold Q to tip the load out. `vehicle.gd` holds what all vehicles share.

Loader: the blue machine on tracks fills the truck on flat ground. Q lowers the bucket, and driving forward
fills it from the ground or from loose clods. Hold E to raise it all the way, drive up to the side of the
truck's bed until almost touching, and hold C to tip it out. Four or five buckets fill the truck.
`crawler.gd` holds what it shares with the dozer.

Materials: dirt, wet dirt, sand and gravel. A pile of each lies south of the river, and ground close to the water is wet.
Gravel hardly gives way and packs firm. Wet dirt ruts and keeps slowing vehicles. Sand never packs firm and heaps flatter.
Clods and loads keep their material; a mixed load counts as what most of it is. Each spot of ground holds one loose material,
with no layers under it. `soil.gd` has the numbers, `SOIL_PILES` in `world_map.gd` the places.

Roller: the green machine with two wide drums flattens ruts and packs loose dirt. Drive over it slowly, about four passes
for the firmest ground; the status line shows how firmly the ground under the drums is packed. Rolled ground holds even a full truck,
and digging makes it loose again. `roller.gd`.

Jeep: light and fast on soft springs. It leaves no marks on firm ground and only shallow ruts in loose dirt, but deep sand and
wet dirt slow it to a crawl. `jeep.gd`; `wheels.gd` turns and steers the wheels of the jeep and the truck.

Loads: the bucket and the bed hold real clods, about 2 and 8 units of dirt. Unseen walls keep a load from spilling while driving.
X flips a vehicle upright but does not move its load: that stays where it was.

The slider at the top right changes the clod limit while playing (Esc frees the mouse). It survives R
but not a restart; the lasting default is in `game/project.godot`.
