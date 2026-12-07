extends Node
## Autoload "Config". Everything that makes this game *this game* and not the template: its name, colours,
## fonts, texts, and which optional modules are switched on. A new game starts by editing this file.
## Gameplay code reads it too (Config.COLORS["accent"], Config.GAME_TITLE...). Nothing here changes at run time.

# ---------------------------------------------------------------- who and what
const GAME_TITLE := "SHIELDBO"  # shown on the title screen (the window title is in project.godot)
const TAGLINE := "One soldier. One shield. No mercy."  # one short line under the title
const STUDIO_NAME := "LEVEL UNKNOWN"  # the splash / loading screen
const STUDIO_LOGO := ""  # optional picture for the splash, e.g. "res://assets/studio_logo.png" ("" = the name in big letters)
const GAME_LOGO := ""  # optional picture instead of the title text, e.g. "res://assets/logo.png"

# ---------------------------------------------------------------- the look
# One palette for every screen. Gameplay should use these too, so a reskin is one edit.
# Contra (Konami, NES) look: night-black sky over jungle green, red-orange fire, gold title, Lance's blue.
const COLORS := {
	"bg_top": Color("08081a"),  # the background gradient: night sky...
	"bg_bottom": Color("0c3214"),  # ...down to dark jungle
	"panel": Color("101018"),  # cards, menus
	"panel_edge": Color("f8b800"),  # NES gold
	"accent": Color("f83800"),  # Contra red-orange: the PLAY button, NEW BEST, highlights
	"accent_text": Color("fcfcfc"),  # text on an accent button
	"secondary": Color("005800"),  # jungle green: smaller buttons
	"text": Color("fcfcfc"),
	"muted": Color("bcbcbc"),
	"good": Color("58d854"),
	"bad": Color("ff3030"),
	"dots": Color("fca044"),  # the drifting background specks (embers)
	# gameplay colours (read by game/ only)
	"shield": Color("3cbcfc"),  # the shield's glow, Lance blue
	"shield_core": Color("0058f8"),
	"soldier": Color("f8b800"),
	"skin": Color("fca044"),
	"bandana": Color("f83800"),
	"ground": Color("005800"),
	"ground_top": Color("00a800"),
	"missile": Color("bcbcbc"),
	"rocket": Color("f83800"),
	"laser": Color("ff3cff"),
	"tesla": Color("8ff0ff"),
	"fire": Color("fca044"),
	"wood": Color("ac7c00"),  # arrow shafts and the archer's bow
	"dog": Color("ac7c00"),  # the attack dog's coat...
	"dog_dark": Color("503000"),  # ...and its floppy ears
	"tongue": Color("f85898"),  # a panting pink tongue: friendly, not fierce
	"cat": Color("000000"),  # the ninja cat, outlined in cat_edge so it shows against the night sky
	"cat_edge": Color("7c7c7c"),
	"ice": Color("a4e4fc"),  # snowball shading and the frost on a frozen shield
	"rock": Color("7c7c7c"),  # falling rocks (lit with "missile", shaded darker)
	"ball": Color("000000"),  # the cannon's iron ball and barrel...
	"ball_edge": Color("7c7c7c"),  # ...outlined in grey so they show against the night sky
	"bowl": Color("0000bc"),  # the bowling ball, dark blue...
	"bowl_edge": Color("6888fc"),  # ...with a light blue rim so it shows at night
	"monkey": Color("e45c10"),  # the coconut monkey's fur
	"cream": Color("fce0a8"),  # the monkey's face, custard pie cream
	"coconut": Color("503000"),
	"balloon": Color("f878f8"),  # water balloons come in pink...
	"balloon2": Color("6888fc"),  # ...and blue
	"cloud": Color("7c7c7c"),  # the storm cloud
	"bolt": Color("f8d878"),  # its lightning, pale yellow round a white core
}
const FONT_HEADING := "res://assets/fonts/titan-one.woff2"  # big titles ("" or missing file = Godot's default font)
const FONT_BODY := "res://assets/fonts/lilita-one.woff2"  # everything else
const CORNER := 10  # corner roundness of buttons and cards (low = squarer, 8-bit feel)
const MUSIC_TITLE := "res://assets/sounds/music.wav"  # "" = silence. Loops. OGG is smaller: use .ogg for real songs
const MUSIC_GAME := "res://assets/sounds/music.wav"
const MUSIC_BOSS := "res://assets/sounds/boss_music.ogg"  # boss fights (D-138); "" = keep the game music playing

# ---------------------------------------------------------------- the opening
const SHOW_SPLASH := true  # studio splash before loading. Poki forbids splash screens: set false for a Poki build
const SPLASH_SECONDS := 1.6
const SKIP_TITLE_FIRST_RUN := false  # true = a brand-new player lands straight in a game (CrazyGames asks for this)
const PRELOAD: Array[String] = []  # big resources to load behind the progress bar, e.g. ["res://game/art/level1.png"]
const TAP_TO_START_ON_WEB := true  # browsers only allow sound after a tap, so the web build waits for one

# ---------------------------------------------------------------- texts
const HOW_TO_PLAY := "Touch and drag: the shield turns to face your finger.\n\nKeyboard: arrow keys turn it, Up points it straight up (WASD works too).\n\nBlock missiles, rockets, lasers and Tesla bolts. A clean block sends them back and scores.\n\nLet supply crates through: they heal you.\n\nPower-ups: let them through too.\n\nSnowballs don't hurt, but freeze your shield.\n\nThree hits and the soldier is down."
const CREDITS := "SHIELDBO\n\nMade by Level Unknown\n\nBuilt with Godot Engine\n\nFonts: Titan One and Lilita One (SIL Open Font License)"
const PRIVACY_URL := ""  # e.g. "https://yourgame.com/privacy" (shown in Settings when set; Google Play needs one)
const GAME_OVER_TITLE := "GAME OVER"

# ---------------------------------------------------------------- optional modules (all off in the template)
# Each needs setting up before it does anything: see modules/README.md. Off = the module is never even loaded.
const MODULES := {
	"ads": false,  # AdMob rewarded videos with Google's consent form (Android app only)
	"shop": false,  # the one-off "Remove ads" purchase on Google Play (needs "ads")
	"review": false,  # Google Play's in-app "Rate this game" sheet, asked at a happy moment
	"updater": false,  # Google Play's in-app "Update available" download
	"reminder": false,  # one daily local notification (asked after a few games)
	"analytics": false,  # anonymous play stats sent to API_BASE + "/api/e"
	"leaderboard": true,  # global scores with made-up, kid-safe soldier names (API_BASE + "/api/score" ...). On before
	# the server exists (D-112): with API_BASE "" the board says "not available yet" and the game over card shows no rank
}

# ads
const ADMOB_TEST := true  # true = Google's test videos only. Never watch your own real ads (AdMob bans for it)
const AD_UNITS := {  # reward kind -> AdMob rewarded unit ID. The gameplay asks for a kind: Services.rewarded("continue", done)
	"continue": "",  # e.g. "ca-app-pub-1234567890123456/1234567890"
}
# shop
const SHOP_PRODUCT := "remove_ads"  # the one-time product ID in Play Console
const SHOP_NAME := "Remove Ads"  # what the Settings button calls it
# analytics + leaderboard
const API_BASE := "https://shielded.daiphung.com"  # your server, e.g. "https://yourgame.com" (a Cloudflare worker like Stardust Salvage's worker.js)
# review
const REVIEW_MAX_ASKS := 3
const REVIEW_GAP_DAYS := 30
# reminder
const REMINDER_HOUR := 18  # local time
const REMINDER_ASK_AFTER_GAMES := 3
const REMINDER_TEXTS := [
	["Your game is waiting", "A quick round before dinner?"],
	["Ready for a new best?", "Come back and beat your score."],
]
const REMINDER_ICON := "ic_notification"  # the small icon in the Android build (see modules/README.md)


func color(name: String) -> Color:
	return COLORS.get(name, Color.MAGENTA)
