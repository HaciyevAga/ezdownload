<div align="center">

<img src=".github/images/icon.png" width="128" alt="">

# EzDownload

Easy video downloads from your Mac's menu bar.<br>
Works with YouTube, TikTok, Instagram, Twitter/X, Facebook and [18 more sites](#sites).

[Sites](#sites) · [Install](#install) · [Settings](#settings) · [Private posts](#private-posts) · [Build it yourself](#build-it-yourself)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/images/window-dark.png">
  <img src=".github/images/window-light.png" width="366" alt="The EzDownload window: a box to paste a link, a choice of MP4 or MP3, a Download from clipboard button, and a list with one video downloading, one waiting and one done.">
</picture>

</div>

Copy a link, click the icon in the menu bar, press one button, and the video lands in Downloads.

## Install

Needs macOS 15.4 or later and an Apple Silicon Mac (M1 or newer).

With Homebrew:

```sh
brew install --cask HaciyevAga/tap/ezdownload
```

Or download `EzDownload.zip` from [Releases](https://github.com/HaciyevAga/ezdownload/releases), unzip it, and move EzDownload to Applications.

**The first time you open it**, macOS will block it, because the app isn't registered with Apple. Press Done, open System Settings, go to Privacy & Security, scroll down, and press Open Anyway.

On first launch EzDownload downloads yt-dlp (about 53 MB). Links you add meanwhile wait in line.

## Features

- **Light.** Under 40 MB of memory and no CPU while idle. It never watches your clipboard in the background.
- **Nothing to set up.** It fetches [yt-dlp](https://github.com/yt-dlp/yt-dlp) on first launch and keeps it current.
- **Video or just the sound.** Pick MP4 (up to 1080p) or MP3 in the window. M4A, WAV and GIF can be added in Settings.

Not included: playlists, whole profiles, live streams, editing, 4K, and Intel Macs.

## Sites

| | |
|---|---|
| Social | YouTube, TikTok, Instagram, Twitter/X, Facebook, Reddit, Pinterest, Bluesky, LinkedIn, Telegram (public channels) |
| Video | Twitch and Kick clips, Dailymotion, Bilibili, Odysee, Streamable, Imgur, Loom, TED |
| Sound | SoundCloud, Bandcamp, Mixcloud, Apple Podcasts |

Share links such as `fb.watch`, `pin.it` and `redd.it` work too. Sound sites have no video, so MP4 saves an MP3 there. Reddit usually asks for a login, even for public posts: see [Private posts](#private-posts).

Sites change often, so one may stop working until yt-dlp is updated. EzDownload looks for updates once a day.

## Settings

| Setting | What it does |
|---|---|
| Quality | 1080p, 720p or 480p. TikTok and Instagram often offer only one size. |
| More formats | Adds M4A, WAV or GIF beside MP4 and MP3. A GIF holds the first 15 seconds, without sound. |
| Save to | Downloads, or any folder. |
| Open at login | Starts EzDownload with your Mac. |
| Login for private posts | Uses the login from Firefox, Chrome or Safari. Off by default. |

## Private posts

Choose a browser in Settings. When a post needs a login, press **Retry with my login**. This opens only posts your account can already see.

Sites can ban accounts used this way, for a while or for good. Use it sparingly, or with a second account. yt-dlp reads the login on your Mac, and EzDownload never stores it.

**On macOS 27 and later, macOS blocks this until you allow it, and it does not ask.** When that happens, EzDownload shows an Allow button. Press it, then press Allow in the window that opens.

<details>
<summary>If that is not enough</summary>

- Firefox or Chrome: open System Settings, go to Privacy & Security, then Files & Folders. Find EzDownload, click the arrow beside it, and turn on your browser.
- Safari, on every macOS version: open System Settings, go to Privacy & Security, then Full Disk Access. Turn on EzDownload.

</details>

After an update you may need to allow it again. Chrome also asks for your Mac password.

## Build it yourself

You need Xcode 26 or later.

```sh
scripts/build-app.sh       # makes build/EzDownload.app and build/EzDownload.zip
swift test                 # fast tests, no network; the MP3 tests need build/lame from the step above
```

Real downloads from almost every site:

```sh
EZ_LIVE=1 EZ_QJS="$PWD/build/qjs" swift test --filter LiveTests
```

## Please note

Download only videos you have the right to save. EzDownload is not connected to any of the sites it works with.

MIT license. Includes [QuickJS-ng](https://github.com/quickjs-ng/quickjs) (MIT) and, as a separate program, the unmodified [LAME 4.1](https://lame.sourceforge.io/) MP3 encoder (LGPL, source attached to each [release](https://github.com/HaciyevAga/ezdownload/releases)). yt-dlp is downloaded separately under its own license.
