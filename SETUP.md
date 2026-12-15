# Copy this setup: WoW Forever nightly + Campfire

**Give this file to your AI assistant and it will do the rest.**

This is the complete system one player built with their Muse: a nightly
WoW Forever to-do list from real character data, per-character PDF
documents, and an open-source addon that records bags/bank/gold for
planning. Everything is read-only, official-API, planning-only — no
automation, no combat help, no grey area. The player's Battle.net keys
live in the player's own Cloudflare worker; the AI holds only a sync code.

## What you get

- A phone home-screen web app: tap Pull, see your characters.
- A nightly (~9 PM) chat list: 3–5 next-day priorities led by your main.
- One PDF document per character, 4 portrait pages:
  1. High-level notes — questing plan, leveling outlook, spec suggestions
  2. Gear character screen — portrait center, slots left/right, upgrade
     suggestion beside each slot, clickable Wowhead Forever links
  3. Actual talent trees — your per-talent points marked, next suggested
     points highlighted and numbered
  4. Professions incl. secondaries — next recipes, mats to gather/buy
- Auction-house watchlist checks (specs labeled separately).
- Campfire addon: bags, bank, gold, equipped gear recorded to
  SavedVariables for planning (the API can't see those).

## Architecture

```
Blizzard API ──► your Cloudflare Worker ──► your AI ──► nightly list + PDFs
                 (holds your Battle.net      (holds only
                  pair in KV, mints a         a sync code)
                  fresh token per pull)

WoW client ──► Campfire addon ──► SavedVariables file ──► your AI
               (records bags/bank/   (written on logout
                gold/equipped)        or /reload)
```

Pulls happen **only when asked**: your Pull button, your AI asking the
worker, or the nightly itself. No polling schedule.

## Part 1 — Battle.net client (you, 5 minutes)

1. Go to https://develop.battle.net/access/clients and create a client.
   Any name, no service URL, redirect URI
   `https://agent.meta.ai/api/hatch/oauth/callback`.
2. Copy the Client ID and Secret (secret shown once). Keep them for
   Part 3. **Never paste the secret into chat with your AI.**
3. New clients can take ~15 minutes to activate. A 401 from Blizzard
   usually means "wait" or ID/secret copied from different clients.

## Part 2 — Cloudflare worker (your account, free tier)

1. https://dash.cloudflare.com → Workers & Pages → Create Worker,
   name it `wow-nightly`. Your URL will be
   `https://wow-nightly.<your-subdomain>.workers.dev`.
2. Create a KV namespace `wow-nightly-reports`; bind it to the worker
   with binding name `REPORTS`.
3. Add a secret binding `SYNC_CODE` = a long random code. This is the
   only credential your AI will hold; share it with your AI.
4. Deploy the worker code (Part 3). Your AI can do all of this via the
   Cloudflare API if you've connected it.

Worker endpoints:

- `GET /` — phone web app (dashboard + Pull button + key seeding)
- `POST /setup` (`x-sync-code` header) — stores your Battle.net pair
  in KV, fires the first pull
- `POST /pull-now` (`x-sync-code`) — pulls Blizzard, stores the report
  if changed, returns `stored` / `unchanged` / `no pair stored`
- `POST /report` (`x-sync-code`) — phone-app manual pull upload
- `GET /report/latest` (`x-sync-code`) — JSON `{at, report}`
- `GET /report/meta` — public, JSON `{at}` only (lets your AI notice
  when you tapped Pull, without seeing data)

## Part 3 — Worker code

Source package: `index.html` (phone app) + `worker.js` (template).
Your AI assembles it:

1. In `index.html`, edit:
   - `CHARS`: `[["realm-char-slug","Display Name"], ...]`, main first.
   - `WATCH` + `WATCH_IDS`: AH watchlist item names and verified item
     IDs (name search misses some Forever items; IDs are reliable —
     verify each ID against a known AH listing before trusting it).
   - `ALLIANCE` / `BLACKWATER`: auction house IDs for your realm.
2. In `worker.js`, replace `__HTML__` with the full `index.html` as a
   JSON string, and `__SHARED__` with the shared report code extracted
   from `index.html` (the script segment from `const CHARS` to just
   before `async function pull()`, browser-only pieces removed).
3. Syntax-check (`node --check`), deploy, set worker cron schedules
   to `[]` (pulls on ask only), verify:
   - `GET /` → 200 HTML
   - `GET /report/meta` → JSON
   - `POST /pull-now` with sync code → `no pair stored` (correct
     before Part 4)

The report per character includes: level, XP into level + %, rested
estimate from last login (labeled an estimate — the API has no rested
field), quest log count/40, in-progress quest names, professions,
per-talent points, reputations, achievements/statistics, portrait URL,
equipped gear with stats and Wowhead Forever links
(`https://www.wowhead.com/forever/item=<id>`), and AH watchlist lows.

## Part 4 — Seed your keys (you, once, on your phone)

Open your worker URL, add it to your home screen, expand
"Battle.net client", paste Client ID, Secret, and sync code, tap
**Enable cloud tracking**. Verify with your AI: `POST /pull-now`
returns `stored`/`unchanged` and the report names your main.

The pair doesn't expire unless you regenerate the secret. The worker
mints a fresh ~24h app token per pull
(`POST https://oauth.battle.net/token`, Basic auth,
`grant_type=client_credentials`). No player login is involved, and
your AI never sees the pair.

## Part 5 — The nightly (your AI schedules this)

Daily ~21:00 your local time:

1. `POST /pull-now`, then `GET /report/latest`. Save the report,
   compare with yesterday's, check for truncation. If a character is
   missing from the pull, label their data with its last-known date.
2. If the pull fails, say so plainly in one message. Never fabricate
   a list from stale data.
3. Chat list: 3–5 priorities led by the main, possible upgrades and
   how to get them, profession next steps.
4. One 4-page portrait PDF per character (format above), dark slate +
   orange/gold, every gear name a clickable Wowhead Forever link,
   links verified clickable and every page render-checked before
   delivery. Attach the PDFs with the chat list.

Rules your AI must follow:

- Quest log cap is **40** in Forever, not Classic's 20.
- Forever mechanics differ from Classic — verify zone, dungeon,
  trainer rank, profession route, gear, and talent recommendations
  against a current Forever source (Wowhead Forever; talent tree
  layout/max ranks/prereqs from a Forever calculator) in that run.
  Trainer titles lie; check the exact rank taught.
- Never invent gold, bags, mail, location, or quest progress. Bags/
  bank/gold are invisible to the API (that's what Campfire is for).
- AH: specs labeled separately, house + buyout, "search the name
  in-game before buying" (prices refresh ~hourly). `none listed` is
  said briefly; `couldn't resolve item` is never reported as
  `none listed`. Restoration-style off-spec picks are judged against
  equipped gear only.
- Hotfix/maintenance: one brief line only if it affects your
  characters; never repeat a heads-up.
- Flag API discrepancies plainly (encounters may show "none
  recorded", guild may be stale) instead of reconciling them.

## Part 6 — Campfire addon (bags, bank, gold)

Open source, MIT: https://github.com/Mphillips908/campfire-wow

1. Download `Campfire.zip`, unzip, put the `Campfire` folder in
   `World of Warcraft/_forever_/Interface/AddOns/`
   (path: `AddOns/Campfire/Campfire.toc`; Interface 16001).
2. Restart the game, enable Campfire at character select.
3. `/campfire` records and prints a summary. `/campfire save`
   records and `/reload`s, writing SavedVariables to disk.
   `/campfire button` toggles a small save button.
4. Data lands in `WTF/Account/<account>/SavedVariables/Campfire.lua`
   as `CampfireDB["Name-Realm"]`: `bags`, `bank`, `equipped`,
   `money` (copper), `level`, `class`, timestamps.

How the file reaches your AI is your choice: a small companion app on
your PC that uploads it to your own worker, or handing the file over
manually. Nobody else should ever hold your data or keys.

## API reference (~92 calls per pull; limit 36,000/hour)

- Auth: `POST oauth.battle.net/token`
- Per character, namespace `profile-forever-us`,
  base `/profile/wow/character/{slug}`: ``, `/equipment`,
  `/professions`, `/quests`, `/quests/completed`,
  `/specializations`, `/reputations`, `/encounters`,
  `/achievements`, `/achievements/statistics`, `/appearance`,
  `/character-media`
- AH, namespace `dynamic-forever-us`:
  `/data/wow/ruleset/2/auctions/{house}` (Alliance 110/111/119/123,
  Blackwater 116/117/121/125 on the original realm; verify yours)
- Item search fallback, namespace `static-forever-us`:
  `/data/wow/search/item?name.en_US=...`

## Safety rules (non-negotiable)

- Read-only official API only. No scraping outside the API, no
  automation, no input simulation, no client modification, no
  memory reading, no overlays.
- Planning advice outside the game only; nothing moment-to-moment,
  no combat/rotation calls.
- Addon: free, visible code, no ads or donation asks in-game
  (Blizzard addon policy).
- Secrets never in chat, logs, or files your AI controls. Sync code
  only. If a secret is ever screenshotted or pasted, treat it as
  burned and regenerate it.
- Refresh/delete API data within 30 days; never charge for
  API-powered features (Blizzard Developer API Terms:
  https://www.blizzard.com/en-us/legal/a2989b50-5f16-43b1-abec-2ae17cc09dd6/blizzard-developer-api-terms-of-use).

## Troubleshooting

- **401 from Blizzard:** mismatched pair, or client not yet active
  (~15 min). Re-copy both halves from the same current client.
- **`no pair stored`:** Part 4 not done, or KV binding name isn't
  `REPORTS`.
- **AH `couldn't resolve item`:** add the item's verified ID to
  `WATCH_IDS`.
- **Report stale:** character data updates after logout. Pull after
  logging out.
- **Addon not listed:** folder one level too deep, or wrong client
  folder — it must be `_forever_/Interface/AddOns/Campfire/`.
