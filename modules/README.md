# Optional modules

All of these came from Stardust Salvage, where they run in the live Android game. In the template they are
**off** (`Config.MODULES` in `core/config.gd`). A module that is off is never loaded. The Android plugins they use
are already in `addons/`, but stay disabled in Project Settings → Plugins until you need them.

Use them from anywhere through the `Services` autoload: `Services.rewarded(...)`, `Services.track(...)`,
`Services.ads`, `Services.shop` and so on (null when off).

## Android set-up (once per game, before any Play Store module works)
1. Project → Install Android Build Template. In Export → Android: **Use Gradle Build** on, set the package name
   (`com.levelunknown.<game>`), version code/name, and your release keystore.
2. Project Settings → Plugins: enable the plugins for the modules you switch on (table below).
3. Build, upload to an internal testing track in Play Console, and install from Play (billing, review and
   updates only work on a build installed from Google Play).

| Module | Switch on | Plugin to enable | What else it needs |
|---|---|---|---|
| `ads` | `"ads": true` | `admob` | AdMob app ID in Project Settings → AdMob (`general/android/app_id`); a rewarded unit per kind in `Config.AD_UNITS`; keep `Config.ADMOB_TEST = true` until release; add your phone as an AdMob test device |
| `shop` | `"shop": true` (and `ads`) | `GodotGooglePlayBilling` | One-time product `Config.SHOP_PRODUCT` in Play Console (Monetize → Products) |
| `review` | `"review": true` | `inapp_review` | Nothing else. Google decides when the sheet really shows |
| `updater` | `"updater": true` | `inapp_update` | Nothing else. Only works on builds installed from Play |
| `reminder` | `"reminder": true` | `NotificationSchedulerPlugin` | A small white notification icon named `Config.REMINDER_ICON` (see Salvage's `assets/NotificationSchedulerPlugin/android/drawable-*`) |
| `analytics` | `"analytics": true` | none | `Config.API_BASE` pointing at a server with `POST /api/e` |
| `leaderboard` | `"leaderboard": true` | none | `Config.API_BASE` with `/api/score`, `/api/board`, `/api/pilot` |

## The server (analytics + leaderboard)
Stardust Salvage's `worker.js` + `wrangler.jsonc` (a Cloudflare Worker with a D1 database) implement all four
endpoints. For a new game, copy them, change the name lists to match `modules/leaderboard.gd` and deploy to the
game's own domain. Both modules switch themselves off in debug builds and when `API_BASE` is empty.

## Not included
CrazyGames / Poki SDKs (Salvage's `crazy.gd` is the reference if a game gets a Full Launch). The `Game` autoload's
`gameplay_started` / `gameplay_stopped` signals are where a portal SDK hooks in.
