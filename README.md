# Vizor

A lean Spotify player that lives in your MacBook's notch.

- **Closed:** album art, the song title scrolling on the left and the artist on the right, plus a small visualizer.
- **Hover:** opens a player with artwork, a seekable progress bar, shuffle, previous, play/pause, next, repeat (off → all → one) and a heart that adds the song to Liked Songs.
- Spotify only. Nothing else: no calendar, shelf, HUDs or other music apps.

## Build and install

Requires macOS 14+ and the Xcode command line tools.

```bash
./build.sh
```

This builds `dist/Vizor.app`, copies it to `/Applications` and launches it. Vizor opens at login. You can turn that off from the V in the menu bar.

## Connecting Spotify

Liking songs and repeat-one go through your Spotify account (Spotify's Mac app doesn't let other apps do these). On first launch Vizor walks you through it:

1. Create an app at [developer.spotify.com/dashboard](https://developer.spotify.com/dashboard) and tick **Web API**.
2. Add the redirect URI `http://127.0.0.1:43821/callback`.
3. Under **User Management**, add your Spotify account.
4. Paste the app's Client ID into Vizor and click **Connect**.

Spotify requires the developer app's owner to have **Premium**. Without connecting, Vizor still shows what's playing and does play/pause, skip, seek, shuffle and repeat on/off.

## Credits

Vizor started as a fork of [boring.notch](https://github.com/TheBoredTeam/boring.notch) by TheBoredTeam and is licensed under the GPL-3.0 (see `LICENSE`).
