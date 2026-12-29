# Tell players which mods yours needs

If your mod needs another one, say so in your `mod.json`. From version 0.6.3, Defilade Mod Management then tells players right after they add your mod, takes them to the right page on Nexus Mods, and notices when the other mod is too old.

```json
{
  "id": "my_mod",
  "name": "My mod",
  "version": "1.0.0",
  "requires": ["other_mod"],
  "needed_mods": {
    "other_mod": {
      "name": "The other mod",
      "page": 123,
      "version": "0.2.0"
    }
  }
}
```

Your mod keeps working for everyone without the manager. DefiladeSE ignores `needed_mods`, and so do older versions of the manager.

## Which mods it needs

List their ids in `depends` or in `requires`. The id is what the other mod has as `id` in its own `mod.json`.

| List | If the other mod is missing | Order |
| --- | --- | --- |
| `"depends"` | DefiladeSE doesn't load your mod, and players may not see why | The other mod always starts first |
| `"requires"` | Your mod starts all the same, so it can say itself what is missing | DefiladeSE doesn't read this list, so look for the other mod only once all mods have started |

Choose `depends` if your mod can't do anything without the other one, and `requires` if it can still start. The manager treats both the same: it names what is missing, and turning on your mod also turns on what it needs, if that is installed.

## What to say about each

All three lines are optional. They only count for mods that are in one of the two lists.

- **`name`**: what players know it as. It shows until the mod is installed. Without it they see the id.
- **`page`**: its number on Nexus Mods, which is the end of its address: `123` for `https://www.nexusmods.com/defilade/mods/123`. The whole address works too. Only pages for Defilade there count, and other addresses are ignored. Without it, players get a search for the name.
- **`version`**: the oldest version that works with yours, as the other mod writes it in its `mod.json`, not the file version on Nexus Mods. Write it in quotes, as `"0.2.0"`. Versions that aren't made of numbers and dots can't be compared, so nobody hears about those. Leave the line out if any version will do.

## What players see

- Right after adding your mod, a window names what is missing or too old, with a button that opens each page. Files they download show up there, ready to be added. Nothing is downloaded or turned on by itself.
- Your mod's details list everything it needs, and whether that is here.
- While your mod is on, the main window names what is missing, off or too old.

It only advises. Players can turn on your mod and play without the others.

The developer mode of the manager checks these lines when it looks for mistakes in your mod.
