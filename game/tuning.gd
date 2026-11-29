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
	"grenade": 12.0, "burst": 0.0, "bullet": 6.0, "homing": 10.0, "crate": 14.0}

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
const UNLOCK := {2: "rocket", 3: "laser", 4: "tesla", 5: "grenade", 6: "burst", 7: "homing"}  # wave -> new threat
const UNLOCK_TEXT := {"rocket": "ROCKETS!", "laser": "LASERS!", "tesla": "TESLA!",
	"grenade": "GRENADES!", "burst": "MACHINE GUN!", "homing": "HOMING!"}
const UNLOCK_COLOR := {"rocket": "rocket", "laser": "laser", "tesla": "tesla",  # the banner line's Config colour
	"grenade": "ground_top", "burst": "fire", "homing": "rocket"}
const INTRO_SPREAD := 25.0 * DEG  # D-116: a new kind's first one comes alone, within this of straight overhead
const INTRO_AFTER := 0.5  # once it's dealt with, the wave's normal mix starts this soon
const EMITTER_TOP_CLEAR := 130.0  # lasers and gunners never sit higher than this below the notch: the HUD lives there
# Spawn weights: the highest listed wave at or below the current wave is used. Each table sums to 100 from wave 5,
# and no kind is more than about a fifth of the mix once all of them are in.
const WEIGHTS := {
	2: {"missile": 70, "rocket": 30},
	3: {"missile": 50, "rocket": 30, "laser": 20},
	4: {"missile": 40, "rocket": 25, "laser": 15, "tesla": 20},
	5: {"missile": 32, "rocket": 22, "laser": 14, "tesla": 16, "grenade": 16},
	6: {"missile": 26, "rocket": 18, "laser": 12, "tesla": 14, "grenade": 14, "burst": 16},
	7: {"missile": 22, "rocket": 16, "laser": 11, "tesla": 13, "grenade": 13, "burst": 12, "homing": 13},
}

# ---------------------------------------------------------------- scoring and hits
const MAX_HP := 3
const STREAK_STEP := 5  # +1 bonus point for every 5 blocks in a row
const INVULN_TIME := 1.0
const CONTINUE_GRACE := 1.5
const HIT_CLEAR_RADIUS := 220.0  # a hit clears the threats right next to the soldier, so hits never chain
const SHAKE_PX := 10.0
const SHAKE_TIME := 0.25
