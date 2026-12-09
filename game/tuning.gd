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
const AIM_CLAMP_PAD := 10.0 * DEG  # how far below the horizon aim_at() (tests) may dip; the pointer stays at or above flat
const AIM_SHARPNESS := 90.0  # higher = the shield follows the finger or mouse more tightly (30 felt laggy with a mouse on the web: ~0.1 s to catch up; 90 is ~0.01 s)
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
const AIM_LIFT := 100.0  # a pointer straight below his shoulders aims as if it were this high above them, so the
                         # shield never flips there (D-131). The lift shrinks to nothing AIM_REACH to either side
const AIM_REACH := 100.0  # on, beside or below him, a pointer this far to his side lays the shield flat (D-131):
                          # about 1 cm on a phone. With AIM_LIFT = AIM_REACH, halfway is 45 deg and the spawn band
                          # (15 deg) is 80% of the way. Smaller = less finger travel but twitchier (steepest
                          # (LIFT^2 + REACH^2) / (LIFT * REACH^2) rad/px: 1.15 deg/px now). Try 80 or 120 after a
                          # phone playtest; keep LIFT about equal to REACH (the flow test checks the spawn band at
                          # 80%) and both <= SHIELD_RADIUS (so a pointer on the shield's ring stays exact)
const HOVER_AIMED := 30.0 * DEG  # a hovering mouse that turns the shield this far off straight up counts as having
                                 # aimed (the onboarding hand can fade), not one just resting where it came in
const HINT_BELOW_FEET := 40.0  # the onboarding hand's slide: this far down into the grass under his feet
const KEY_TURN_SPEED := 7.0  # radians/s while an arrow or A/D is held: fast enough to cross to a late laser in time

# ---------------------------------------------------------------- the first four threats
const MISSILE_SPEED := 210.0
const ROCKET_START := 160.0
const ROCKET_ACCEL := 520.0
const ROCKET_MAX := 950.0
const TESLA_SPEED := 170.0
const TESLA_AMP := 55.0
const TESLA_FREQ := 2.2
const TESLA_FADE := 260.0  # its zig-zag fades to nothing over the last this-many px to the shield (D-128), so it
                           # crosses the ring where it was aimed: always inside the shield's (and the keys') reach
const LASER_TELEGRAPH := 1.1
const LASER_TELEGRAPH_MIN := 0.6
const LASER_BEAM_TIME := 0.15
# Colliding radius per kind. Emitters (laser, burst) are 0: they never fly, only what they fire does.
const THREAT_R := {"missile": 10.0, "rocket": 13.0, "tesla": 12.0, "laser": 0.0,
	"grenade": 12.0, "burst": 0.0, "bullet": 6.0, "homing": 10.0, "crate": 14.0,
	"arrows": 0.0, "arrow": 7.0, "dog": 26.0, "cat": 0.0, "shuriken": 10.0,
	"cannon": 0.0, "ball": 18.0, "snowball": 11.0, "rockfall": 0.0, "rock": 16.0,  # "rock" = a big one
	"plane": 12.0, "boomerang": 14.0, "bowl": 20.0, "monkey": 0.0, "coconut": 12.0, "balloon": 13.0, "swarm": 0.0,
	"bee": 8.0, "cloud": 0.0, "pie": 15.0}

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
const HOMING_JOIN := 40.0 * DEG  # spacing (D-128): coming in about when other things land, it comes in within
                                 # this of all of them (as near as it can), so one shield position covers them all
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

# ---------------------------------------------------------------- round A (D-124): eight more kinds, waves 15-22
# Paper plane: slow, wobbling on a gentle sine, then one late swerve. It flies round the soldier in polar terms (its
# distance shrinks steadily while its angle wobbles and swerves), so the swerve changes where it meets the ring.
const PLANE_SPEED := 150.0
const PLANE_WOBBLE := 4.0 * DEG  # the gentle sine: this far either side, seen from the soldier...
const PLANE_WOBBLE_HZ := 0.8  # ...this often
const PLANE_SWERVE := 25.0 * DEG  # the late swerve...
const PLANE_SWERVE_AT := 0.6  # ...starts this long before it would reach the ring...
const PLANE_SWERVE_TIME := 0.3  # ...and takes this long
# Boomerang: thrown in from a side wall, swinging round toward overhead. Blocked, it spins back out and comes in again
# once from the other wall; blocked again, it's gone.
const BOOM_SPEED := 230.0  # px/s in toward him
const BOOM_CURVE := 35.0 * DEG  # how far it swings round on the way in
const BOOM_UP_MIN := 120.0  # it's thrown from at least this far above the shield centre
const BOOM_BACK_SPEED := 800.0  # blocked: it zips back out this fast...
const BOOM_RETURN := 1.0  # ...and comes in from the other wall this long after (once it's out of sight)
const BOOM_SPIN := 14.0  # rad/s (drawing only)
# Bowling ball: rolls in along the ground like the dog, stops just inside the edge rumbling (the warning), rolls on,
# then hops so it meets the ring BOWL_CROSS above the horizon. The stop never shortens with the waves.
const BOWL_SPEED := 240.0
const BOWL_RUN_REF := 160.0  # its run on a 720-wide screen (wider screens run it faster, like the dog)
const BOWL_STOP := 0.5  # rumbling just inside the edge: with the roll in, ~0.8 s of warning
const BOWL_HOP_DIST := 250.0  # it hops from this far out
const BOWL_GRAVITY := 1400.0  # in the hop, times the speed multiplier squared
const BOWL_CROSS := 25.0 * DEG  # inside the keys' reach on both sides, like the dog
const BOWL_POINTS := 2
const BOWL_KNOCK_VX := 240.0  # blocked (or after hitting him) it thuds back in a hop...
const BOWL_KNOCK_VY := 360.0
const BOWL_AWAY_SPEED := 380.0  # ...lands and rolls away the way it came
# Coconut monkey: pops up in a palm tuft at a side wall, lobs two coconuts, ducks away.
const MONKEY_POP := 0.5  # popping up (the warning)...
const MONKEY_GAP := 0.4  # ...then two coconuts this far apart...
const MONKEY_DUCK := 0.4  # ...then it ducks back down
const MONKEY_UP_MIN := 260.0  # its tuft is at least this far above the shield centre
const MONKEY_INSET := 40.0  # its middle is this far inside the wall: in sight
const MONKEY_SCALE := 1.4  # drawn this much bigger than its 8-px blocks, so it reads on a small phone
const MONKEY_REACH := 80.0  # its raised coconut reaches this far above its middle...
const MONKEY_TOP_PAD := 80.0  # ...so its middle sits this much below the HUD line: all of it clear of the HUD
const COCONUT_VX := 280.0  # like an arrow volley: sideways speed sets the time in the air...
const COCONUT_T_MIN := 1.0
const COCONUT_T_MAX := 1.4
const COCONUT_GRAVITY := 640.0
const COCONUT_FAN := 0.05  # ...and the second hangs this much longer: they cross the ring within a few degrees
# Water balloon: lobbed. Blocked it bursts into harmless droplets; unblocked it hits (and splashes him).
const BALLOON_SPEED := 250.0  # distance / this = time in the air (capped like a snowball's)
const BALLOON_T_MIN := 1.2
const BALLOON_T_MAX := 2.0
const BALLOON_GRAVITY := 420.0
const DROP_SPEED := 260.0
# Bee swarm: six bees flying as one, turning once halfway. Each bee blocked buzzes off (1 point); if any reach him,
# the swarm costs 1 HP in all and the rest buzz off.
const BEE_COUNT := 6
const BEE_SPEED := 130.0
const BEE_TURN := 30.0 * DEG  # halfway in the swarm turns, so it arrives from this far round from where it set off
const BEE_BUZZ := 380.0  # a bee buzzing off
# Lightning cloud: drifts in high above him, flashes (the warning, with a faint dashed preview of the bolt), strikes.
const CLOUD_SPREAD := 30.0 * DEG  # it strikes from at most this far off straight overhead
const CLOUD_TOP_PAD := 30.0  # its middle sits this far below the HUD line (its top puffs stay clear of the HUD)
const CLOUD_HALF_W := 58.0  # and it stops at least this far inside the side edges: all of it in sight
const CLOUD_REACH := 31.0  # its top puffs (and their outline) reach this far above its middle
const CLOUD_DRIFT := 220.0  # px/s drifting in from a side
const CLOUD_TELEGRAPH := 0.9  # fixed, like the gunner's glint
const CLOUD_POINTS := 2
const BOLT_TIME := 0.2  # the bolt shows this long...
const CLOUD_FADE := 0.5  # ...then the cloud fades over this long
# Custard pie: lobbed from the side walls. Unblocked it costs no HP, but the cream covers part of the screen and the
# streak is broken (not while he's blinking after a hit, like snow); blocked, it splats on the shield.
const PIE_SPEED := 260.0
const PIE_T_MIN := 1.2
const PIE_T_MAX := 1.9
const PIE_GRAVITY := 520.0
const PIE_UP_MIN := 120.0  # thrown from at least this far above the shield centre
const PIE_SPLAT := 2.0  # the cream on the screen fades away over this long
const PIE_SPLAT_ALPHA := 0.65  # at most this opaque: you can still make out what's behind it
const PIE_SPLAT_Y_MIN := 0.20  # its middle lands 20-32% of the way down the screen...
const PIE_SPLAT_Y_MAX := 0.32
const PIE_SPLAT_CLEAR := 300.0  # ...and its bottom always at least this far above the top of the shield ring
const PIE_CREAM := 0.5  # cream shows on the shield this long after a block

# ---------------------------------------------------------------- boss fights (D-125): game/boss.gd
# After every BOSS_EVERY-th wave (between it and the next, so unlock waves don't move) a boss comes in at the top:
# odd fights a helicopter (missiles, machine-gun bursts), even fights a giant robot crab (claw rockets, eye lasers).
const BOSS_EVERY := 5
const BOSS_TIME := 45.0  # not beaten in this long, it leaves: no bonus, no penalty
const BOSS_ENTER := 1.6  # flying in, no attacks yet (the "BOSS!" banner shows meanwhile)
const BOSS_Y := 90.0  # it hovers this far below the HUD line...
const BOSS_SWAY := 0.25  # ...swaying side to side this fraction of the screen width...
const BOSS_SWAY_HZ := 0.1  # ...this often
const BOSS_FIGHT_TIME := 16.0  # a fight lasts about this long if every shot is blocked: its HP is set from how much
const BOSS_LEAD := 5.5  # damage its attacks can do per second, minus this lead before the first deflect can get back
const BOSS_HP_MIN := 3
# Damage a deflected shot does to the boss, so no attack is worth far more than another: a 5-bullet burst does 1
# together, a rocket 2, a laser reflected straight back 3
const BOSS_DAMAGE := {"missile": 1.0, "homing": 1.0, "tesla": 1.0, "bullet": 0.2, "rocket": 2.0, "grenade": 2.0}
const BOSS_LASER_DAMAGE := 3.0
# Some of its shots go out to a side first and come in from 50-70 deg off overhead, alternating left and right, so
# holding the shield straight up can't win a fight: it has to move
const BOSS_SIDE_MIN := 50.0 * DEG
const BOSS_SIDE_MAX := 70.0 * DEG
const BOSS_WAY_DIST := 400.0  # the turning point is this far from the shield centre (kept on screen)
const BOSS_WAY_TURN := 45.0  # it starts curving in this far before the turning point (late and tight, so it really
const BOSS_CURVE_RATE := 10.0  # comes in from out there) at this many rad/s, then flies straight at him
const BOSS_FINAL_MIN := 0.5  # a side rocket's last stretch, from the turn to the ring, takes at least this long
const BOSS_GAP_FIRST := 2.6  # seconds between its attacks in the first fight (missiles only: a gentle start)...
const BOSS_GAP_STEP := 0.4  # ...this much less each fight after...
const BOSS_GAP_MIN := 1.0  # ...down to this
const BOSS_TWIN_FROM := 3  # from the third fight it fires from both guns at once (and the helicopter adds bursts)
const BOSS_HIT_R := 70.0  # a deflected shot this close to its middle hits it
const BOSS_HOME_TURN := 4.5  # rad/s: in a fight, deflected shots bend toward it this fast (forgiving)
const BOSS_BONUS := 50  # points for beating it, times the fight number
const BOSS_BOOM := 1.4  # the cartoon explosion: bolts and smoke, never fire on the soldier
const BOSS_LEAVE := 1.5  # flying (or scuttling) away when time's up

# ---------------------------------------------------------------- power-ups (D-126): game/powerups.gd
# Parachute drops in the supply crate's slot: a crate while he's hurt, otherwise (from POWERUP_FROM_WAVE) a power-up.
# Let one through to collect it; blocked, it bursts like a crate. The first of each kind teaches by passing through.
const POWERUP_FROM_WAVE := 6
const POWERUP_EVERY_MIN := 35.0  # seconds between drops while he's not hurt...
const POWERUP_EVERY_MAX := 50.0
const GOLD_TIME := 8.0  # golden shield: covers GOLD_ARC times as wide for this long
const GOLD_ARC := 1.6
const SLOW_TIME := 5.0  # slow motion: every threat and spawn runs at SLOW_SCALE for this long (he doesn't)
const SLOW_SCALE := 0.5
const POWER_WARN := 1.0  # the last second of either, it flickers, so it never ends by surprise

# ---------------------------------------------------------------- arrival spacing (D-128)
# Nothing lands at the same moment as something else out of one shield's reach. Every threat's ring arrival (time and
# angle, a window for bursts, volleys and pairs) is predicted; a new threat from the mix that would land within
# ARRIVAL_GAP of another, more than SAFE_SPAN away round the ring, is sent from another angle (or, failing that, held
# a moment, then sent where one shield covers both); an emitter about to fire (gunner, archer, cannon, monkey, laser,
# cloud, boss guns) waits a moment, its warning dimmed, giving way to shots on their way and to emitters that have
# waited longer; a ninja cat hops to a clear spot instead. Friendly drops don't count.
const ARRIVAL_GAP := 0.7  # seconds: time to block one and turn for the next (a slow bolt 0.7 s behind is ~170 px out)
const SAFE_SPAN := 80.0 * DEG  # under the shield's 96 deg cover (40 each side plus 8 grace): room for a little aim error
const SPACING_TRIES := 8  # angles tried for a new threat from the mix before holding it
const SPAWN_HOLD_MAX := 1.0  # the longest a new threat is held before it's sent where one shield covers both
const HOLD_MAX := 1.5  # the longest an emitter's warning is stretched (long enough to let a homing missile land)
const MOVED_TELEGRAPH := 0.45  # an edge laser or gunner held REAIM_AFTER moves within reach: its fresh warning there
                               # (a laser's never under LASER_TELEGRAPH_MIN)
const REAIM_AFTER := 0.5  # held this long with no gap: an edge laser or gunner moves, a ninja cat hops (never stalls)
const HOLD_LEAD := 0.4  # an emitter decides in the last this-many seconds of its warning: fire, or hold (dimmed, its
                        # warning kept at this much) until clear; once clear, the last of its warning plays out, so
                        # the last flash (a laser's solid line: its last 0.2 s) always means "fires now"
# The ramp goes on (D-129): the gap shrinks to ARRIVAL_GAP_LATE over waves GAP_SHRINK_FROM..GAP_SHRINK_TO, then on at
# that rate down to ARRIVAL_GAP_FLOOR (from wave 36). It never reaches 0 (no "kill screen"): speed and density end
# the longest runs
const ARRIVAL_GAP_LATE := 0.45
const GAP_SHRINK_FROM := 18
const GAP_SHRINK_TO := 28
const ARRIVAL_GAP_FLOOR := 0.25
const SPAWN_RETRY := 0.1  # a threat from the mix held for spacing is tried again this often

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
const DROP_LATER := 8.0  # crates and power-ups: this many seconds longer between drops for each wave after...
const DROP_LATER_FROM := 8  # ...this one (D-129)...
const DROP_LATER_MAX := 40.0  # ...but never more than this much longer
const WAVE_LENGTH := 20.0
const WAVE_LENGTH_LATE := 15.0  # from wave LATE_FROM on, waves are shorter (D-124): the roster is big, keep it moving
const LATE_FROM := 15
const WAVE_BREAK := 1.5
const SPAWN_BASE := 1.3
const SPAWN_DECAY := 0.85
const SPAWN_MIN := 0.22
const SPEED_STEP := 0.08
const SPEED_CAP := 2.3
const SPEED_STEP_LATE := 0.03  # then still a little faster each wave after SPEED_LATE_FROM...
const SPEED_LATE_FROM := 18
const SPEED_CAP_LATE := 2.8  # ...up to this (about wave 35)
const MAX_ALIVE_BASE := 2
const MAX_ALIVE_CAP := 14
const DENSE_FROM := 20  # the ramp goes on (D-129): from this wave the spawn floor shrinks and the live cap grows...
const DENSE_TO := 35  # ...reaching these by this wave
const SPAWN_MIN_LATE := 0.13
const MAX_ALIVE_LATE := 22
const UNLOCK := {2: "rocket", 3: "laser", 4: "tesla", 5: "grenade", 6: "burst", 7: "homing",  # wave -> new threat
	8: "arrows", 9: "dog", 10: "cat", 11: "cannon", 12: "snow", 13: "rockfall", 14: "fire_arrows",
	15: "plane", 16: "boomerang", 17: "bowl", 18: "monkey", 19: "balloon", 20: "swarm", 21: "cloud", 22: "pie"}
const UNLOCK_TEXT := {"rocket": "ROCKETS!", "laser": "LASERS!", "tesla": "TESLA!",
	"grenade": "GRENADES!", "burst": "MACHINE GUN!", "homing": "HOMING!",
	"arrows": "ARROWS!", "dog": "ATTACK DOGS!", "cat": "NINJA CATS!",
	"cannon": "CANNON!", "snow": "SNOWBALLS!", "rockfall": "ROCKFALL!", "fire_arrows": "FIRE ARROWS!",
	"plane": "PAPER PLANES!", "boomerang": "BOOMERANG!", "bowl": "BOWLING!", "monkey": "COCONUTS!",
	"balloon": "WATER BALLOONS!", "swarm": "BEES!", "cloud": "LIGHTNING!", "pie": "PIES!"}
const UNLOCK_COLOR := {"rocket": "rocket", "laser": "laser", "tesla": "tesla",  # the banner line's Config colour
	"grenade": "ground_top", "burst": "fire", "homing": "rocket",
	"arrows": "wood", "dog": "dog", "cat": "bandana",
	"cannon": "fire", "snow": "ice", "rockfall": "muted", "fire_arrows": "rocket",
	"plane": "text", "boomerang": "wood", "bowl": "bowl_edge", "monkey": "monkey", "balloon": "balloon",
	"swarm": "soldier", "cloud": "bolt", "pie": "cream"}
const INTRO_SPREAD := 25.0 * DEG  # D-116: a new kind's first one comes alone, within this of straight overhead
const INTRO_AFTER := 0.5  # once it's dealt with, the wave's normal mix starts this soon
const INTRO_PAUSE_MAX := 3.0  # the wave's clock waits for that solo entrance this long at most (no lull, no long wave)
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
	# Round A (D-124): each new kind starts at 9 and settles into an even share; nothing above 9 from wave 15
	15: {"missile": 8, "rocket": 7, "laser": 7, "tesla": 7, "grenade": 7, "burst": 7, "homing": 6, "arrows": 6,
		"fire_arrows": 6, "dog": 6, "cat": 6, "cannon": 6, "snow": 6, "rockfall": 6, "plane": 9},
	16: {"missile": 8, "rocket": 6, "laser": 6, "tesla": 6, "grenade": 6, "burst": 6, "homing": 6, "arrows": 6,
		"fire_arrows": 6, "dog": 6, "cat": 6, "cannon": 6, "snow": 6, "rockfall": 6, "plane": 5, "boomerang": 9},
	17: {"missile": 8, "rocket": 6, "laser": 6, "tesla": 6, "grenade": 6, "burst": 6, "homing": 6, "arrows": 6,
		"fire_arrows": 6, "dog": 5, "cat": 5, "cannon": 5, "snow": 5, "rockfall": 5, "plane": 5, "boomerang": 5,
		"bowl": 9},
	18: {"missile": 8, "rocket": 6, "laser": 6, "tesla": 6, "grenade": 5, "burst": 5, "homing": 5, "arrows": 5,
		"fire_arrows": 5, "dog": 5, "cat": 5, "cannon": 5, "snow": 5, "rockfall": 5, "plane": 5, "boomerang": 5,
		"bowl": 5, "monkey": 9},
	19: {"missile": 8, "rocket": 5, "laser": 5, "tesla": 5, "grenade": 5, "burst": 5, "homing": 5, "arrows": 5,
		"fire_arrows": 5, "dog": 5, "cat": 5, "cannon": 5, "snow": 5, "rockfall": 5, "plane": 5, "boomerang": 5,
		"bowl": 4, "monkey": 4, "balloon": 9},
	20: {"missile": 8, "rocket": 5, "laser": 5, "tesla": 5, "grenade": 5, "burst": 5, "homing": 5, "arrows": 5,
		"fire_arrows": 5, "dog": 5, "cat": 5, "cannon": 5, "snow": 4, "rockfall": 4, "plane": 4, "boomerang": 4,
		"bowl": 4, "monkey": 4, "balloon": 4, "swarm": 9},
	21: {"missile": 8, "rocket": 5, "laser": 5, "tesla": 5, "grenade": 5, "burst": 5, "homing": 5, "arrows": 5,
		"fire_arrows": 4, "dog": 4, "cat": 4, "cannon": 4, "snow": 4, "rockfall": 4, "plane": 4, "boomerang": 4,
		"bowl": 4, "monkey": 4, "balloon": 4, "swarm": 4, "cloud": 9},
	22: {"missile": 8, "rocket": 5, "laser": 5, "tesla": 5, "grenade": 4, "burst": 4, "homing": 4, "arrows": 4,
		"fire_arrows": 4, "dog": 4, "cat": 4, "cannon": 4, "snow": 4, "rockfall": 4, "plane": 4, "boomerang": 4,
		"bowl": 4, "monkey": 4, "balloon": 4, "swarm": 4, "cloud": 4, "pie": 9},
}

# ---------------------------------------------------------------- scoring and hits
const MAX_HP := 3
const STREAK_STEP := 5  # +1 bonus point for every 5 blocks in a row
const INVULN_TIME := 1.0
const CONTINUE_GRACE := 1.5
const HIT_CLEAR_RADIUS := 220.0  # a hit clears the threats right next to the soldier, so hits never chain
const SHAKE_PX := 10.0
const SHAKE_TIME := 0.25

# ---------------------------------------------------------------- deflects go awry (D-134) and chain reactions (D-135)
# A blocked missile, rocket or homing missile doesn't fly back neat as a mirror: it's knocked off line, tumbles,
# smokes, droops and blows up in mid-air a moment later, always heading away from him. In a fight (boss, UFO) it
# still homes in on the enemy instead (D-125): smoke but no tumble, blowing up where it hits.
const AWRY_KINDS := ["missile", "rocket", "homing"]
const AWRY_TURN_MIN := 15.0 * DEG  # knocked this far off the mirror bounce, either way, at random...
const AWRY_TURN_MAX := 60.0 * DEG
const AWRY_OUTWARD := 0.35  # ...but never flatter than this (dot with the way out from him): it always heads away
const AWRY_SPEED_MIN := 1.15  # flies off this many times as fast as it came (DEFLECT_SPEED_MULT for the rest)
const AWRY_SPEED_MAX := 1.6
const AWRY_FUSE_MIN := 0.5  # blows up this long after the block
const AWRY_FUSE_MAX := 1.2
const AWRY_SPIN_MIN := 5.0  # rad/s it tumbles (drawing only), either way
const AWRY_SPIN_MAX := 11.0
const AWRY_WOB_MIN := 9.0  # its heading wobbles at this many rad/s of phase...
const AWRY_WOB_MAX := 15.0
const AWRY_WOB_TURN := 2.2  # ...turning at most this fast (rad/s)
const AWRY_GRAVITY := 200.0  # a gentle droop
const SMOKE_EVERY := 0.06  # a smoke puff behind each smoking deflect this often...
const SMOKE_MAX := 40  # ...at most this many on screen (the oldest goes first)
const SMOKE_TIME := 0.45
const BOOM_TIME := 0.18  # an explosion's white flash
# A deflect blowing up in mid-air sets off incoming threats within CHAIN_RADIUS, a moment later each (and theirs
# set off theirs). Animals, emitters, drops and debris are never set off (D-122). Off in a boss fight.
const CHAIN_RADIUS := 90.0
const CHAIN_FUSE := 0.06  # the n-th link in a chain goes off CHAIN_FUSE + CHAIN_STEP x n after the one before
const CHAIN_STEP := 0.05
const CHAIN_POINTS := 2  # each one set off (not a block: the streak and Blocked don't change)
const CHAINABLE := {"missile": true, "rocket": true, "homing": true, "grenade": true, "bullet": true, "tesla": true,
	"shuriken": true, "arrow": true, "coconut": true, "plane": true}  # a set: `kind in CHAINABLE` is a hash lookup (D-141)

# ---------------------------------------------------------------- the UFO (D-136): game/ufo.gd
# Mid-wave on waves UFO_FIRST, +UFO_EVERY... (never a boss wave: 8, 13, 18... are never multiples of BOSS_EVERY), once
# the wave's solo intro is done, UFO_AFTER into the wave, with the sky clear: a flying saucer lifts the hero in a
# tractor beam. Shots keep coming (at where he is now); deflects home in on the UFO; UFO_HP hits and it crashes
# (UFO_BONUS). Not beaten in UFO_TIME, it gets bored and flies off (no penalty). The wave's clock waits meanwhile.
const UFO_FIRST := 8
const UFO_EVERY := 5
const UFO_AFTER := 6.0
const UFO_ENTER := 1.5  # flying in
const UFO_LIFT := 160.0  # px he's lifted...
const UFO_LIFT_TIME := 1.2  # ...over this long
const UFO_TIME := 8.0  # the beam lasts this long at most, then it gets bored
const UFO_HP := 3
const UFO_BONUS := 25
const UFO_HIT_R := 75.0  # a deflected shot this close to its middle hits it
const UFO_UP := 440.0  # it hovers this far above the (grounded) shield centre
const UFO_SHOT_EVERY := 1.1  # during the beam only missiles, rockets and Tesla bolts come, this often
const UFO_KINDS := ["missile", "rocket", "tesla"]
const UFO_FALL_G := 1500.0  # dropped, he falls this fast (px/s^2)...
const UFO_CRASH_G := 500.0  # ...and a shot-down UFO falls like this, spinning
const AWRY_SPEED_CAP := 700.0  # px/s: however fast it came, an awry deflect is slow enough to blow up on screen...
const AWRY_EDGE_FUSE := 0.7  # ...and its fuse is at most this share of its time to the nearest screen edge
const SPARKS_MAX := 80  # effects caps (the oldest go first)
const BOOMS_MAX := 16
