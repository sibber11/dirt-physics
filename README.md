# Dirt Blast

Destructible dirt sandbox. Godot 4.7 with Voxel Tools 1.7 (custom editor build), Jolt physics.

Mac: `tools/mac-app/macos_editor.app/Contents/MacOS/Godot --path game`

Fedora: download `godot.linuxbsd.editor.x86_64.zip` from
https://github.com/Zylann/godot_voxel/releases/tag/v1.7, unzip it, copy `game/` over
without `game/.godot`, run `<godot> --path game --import` once, then `<godot> --path game`.

Map: hills to dig in the middle, a river below the northern cliff and a side canal in the west.
Each has a shallow ford, and a ramp north of the river ford climbs to the plateau. The layout is in
`game/scripts/world_map.gd`; `dirt.gdshader` repeats the canal curves, so change both together.
The ground is diggable everywhere. Grass and shrubs go where it is dug or buried, and vehicles flatten shrubs. Trees fall when blasted, rammed
or dug out, and sink away after 20 s. Water slows vehicles but does not flow: a breached bank floods
only a strip beside the canal.

Tests, headless: `game/tests/run_all.sh /full/path/to/godot`

Frame times, opens a window for about 35 s: `<godot> --path game -s tests/bench.gd`

Clod limits: `[dirt]` in `game/project.godot`. Mac 2500, Linux 1000 (Linux is untested).
Measure a machine, headless: `<godot> --headless --path game -s tests/ramp.gd -- 2000`
Cost of one blast, headless: `<godot> --headless --path game -s tests/blast_cost.gd`

On foot: WASD walks, Shift runs, Space jumps, and walking into a wall of dirt climbs it. Blasts knock you down but never
hurt. B detonates the dynamite. V switches to a free camera and back. The body is in `player.gd`, its looks in `player_model.gd`.

Dozer: F gets in when you stand next to a vehicle, and out again. WASD drives, Q/E lowers or raises the blade, X flips it upright. Lowered digs,
level spreads, raised only pushes, but still breaks a bank it is driven into. The blade turns terrain into clods, so it needs free clods to dig.
Gears are 1 (slow, strong), 2 and 3 (fast, weak). Too much dirt for the gear bogs the engine down to a crawl;
it recovers when you back up, drop some dirt or use a lower gear.
Slabs and lumps crumble while they are pushed.

Breaking ground: anything heavy that hits the ground hard enough breaks it into loose clods: vehicles ramming a
bank or landing, falling trees, big chunks from a blast. Rolling, skidding and lying still break nothing.
`earth_breaker.gd` decides from the impact energy; `STRENGTH` sets how tough the ground is.

Rubble: lumps and slabs lie where they land for 2 to 5 seconds (`RUBBLE_TIME` in `clod_pool.gd`), less when few lumps are free.
Then they flatten in the shader while the ground under them rises as a low mound: dips fill first, and `REPOSE` in `soil.gd`
sets how steep each soil stands.

Sliding edges: walls left too steep by digging or blasting slide down over about a second (`landslides.gd`). `FIRM_SLOPE` in
`soil.gd` is the steepest wall firm soil holds, `REPOSE` the steepest for loose soil. Slopes the map came with never slide.

Dust: cut, blasted, landing and merging dirt raises dust and throws grit in the colour of its soil. Both are GPU particles
for looks only: they carry no dirt and touch nothing. So are the crumbs of blasts and broken slabs: only lumps and slabs are
real clods there, and they carry the crumbs' dirt. `dust.gd` has the amounts, `DUST` in `soil.gd` how dusty each soil is,
`soil_colors.gdshaderinc` the colours that ground, clods and dust share.

Sound: every sound is made in code when the game starts, by `sound_maker.gd`; there are no sound files. `sound.gd` plays them
where they happen: blasts, slabs hitting the ground and crumbling, and a loop per soil that gets louder the more dirt moves.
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
bed stay there: push dirt off a ledge with the dozer, or blast next to it. On flat ground, back up to a
pile and hold E to load from behind. Hold Q to tip the load out. `vehicle.gd` holds what all vehicles share.

Loader: the blue machine on tracks fills the truck on flat ground. Q lowers the bucket, and driving forward
fills it from the ground or from loose clods. Hold E to raise it all the way, drive up to the side of the
truck's bed until almost touching, and hold C to tip it out. Three buckets nearly fill the truck.
`crawler.gd` holds what it shares with the dozer.

Materials: dirt, wet dirt, sand and gravel. A pile of each lies south of the river, and ground close to the water is wet.
Gravel hardly gives way and packs firm. Wet dirt ruts and keeps slowing vehicles. Sand never packs firm and heaps flatter.
Chunks and loads keep their material; a mixed load counts as what most of it is. Each spot of ground holds one loose material,
with no layers under it. `soil.gd` has the numbers, `SOIL_PILES` in `world_map.gd` the places.

Roller: the green machine with two wide drums flattens ruts and packs loose dirt. Drive over it slowly, about four passes
for the firmest ground; the status line shows how firmly the ground under the drums is packed. Rolled ground holds even a full truck,
and digging makes it loose again. `roller.gd`.

Jeep: light and fast on soft springs. It leaves no marks on firm ground and only shallow ruts in loose dirt, but deep sand and
wet dirt slow it to a crawl. `jeep.gd`; `wheels.gd` turns and steers the wheels of the jeep and the truck.

Loads: ground breaks into small chunks that land in the bucket or bed, lie there for a moment and sink into the heap.
The heap slumps, runs over the walls when it is too high, and breaks into chunks again when tipped.
`dirt_heap.gd` does this for both vehicles.

Cost of digging, headless: `<godot> --headless --path game -s tests/dozer_cost.gd`

The slider at the top right changes the clod limit while playing (Esc frees the mouse). It survives R
but not a restart; the lasting default is in `game/project.godot`.
