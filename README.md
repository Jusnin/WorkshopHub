# Workshop Hub

An iPad and iPhone app that browses a game's Steam Workshop and installs mods straight into a sideloaded game's mods folder. No computer is needed after setup.

## Will it work with my game?

All four must be true:

1. **The game shows its folder in the Files app**, under On My iPad or On My iPhone. iOS doesn't let apps write to any other game. Most App Store games don't show one.
2. **The iPad version of the game can load mods.** Workshop Hub copies the files; the game has to read them. Mods with Windows-only code won't run.
3. **The game has a Steam Workshop.**
4. **Your Steam account owns the game.** Steam refuses most Workshop downloads otherwise. Some items can be downloaded without signing in.

Each mod is installed as its own folder inside the mods folder. Games that need loose files, or a mod list edited by hand, aren't supported.

## Use

1. Tap the person icon and sign in to Steam.
2. Tap **+** and pick the game's folder.
3. The app suggests the game and its mods folder. iOS often hides the game's name; if so, search for it by name, AppID or Steam store link.
4. Tap **Add**, then **Install** on any mod. Required mods are installed too.
5. Fully close and reopen the game.

If you reinstall a game, tap ⓘ next to it and choose **Set Game Folder** again.

## Build

There is no ready-made IPA (see [Licensing](#licensing)). You need a Mac with Xcode, and cmake (`brew install cmake`).

```
BUNDLE_ID=com.yourname.workshophub ./build.sh
```

The first build downloads LCModHub, xz, zstd and libarchive. The result is `build/WorkshopHub-unsigned.ipa`. Sign and install it with your usual sideloading tool, such as AltStore or Sideloadly. It needs iOS or iPadOS 15 or later.

Run the tests with `./Tests/run.sh`.

## Add a game to automatic recognition

Any game can be added in the app by searching. To have one recognised automatically, add it to `Resources/games.json`:

```json
{ "appId": 294100, "name": "RimWorld", "aliases": ["rimworld"], "modPaths": ["Mods", "game/Mods"] }
```

- `aliases`: names the game's folder, or an item directly inside it, may have.
- `modPaths`: where its iPad versions load mods from, most common first.

## Privacy

The app talks only to Steam's servers. Your Steam sign-in is kept in the device's Keychain. Your password is sent to Steam only if you choose password sign-in; you can use a QR code instead.

## Licensing

The code in this repository is under the [MIT License](LICENSE). That doesn't cover LCModHub.

Steam sign-in and Workshop downloads come from [LCModHub](https://github.com/123huaiyy/LCModHub) by 123huaiyy. It has no licence, so its code isn't in this repository: `scripts/fetch_lcmodhub.sh` downloads it from the author when you build. **Don't publish built IPAs or commit `Vendor/`** unless its author gives permission.

This project isn't affiliated with Valve or Steam. Only install mods for games you own.
