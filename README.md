# Keep Quests Untracked

Quests you untrack stay untracked. For WoW: Forever.

Blizzard tracks quests by itself in two ways: a quest you accept goes on the quest tracker, and a quest you untracked
goes back on it every time one of its objectives updates. So untracking a quest you are still working on only lasts
until your next kill or loot for it. This addon turns that second way off and leaves the first as it is.

## Untracking a quest

Blizzard's tracker already does it:

- Shift-click the quest's name in the tracker, or
- right-click the quest's name and pick **Untrack**.

Hovering a quest's name in the tracker shows Blizzard's reminder, "<Shift click to stop tracking>": as the last line
of the party's progress tooltip when you are in a group, and in a small tooltip with the quest's name when you are on
your own.

To untrack every quest of a zone at once, right-click the zone's header in the quest log and pick **Untrack All**.

With this addon a quest stays off the tracker after that, until you track it again: Shift-click it in the quest log,
or right-click it there and pick **Track Quest**.

## Options

Esc, Options, AddOns, Keep Quests Untracked, or type `/kqu`.

- **Keep quests you untrack off the tracker** (on): untick it for Blizzard's way, where an untracked quest comes back
  each time one of its objectives updates.
- **Track quests you accept** (on): a quest you accept goes on the tracker, as Blizzard does it.
- **Untrack hint when hovering a quest** (on): the Shift-click reminder on hover.

Both of Blizzard's ways only work while its `autoQuestWatch` setting is on, which it is unless it was changed with
`/console autoQuestWatch 0`. If it is off, the addon says so at login.

## Why there is no untrack button

An addon that untracks a quest itself makes the quest tracker's next update run as that addon's code, and in combat
such an update can stop the tracker until a `/reload`. Blizzard's own Shift-click and right-click untrack do not have
that problem, so the addon leaves untracking to them. It only changes which of Blizzard's own events its frames hear,
and never calls the quest tracking functions. For the same reason the hint only goes into Blizzard's tooltip through
Blizzard's own tooltip hook, which keeps an addon's line apart from the tooltip's later work, and on your own it is a
small tooltip of its own.

## Install

Install it from [CurseForge](https://www.curseforge.com/wow/addons/keep-quests-untracked) or
[Wago Addons](https://addons.wago.io/addons/keep-quests-untracked), by hand or with an addon manager, or extract the
zip from the newest [release](https://github.com/Rambomst/keep-quests-untracked/releases) into
`World of Warcraft/_forever_/Interface/AddOns`.

## Bugs and ideas

Report them as an [issue](https://github.com/Rambomst/keep-quests-untracked/issues), with what you did and what the
tracker did.

## Support

If it keeps your tracker tidy and you'd like to say thanks, you can
[buy me a coffee on Ko-fi](https://ko-fi.com/ram01). It's free either way.

## Tests

`tests/run.sh` runs the scenarios on forever_sim, the headless Forever client from cjber/forever-core, with Blizzard's
real quest tracker and quest log. The quest log and watch list come from a small model in the test file, which fires
the watch events inside the watch calls the way the client does, so the scenarios also check that nothing of
Blizzard's runs as the addon's code. Format with [StyLua](https://github.com/JohnnyMorganz/StyLua) (`stylua .`).

## License

MIT. See `LICENSE`.
