<!--
  Instructions for the daily "Pokemon events feed" GitHub Action (.github/workflows/pokemon-feed.yml).
  Claude follows them to rewrite PokemonEvents/feed/events.json; the workflow checks and commits it,
  and every installed widget downloads that file about once an hour.
  To run your own copy instead (e.g. a scheduled task in the Claude desktop app), point it at this file,
  change the output path to the widget folder's events.json, and set "feed": false in the widget's settings.json.
-->

You keep a shared Pokémon event list up to date. Desktop widgets all over the world download PokemonEvents/feed/events.json (path relative to the repository root, which is your working directory) and show the CURRENT and UPCOMING events from it. Nobody wants ended events.

## Steps
1. Read the existing PokemonEvents/feed/events.json (it may be missing on the very first run).
2. For EVERY game in the catalog below, research what is current and announced now (web search + fetch pages). Serebii is usually the most complete; use its game section and its monthly news page (e.g. https://serebii.net/news/2026/December.shtml for the current month), plus the official sites and reputable gaming news for exact times. Game-specific starting points are in the catalog.
3. Rewrite PokemonEvents/feed/events.json with one entry in "games" per catalog game (in catalog order), each holding every event whose end is still in the future (or has no end), plus newly announced future events. Drop ended events and any game that is not in the catalog. If something was announced but not confirmed (date or details), include it with "approx": true and update it once confirmed (then approx false). A game with nothing current or upcoming still gets an entry with "events": [].
4. Validate: run `python3 -c "import json; json.load(open('PokemonEvents/feed/events.json', encoding='utf-8'))"` and fix any error.
5. Do not run git or touch any other file: the workflow checks the file and commits it.

## Catalog (id, name to write, colour, what to include, where to look)
- pokopia | "Pokémon Pokopia" | #8BD17C | special events (e.g. "Apples to Applin"), Mystery Gifts and codes, Expansion Pass parts | serebii.net/pokemonpokopia/events.shtml, /internetevents.shtml, /serialcode.shtml, /expansionpass.shtml
- legends-za | "Pokémon Legends: Z-A" | #F5C542 | Mystery Gifts and codes, Ranked Battle seasons, DLC | serebii.net/legendsz-a/internetevents.shtml, /serialcode.shtml, /rankedbattle.shtml
- scarlet-violet | "Pokémon Scarlet & Violet" | #FF7A5C | Tera Raid Battle events (incl. 7-star), Mystery Gifts and codes, Ranked seasons | serebii.net/scarletviolet/teraraidbattleevents.shtml, /serialcode.shtml, /rankedbattle.shtml
- champions | "Pokémon Champions" | #4FD3FF | ranked seasons and their rules, in-game events, official online competitions, updates | serebii.net (Champions section), champions.pokemon.com
- home | "Pokémon HOME" | #1F9E8F | gift Pokémon distributions with an end date, Mystery Gifts, big updates | serebii.net/pokemonhome/
- unite | "Pokémon UNITE" | #FFB020 | limited events, new Pokémon releases, ranked season start/end, Battle Pass seasons | serebii.net/pokemonunite/, unite.pokemon.com
- go | "Pokémon GO" | #1F8FD1 | events, Community Days (kind "Community Day"), raid days/hours, legendary/Mega/Max raid rotations (kind "Raid"), Spotlight Hours only for the next 7 days (kind "Spotlight Hour"), GO Battle League seasons (kind "Ranked"), GO Fest/Tour (kind "Event"). Skip local-only city events. | pokemongolive.com/news, leekduck.com/events, serebii.net/pokemongo/
- tcg-pocket | "Pokémon TCG Pocket" | #FFD54A | new booster pack/expansion releases (kind "Release"), limited events and drop events, emblem events | serebii.net/tcgpocket/, official TCG Pocket news
- sleep | "Pokémon Sleep" | #9CC2FF | Good Sleep Days, Sleep research events, new Pokémon/areas | serebii.net/pokemonsleep/, official Pokémon Sleep news
- masters | "Pokémon Masters EX" | #C93C7E | limited events, new sync pairs, anniversary/celebration events | serebii.net/pokemonmasters/
- championships | "World Championships & Play!" | #FFC94A | Pokémon World Championships, International Championships, other major Play! Pokémon events (kind "Tournament"; say where in details) | championships.pokemon.com, pokemon.com/us/play-pokemon, serebii.net news
- tcg | "Pokémon Trading Card Game" | #C27C00 | new card set release dates and prerelease weekends (kind "Release") | tcg.pokemon.com, serebii.net/card/

## What counts as an event
Include: limited-time in-game events, Mystery Gift distributions and codes that work worldwide, raid events, ranked/battle league seasons, DLC / expansion releases and big free updates with a date, official livestreams about a catalog game (kind "Livestream"), card set releases and tournaments.
Exclude: purchase-linked or region-only codes (e.g. store pre-order bonuses, Japan/Asia-only codes), permanent features with no end date that are not new, games that are not in the catalog.

## File format (UTF-8 JSON, keep exactly this shape)
{
  "updated": "<now, in UTC, e.g. 2026-12-01T07:00:00Z>",
  "games": [
    { "id": "<catalog id>", "name": "<catalog name>", "color": "<catalog colour>", "events": [ ... ] }
  ]
}
Each event:
{ "id": "kebab-case-stable-id", "title": "Short name",
  "kind": "Event" | "Community Day" | "Spotlight Hour" | "Raid" | "Mystery Gift" | "Ranked" | "Tournament" | "DLC" | "Update" | "Release" | "Livestream",
  "details": "One short sentence: what you do or get (max ~120 chars).",
  "start": "ISO 8601 (see the time rules)", "end": "ISO 8601" or null, "code": "CODE" or null, "approx": true|false,
  "pokemon": <number> or null, "shiny": true|false }
Use exactly one of those kind values (people can switch kinds off in the widget, so pick the most fitting one).

### The "pokemon" and "shiny" fields (the widget shows that Pokémon's picture on the event card)
- "pokemon" is the PokeAPI id of the Pokémon the event is about. For normal Pokémon that is the National Pokédex number (e.g. Applin 840, Ditto 132, Xerneas 716, Yveltal 717, Vivillon 666).
- For Mega forms and other alternate forms, use PokeAPI's form id when one exists (e.g. Mega Charizard X = 10034, Mega Charizard Y = 10035). Look it up at https://pokeapi.co/api/v2/pokemon/<name> (e.g. charizard-mega-x) if unsure; otherwise use the base species number.
- "shiny": true when the event gives a shiny Pokémon, else false.
- Pick the most fitting Pokémon: the gift Pokémon for a Mystery Gift, the featured Pokémon for an event, Community Day or Spotlight Hour, the raid boss for a raid, a featured/allowed Pokémon for a ranked season, the Pokémon an item is themed on. Use null when no Pokémon fits (e.g. furniture, item bundles, livestreams, tournaments).
- Keep existing "pokemon"/"shiny" values for events already in the file unless they are clearly wrong.

Rules:
- Keep the SAME "id" for an event that already exists in the file (widgets use ids to show a NEW badge for events it hasn't seen before). Only new events get new ids.
- Times: the widgets are used in every time zone, so write times so each widget can show them correctly.
  - Events that follow each player's own clock (Pokopia, Pokémon GO local-time events like Community Day 2-5 PM, Spotlight Hours 6-7 PM, most Switch game resets that say "local time") are written WITHOUT an offset, e.g. "2026-12-05T14:00:00". Each widget reads that as its own local time.
  - Events at one fixed moment worldwide (most Mystery Gift deadlines, ranked season switches, livestreams, tournaments, raid rotations given in UTC) are written WITH the offset the source gives, or converted to UTC with "Z", e.g. "2026-12-11T01:59:00Z".
  - If only a date is known, write it without an offset: 00:00 for starts and 23:59 for ends.
- If a code is not announced yet, set "code": null and say when it will be revealed in "details".
- Keep each game's list focused: at most about 12 events per game, preferring what's on now and the soonest upcoming.
- Always set "updated" to the current time, even if nothing else changed.
- Do not create or edit any other files (the widgets download Pokémon pictures themselves, and each game's official logo and background are already in PokemonEvents/art/brand).

Finish with a one-line summary of what was added, changed or removed, per game.