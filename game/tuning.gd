extends RefCounted
## Every gameplay number in one place, so balancing the game is one file and never a hunt through code (D-104).
## Preload it as T: `const T = preload("res://game/tuning.gd")`, then T.SHIELD_RADIUS. Angles are radians.

const DEG := PI / 180.0

# ---------------------------------------------------------------- layout
const GROUND_H := 140.0  # the jungle strip at the bottom of the screen
const SOLDIER_H := 110.0
const SOLDIER_W := 64.0
const PIXEL := 8.0  # one NES "pixel" block
const SHIELD_CENTER_UP := 70.0  # shield centre sits this far above the ground top (the soldier's shoulders)

# ---------------------------------------------------------------- shield and aim
const SHIELD_RADIUS := 120.0
const SHIELD_HALF_ARC := 40.0 * DEG
const BLOCK_GRACE := 8.0 * DEG  # a little forgiveness at the shield's tips: near misses feel unfair on a phone
const AIM_CLAMP_PAD := 10.0 * DEG  # how far below the horizon the shield may dip
const AIM_SHARPNESS := 30.0  # higher = the shield follows the finger more tightly
const BODY_HIT_RADIUS := 40.0
const DEFLECT_SPEED_MULT := 1.3
const OFFSCREEN_MARGIN := 80.0

# ---------------------------------------------------------------- spawning
const SPAWN_EDGE_ANGLE := 15.0 * DEG  # never spawn flat along the ground: too hard to read
const ONBOARD_MISSILE_SPEED := 150.0
const ONBOARD_INTERVAL := 1.8
const ONBOARD_SIDE_MIN := 35.0 * DEG  # onboarding missiles come from alternating sides, this far off vertical,
const ONBOARD_SIDE_MAX := 60.0 * DEG  # so the very first lesson is "turn the shield", not "hold still"
const ONBOARD_DIST := 550.0
const ONBOARD_BLOCKS := 4  # wave 1 ends after this many blocks, not on a clock: nobody leaves it untaught
const ARRIVAL_REF_DIST := 1110.0  # threats from further away (wide screens, low angles) fly up to 40% faster,
                                  # so travel time stays roughly the same on every screen shape
const AIM_DEADZONE := 60.0  # a finger this close to the soldier gives a jumpy angle: ignore it
const KEY_TURN_SPEED := 7.0  # radians/s while an arrow or A/D is held: fast enough to cross to a late laser in time

# ---------------------------------------------------------------- the first four threats
const MISSILE_SPEED := 210.0
const ROCKET_START := 160.0
const ROCKET_ACCEL := 520.0
const ROCKET_MAX := 950.0
const TESLA_SPEED := 170.0
const TESLA_AMP := 55.0
const TESLA_FREQ := 2.2
const LASER_TELEGRAPH := 1.1
const LASER_TELEGRAPH_MIN := 0.6
const LASER_BEAM_TIME := 0.15
# Colliding radius per kind. Emitters (laser, burst) are 0: they never fly, only what they fire does.
const THREAT_R := {"missile": 10.0, "rocket": 13.0, "tesla": 12.0, "laser": 0.0,
	"grenade": 12.0, "burst": 0.0, "bullet": 6.0, "homing": 10.0, "crate": 14.0,
	"arrows": 0.0, "arrow": 7.0, "dog": 26.0, "cat": 0.0, "shuriken": 10.0,
	"cannon": 0.0, "ball": 18.0, "snowball": 11.0, "rockfall": 0.0, "rock": 16.0}  # "rock" = a big one

# ---------------------------------------------------------------- the later threats (D-114)
# Hostile speeds are wave-1 values: like the four above, they grow with the wave's speed multiplier.
# Grenade: lobbed from a side wall in a gravity arc, straight at him or short so it bounces once and hops in.
const GRENADE_VX := 250.0  # sideways speed of a lob; with the distance this sets how long it hangs in the air
const GRENADE_GRAVITY := 640.0  # px/s^2, times the speed multiplier squared: a faster wave plays the same arc, quicker
const GRENADE_T_MIN := 1.1  # seconds in the air, at least...
const GRENADE_T_MAX := 1.8  # ...and at most, so a wide screen never gets a floaty grenade
const GRENADE_UP_MIN := 120.0  # thrown from the side wall this far above the shield centre...
const GRENADE_UP_MAX := 600.0  # ...up to this far (higher = a faster drop at the end)
const GRENADE_SHORT_CHANCE := 0.5  # how often a lob lands short and has to bounce
const GRENADE_SHORT_MIN := 220.0  # a short lob lands this far from the soldier: outside the shield ring, so the hop
const GRENADE_SHORT_MAX := 300.0  # in is the part you block, and you get to see it bounce first
const GRENADE_BOUNCE_LOSS := 0.45  # the one bounce keeps about 55% of the speed
const GRENADE_HOP_T_MIN := 0.65  # the hop toward him lasts 0.65 to 1 s (picked to match the bounce speed best):
const GRENADE_HOP_T_MAX := 1.0  # never a flat zip along the ground you can't react to
const GRENADE_DEFLECT_MIN := 600.0  # a blocked grenade is flung at least this fast...
const GRENADE_OUT_GRAVITY := 0.3  # ...and falls slowly, so it sails away instead of dropping back on his head...
const GRENADE_OUT_FUSE := 0.6  # ...and blows up in the air this long after the block
# Machine-gun burst: a gunner at the screen edge glints, then fires a line of bullets that each block on their own.
const BURST_TELEGRAPH := 0.5  # the muzzle glint before the first shot
const BURST_SHOTS := 5
const BURST_GAP := 0.12  # seconds between shots
const BURST_FADE := 0.35  # the empty gunner fades out over this long
const BULLET_SPEED := 520.0
# Homing missile: sneaks round to the side the shield isn't covering, then commits to a straight line.
const HOMING_SPEED := 190.0
const HOMING_TURN := 1.6  # rad/s
const HOMING_SWING := 70.0 * DEG  # the most it flies off a straight line at him while going round the shield
const HOMING_GAIN := 4.0  # how hard it swings for each radian it still has to go round
const HOMING_MARGIN := 25.0 * DEG  # aims this far past the shield's edge (and its grace): it locks on clearly
                                   # outside the cover, never on the edge where block or hit is a coin toss.
                                   # (25 is the most that still fits when the shield points straight up: 48+25
                                   # puts the gap at 17 deg, just inside the 15 deg spawn band)
const HOMING_LOCK_DIST := 320.0  # inside this (from the shield centre) it commits: straight in, so it's fair.
                                 # 320 leaves 0.58 s from lock to the shield even at the speed cap
const HOMING_FADE := 50.0  # the swing eases off over this distance before the lock (short, so it gets round)...
const HOMING_LOCK_TURN := 6.0  # ...so on locking it whips round to face him at this rate (rad/s), then flies straight
const HOMING_EDGE_MIN := 40.0  # an unseen missile isn't fair: its push toward a side edge fades out from
const HOMING_EDGE_SOFT := 100.0  # MIN + SOFT px away to nothing at MIN px, so it runs down the edge instead

# ---------------------------------------------------------------- the animal wave (D-121)
# Animals are never hurt (D-122): a blocked dog bounces off and runs away, a cat vanishes in a puff of smoke. Only
# arrows and shurikens are ever blocked or deflected, and only they (and a dog's leap) can reach him.
# Arrow volley: an archer off-screen high on a side wall glints, then looses three arrows on one gravity arc.
const ARROW_TELEGRAPH := 0.5  # the bow glint at the screen edge before the first arrow
const ARROW_SHOTS := 3
const ARROW_GAP := 0.15  # seconds between arrows
const ARROW_FAN := 0.05  # each later arrow hangs this much longer in the air: the volley fans out a little but
                         # still crosses the shield ring within a few degrees, so one held shield blocks all three
const ARROW_VX := 300.0  # sideways speed of a volley; with the distance it sets the time in the air...
const ARROW_T_MIN := 1.0  # ...at least this long...
const ARROW_T_MAX := 1.4  # ...and at most this long (both divided by the speed multiplier)
const ARROW_GRAVITY := 600.0  # px/s^2, times the speed multiplier squared, like grenades: same arc, just quicker
const ARROW_UP_MIN := 300.0  # the archer sits at least this far above the shield centre: high on the wall
const ARROW_OUT_GRAVITY := 0.35  # a blocked arrow falls only gently while it spins away
const ARROW_SPIN := 14.0  # rad/s
const ARROW_STICK := 0.6  # a missed arrow stands in the grass this long...
const ARROW_FADE := 0.3  # ...then fades out over this long. Cosmetic: only crossing his body radius hurts
const ARROW_BOW_FADE := 0.35  # the empty bow fades out over this long
# Attack dog: runs in along the ground, stops just inside the edge to bark (WOOF! on screen too, for muted phones),
# runs on, crouches, then leaps so it meets the shield ring DOG_CROSS above the horizon. The bark stop and the
# crouch never get shorter with the waves: from its first pixel on screen to the ring is still ~1.1 s at the cap.
const DOG_SPEED := 220.0
const DOG_HALF_W := 44.0  # nose to middle (and middle to tail tip) of the dog sprite
const DOG_RUN_REF := 160.0  # its whole run (off-screen start to the leap) on a 720-wide screen; a longer run (wider
                            # screen) is run up to 40% faster, so the warning time stays about the same everywhere
const DOG_STOP := 0.35  # the bark stop, just inside the edge: fixed, not shortened by the speed multiplier
const DOG_UP := 24.0  # the dog's middle is this far above the ground (its feet are on the grass)
const DOG_LEAP_DIST := 260.0  # it leaps from this far out (from the soldier, sideways): outside HIT_CLEAR_RADIUS
const DOG_CROUCH := 0.2  # the crouch before the leap: the "here it comes". Fixed, like DOG_STOP
const DOG_GRAVITY := 1400.0  # px/s^2 in the leap, times the speed multiplier squared
const DOG_CROSS := 25.0 * DEG  # inside the keyboard's reach (SPAWN_EDGE_ANGLE = 15) on both sides, with room
const DOG_KNOCK_VX := 260.0  # blocked (or after a bite) it's knocked back in a hop this fast sideways...
const DOG_KNOCK_VY := 420.0  # ...and this fast up...
const DOG_FLEE_SPEED := 440.0  # ...lands, and scampers off the way it came at this speed
const DOG_BARK_SHOW := 0.45  # "WOOF!" and the bark lines by its mouth show this long
# Ninja cat: pops up in smoke at an edge, crouches (the warning), throws a shuriken, vanishes, does it once more.
const CAT_CROUCH := 0.45
const CAT_THROW_POSE := 0.12  # it holds the throw this long, then vanishes in a puff
const CAT_BLINK := 0.35  # gone this long between the two throws
const CAT_THROWS := 2
const CAT_HOP_MIN := 45.0 * DEG  # the second spot is this far round from the first (from the soldier)...
const CAT_HOP_MAX := 95.0 * DEG  # ...up to this far
const CAT_INSET := 52.0  # it sits this far inside the screen edge, fully in sight...
const CAT_TOP_PAD := 16.0  # ...and this much lower than the other emitters at the top, so its ears clear the HUD
const SHURIKEN_SPEED := 330.0
const SHURIKEN_SPIN := 12.0  # rad/s (drawing only)
const SHURIKEN_FAN := 10.0 * DEG  # each throw is 3 stars that cross the shield ring within this (in total), so one
                                  # held shield blocks the whole fan wherever the cat is and whatever the screen shape
const SHURIKEN_FAN_GAP := 26.0  # px apart sideways as they leave the paw (so they read as three, not one blob)...
const SHURIKEN_FAN_LAG := 22.0  # ...and the outer two start this far behind the middle one: a little V
const PUFF_TIME := 0.4  # a smoke puff's life

# ---------------------------------------------------------------- the heavy wave (waves 11-14)
# Cannon: a muzzle peeks out of a side wall, fuse fizzing, then BOOM: a big iron ball on a slow, high arc.
const CANNON_TELEGRAPH := 0.35  # the barrel shows with its fuse fizzing before the BOOM
const CANNON_UP_MIN := 160.0  # the muzzle sits this far above the shield centre at least...
const CANNON_UP_MAX := 460.0  # ...and at most, so even the top of the arc stays well below the HUD
const CANNON_FLIGHT := 2.0  # seconds from the BOOM to him (divided by the speed multiplier): slow...
const CANNON_GRAVITY := 700.0  # ...and high (times the speed multiplier squared): the arc rises ~200 px first
const CANNON_POINTS := 3  # a block is worth this much...
const CANNON_SHAKE := 0.4  # ...and shakes the screen this fraction of a hit's shake
const CANNON_DEFLECT := 0.8  # heavy: it thuds away slower than it came...
const CANNON_OUT_GRAVITY := 0.7  # ...and drops
const CANNON_FADE := 0.5  # the fired cannon fades out over this long
# Snowball: lobbed in pairs from the top and sides. A hit costs no HP but freezes the shield for a while.
const SNOW_SPEED := 260.0  # distance / this = time in the air...
const SNOW_T_MIN := 1.3  # ...but at least this long...
const SNOW_T_MAX := 2.2  # ...and at most this long (both divided by the speed multiplier)
const SNOW_GRAVITY := 400.0  # px/s^2, times the speed multiplier squared
const SNOW_PAIR_GAP := 14.0 * DEG  # the second snowball is thrown from this far round from the first...
const SNOW_PAIR_DELAY := 0.35  # ...this long after it, so they land one after the other
const SNOW_FREEZE := 1.5  # seconds the shield stays frozen after a snowball hits him (not while he's blinking)
const FROZEN_TURN := 4.75  # rad/s: the most a frozen shield turns, by finger or keys. Plenty for small corrections,
                           # but a big swing takes ~0.6 s instead of ~0.15 s
# Rockfall: three rocks drop from the top near the soldier, one after another, tumbling.
const ROCK_COUNT := 3
const ROCK_GAP := 0.25  # seconds between rocks
const ROCK_WARN := 0.3  # each rock trickles dust this long where it will break loose (below the HUD) before it falls
const ROCK_SPREAD := 200.0  # each starts up to this far either side of straight above him, drifting in
const ROCK_VY0 := 40.0  # px/s down as it breaks loose (times the speed multiplier)
const ROCK_GRAVITY := 450.0  # px/s^2, times the speed multiplier squared
const ROCK_SMALL_R := 11.0  # a small rock (THREAT_R["rock"] is a big one)
const ROCK_SMALL_CHANCE := 0.5  # after the first rock (always big, so every fall shows a crack), each is small this often
const ROCK_SPIN := 5.0  # rad/s at most, either way (drawing only)
const CHIP_SPEED := 320.0  # a cracked big rock's two harmless chips fly off this fast
# Fire arrows: the archer's volley, burning. From wave 14, about half the volleys are fire volleys (WEIGHTS).
const FIRE_ARROW_SPEED := 1.2  # 20% faster: the same arc, played quicker (like a higher wave)
const FIRE_ARROW_POINTS := 2

# ---------------------------------------------------------------- the supply crate (D-115): a friend, don't block it
const CRATE_FROM_WAVE := 3
const CRATE_EVERY_MIN := 25.0  # seconds between crates, counted only while he's hurt and no crate is falling
const CRATE_EVERY_MAX := 35.0
const CRATE_SPEED := 90.0  # never speeds up with the waves (only with the screen shape, like every threat's reach)
const CRATE_SPREAD := 12.0 * DEG  # drops from straight above, give or take this
const CRATE_SWAY := 22.0  # px each side under the parachute
const CRATE_SWAY_FREQ := 0.45  # Hz
const CRATE_SWAY_SETTLE := 300.0  # the sway dies away over this distance above the shield, so it lands on him
const CRATE_COVER_TRIM := 4.0 * DEG  # a crate only bursts on the shield's face (half arc minus this), never on the
                                     # grace at its tips: letting help through should be easy, not pixel-perfect

# ---------------------------------------------------------------- waves
const WAVE_LENGTH := 20.0
const WAVE_BREAK := 1.5
const SPAWN_BASE := 1.3
const SPAWN_DECAY := 0.88
const SPAWN_MIN := 0.40
const SPEED_STEP := 0.07
const SPEED_CAP := 1.7
const MAX_ALIVE_BASE := 2
const MAX_ALIVE_CAP := 12
const UNLOCK := {2: "rocket", 3: "laser", 4: "tesla", 5: "grenade", 6: "burst", 7: "homing",  # wave -> new threat
	8: "arrows", 9: "dog", 10: "cat", 11: "cannon", 12: "snow", 13: "rockfall", 14: "fire_arrows"}
const UNLOCK_TEXT := {"rocket": "ROCKETS!", "laser": "LASERS!", "tesla": "TESLA!",
	"grenade": "GRENADES!", "burst": "MACHINE GUN!", "homing": "HOMING!",
	"arrows": "ARROWS!", "dog": "ATTACK DOGS!", "cat": "NINJA CATS!",
	"cannon": "CANNON!", "snow": "SNOWBALLS!", "rockfall": "ROCKFALL!", "fire_arrows": "FIRE ARROWS!"}
const UNLOCK_COLOR := {"rocket": "rocket", "laser": "laser", "tesla": "tesla",  # the banner line's Config colour
	"grenade": "ground_top", "burst": "fire", "homing": "rocket",
	"arrows": "wood", "dog": "dog", "cat": "bandana",
	"cannon": "fire", "snow": "ice", "rockfall": "muted", "fire_arrows": "rocket"}
const INTRO_SPREAD := 25.0 * DEG  # D-116: a new kind's first one comes alone, within this of straight overhead
const INTRO_AFTER := 0.5  # once it's dealt with, the wave's normal mix starts this soon
const EMITTER_TOP_CLEAR := 130.0  # lasers and gunners never sit higher than this below the notch: the HUD lives there
# Spawn weights: the highest listed wave at or below the current wave is used. Each table sums to 100 from wave 5,
# and no kind is more than about a fifth of the mix once all of them are in (wave 10 on: the whole roster).
const WEIGHTS := {
	2: {"missile": 70, "rocket": 30},
	3: {"missile": 50, "rocket": 30, "laser": 20},
	4: {"missile": 40, "rocket": 25, "laser": 15, "tesla": 20},
	5: {"missile": 32, "rocket": 22, "laser": 14, "tesla": 16, "grenade": 16},
	6: {"missile": 26, "rocket": 18, "laser": 12, "tesla": 14, "grenade": 14, "burst": 16},
	7: {"missile": 22, "rocket": 16, "laser": 11, "tesla": 13, "grenade": 13, "burst": 12, "homing": 13},
	8: {"missile": 20, "rocket": 14, "laser": 10, "tesla": 12, "grenade": 12, "burst": 11, "homing": 11,
		"arrows": 10},
	9: {"missile": 18, "rocket": 13, "laser": 9, "tesla": 11, "grenade": 11, "burst": 10, "homing": 10,
		"arrows": 9, "dog": 9},
	10: {"missile": 16, "rocket": 12, "laser": 8, "tesla": 10, "grenade": 10, "burst": 9, "homing": 9,
		"arrows": 9, "dog": 9, "cat": 8},
	11: {"missile": 16, "rocket": 11, "laser": 8, "tesla": 9, "grenade": 9, "burst": 8, "homing": 8,
		"arrows": 8, "dog": 8, "cat": 7, "cannon": 8},
	12: {"missile": 15, "rocket": 10, "laser": 7, "tesla": 8, "grenade": 8, "burst": 7, "homing": 8,
		"arrows": 7, "dog": 7, "cat": 7, "cannon": 8, "snow": 8},
	13: {"missile": 14, "rocket": 9, "laser": 7, "tesla": 7, "grenade": 7, "burst": 7, "homing": 7,
		"arrows": 7, "dog": 7, "cat": 6, "cannon": 7, "snow": 7, "rockfall": 8},
	# From 14 the archer's share is split: about half the volleys are fire volleys
	14: {"missile": 13, "rocket": 9, "laser": 6, "tesla": 7, "grenade": 7, "burst": 6, "homing": 7,
		"arrows": 5, "fire_arrows": 5, "dog": 7, "cat": 6, "cannon": 7, "snow": 7, "rockfall": 8},
}

# ---------------------------------------------------------------- scoring and hits
const MAX_HP := 3
const STREAK_STEP := 5  # +1 bonus point for every 5 blocks in a row
const INVULN_TIME := 1.0
const CONTINUE_GRACE := 1.5
const HIT_CLEAR_RADIUS := 220.0  # a hit clears the threats right next to the soldier, so hits never chain
const SHAKE_PX := 10.0
const SHAKE_TIME := 0.25
