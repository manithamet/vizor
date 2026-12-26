# Vizor

A lean Spotify player that lives in your MacBook's notch.

- **Closed:** album art, the song title and artist scrolling on either side of the camera (or the title alone across both sides), plus a small mirrored disco ball that turns while music plays, with a ring that fills as the song goes on. Optionally, the line being sung shows in place of the title.
- **Settings:** artist on/off and side, one colour (album colour, white or custom), text sizes for the notch, player and lyrics, text width and shrinking to fit short titles, white or coloured title in the player, scroll speed, album art, song indicator (disco ball, ball without ring, ring or off) the ball's style (mostly the album colour, club lights, or a quiet studio) and whether it spins, lyric line in the notch, lyrics and devices buttons, hide when paused, hover delay, saving battery (never, in Low Power Mode, or always: a plain fade, slower-drawn scrolling text, and nothing spins or pulses), which top corner the volume sits in, and the menu bar icon. Settings has General, Notch, Player, Lyrics and Spotify tabs; open it from the gear in the open player, the Vizor icon in the menu bar, or by opening Vizor again from Spotlight.
- **Hover:** the notch grows into a player with artwork, a seekable progress bar, shuffle, previous, play/pause, next, repeat (off → all → one), a heart that adds the song to Liked Songs, and a volume control in one top corner with the Settings gear in the other (point at the speaker for a slider, tap it to mute).
- **Devices:** tap the speakers button beside the gear to see your phones, speakers and TVs, and tap one to move the music there (Spotify Connect; needs the Spotify connection).
- **Lyrics:** tap the lyrics button beside the gear and the art row turns into four large lines that follow the song (click a line to jump to it). Lyrics come from [LRCLIB](https://lrclib.net), a free community database; only the song's title, artist, album and length are sent, and only while lyrics are open (or, with the lyric line in the notch turned on, once per song). The button can be hidden in Settings.
- **Hidden notch:** when the notch is tucked behind the camera (paused with "Hide when paused" on, or no music), point at the camera and a small ▶ peeks out on that side. Click it to resume; it never grows into the full player on its own. With Spotify closed or nothing loaded it shows ▶? instead; click it to open Spotify in the background and play.
- **Design:** follows Apple's Human Interface Guidelines: the notch stays black like the hardware, motion uses springs and SF Symbols effects, Reduce Motion is respected, Increase Contrast is supported, and the whole player works with VoiceOver.
- Spotify only. Nothing else: no calendar, shelf, HUDs or other music apps.

## Build and install

Requires macOS 14+ and the Xcode command line tools.

```bash
./build.sh
```

This builds `dist/Vizor.app`, copies it to `/Applications` and launches it. Vizor opens at login. You can turn that off from the Vizor icon in the menu bar.

## Connecting Spotify

Liking songs, repeat-one and playing on other devices go through your Spotify account (Spotify's Mac app doesn't let other apps do these). On first launch Vizor walks you through it:

1. Create an app at [developer.spotify.com/dashboard](https://developer.spotify.com/dashboard) and tick **Web API**.
2. Add the redirect URI `http://127.0.0.1:43821/callback`.
3. Copy the app's Client ID; Vizor fills it in when you come back.
4. Under **User Management**, add your Spotify account.
5. Click **Connect**.

Spotify requires the developer app's owner to have **Premium**. Without connecting, Vizor still shows what's playing and does play/pause, skip, seek, shuffle and repeat on/off.

## Credits

Vizor started as a fork of [boring.notch](https://github.com/TheBoredTeam/boring.notch) by TheBoredTeam and is licensed under the GPL-3.0 (see `LICENSE`).
