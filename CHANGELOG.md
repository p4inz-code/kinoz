# Changelog

All notable changes. Dates are release dates.

## Unreleased
- On macOS and Linux, "Logic check" and the self-test keep their report. The Clean identity step used to delete it while it was being written.
- Names sort by number ("b2" before "b10") on Linux systems set to the plain "C" locale too.

## 0.5.1 — remember mute, without any delay
- **Left muted, starts muted.** The engine is now created muted, so not even the first moment of a file is heard. Before, it started with sound and was muted a moment later.
- **Pressing M never waits.** The icon changes and the choice is recorded the moment you press, and the file is written in the background. Before, each press wrote to disk while the window waited.
- **Fast presses are never lost.** Pressing M several times quickly always ends in the state you left, and an engine that drifts is put back.
- If you are coming from 0.4.0 with "Clean identity when kinoz closes" on, press M once after updating: the old version deletes the saved mute as it closes for the update.
- No Intel Mac build from this version on. Homebrew stopped shipping ready-made Intel packages, and the build no longer works. 0.5.0 is the last release with one.

## 0.5.0 — a stronger setup, and a Doctor that checks logic
- **Setup never half-installs.** It checks every file it carries against the list made at build time, copies the new files to a side folder (`.kz-stage`) and checks them again, and only then swaps them in, keeping the old ones aside until all are in place. A failure puts everything back. Before, files were replaced one by one while copying.
- **Updates keep your choices.** The right-click menu, "Open with" and desktop shortcut choices from the first setup are remembered. Before, every silent update registered the defaults again.
- **Files a newer version no longer ships are removed.** Setup keeps an install record (`install.json`) with every file and its hash, so orphans disappear on update and uninstall removes everything that was ever installed, and nothing else.
- **No separate runtime installer.** kinoz carries its own Visual C++ runtime DLLs, so there is no administrator prompt, no version check and nothing that can hang. The Windows setup is a little smaller.
- **Safer destinations.** Setup refuses Windows, Program Files, whole drives and network shares, installs into a `kinoz` subfolder when the chosen folder already holds other files, ignores USB sticks when it picks the default drive, and refuses very long paths. A second setup waits for the first (one at a time). An older setup refuses to overwrite a newer install.
- **Setup tells you what happened.** Exit codes for scripts: 0 done, 1 failed, 2 another setup is running, 3 a newer kinoz is installed, 5 could not unpack. The wrapper forwards `/DIR=`, `/NOLAUNCH=1`, `/DESKTOP=1`, `/NORIGHTCLICK=1`, `/NOOPENWITH=1` and `/ALLOWDOWNGRADE=1`. A failed update is written to a small result file and kinoz explains it on the next start instead of retrying in silence. The setup log rotates and the failed page has **Open log**.
- **Uninstall is safer.** It removes only what kinoz installed (never other files in the folder), keeps the Apps entry until the folder is really gone, finds the data folder wherever it lives, and a kinoz that had to be ended during setup no longer counts as a crash.
- **Windows integration.** kinoz sets an explicit app identity (`P4inz.kinoz`) and the Start Menu shortcut carries it, so pinning and taskbar grouping are reliable. `Win+R` and `start kinoz` work (App Paths). The folder verb now reads "Play folder with kinoz". The Apps entry has an install date.
- **Repair and version history** in **Settings → About**: Repair kinoz downloads the same version again, verifies it and replaces the program files; Version history lists recent releases and installs the one you pick (your data stays; the old setup guard is lifted on purpose).
- **The Doctor checks logic, not only files.** Conflicting settings (resume with Private mode, a saved volume of 1), safe-mode settings left behind, remembered folders and resume points for files that are gone, a last update check dated in the future, a skipped version that is not newer, and a save-and-read-back probe of the data folder. It also checks the shortcut target and identity, App Paths, the install record, leftovers and the last setup result. **Logic check** (`Ctrl+K`, or `kinoz --doctor-text --logic`) runs about twenty feature checks in a second invisible copy of kinoz.
- **Remember mute is easier to trust.** Clean identity, also the one that runs at every close, no longer forgets the mute (it is a sound setting like the volume, not history). The setting shows its own status ("Kept" or "Off"). Every step is logged under `[mute]`, a change is written to disk at once (a killed process no longer loses it), and the saved mute is applied again after the first file has loaded.
- **A quiet watchdog** logs `[logic]` lines (each once per run) when the state disagrees with itself: saved mute against engine mute, volume out of range, position beyond the duration.
- **Safe mode restores itself.** It remembers your decoding, glass and fullscreen settings and puts them back after three normal runs.
- **Update clock fix.** A last-check time in the future (clock set back) no longer blocks update checks.
- **Tests.** `scripts/test-installer.ps1` runs the whole setup life cycle in a test mode that never touches the real registry, and is a hard gate in CI. `scripts/test-persistence.ps1` restarts the real program to check what is remembered. The self-test has new steps for the watchdog, the Doctor checks, safe mode, the setup result and the updater's version check.

## 0.4.0 — play any folder, the easy way
- **A folder means everything inside it.** Right-click a folder and choose Play with kinoz, drag it onto the window, use Ctrl+O, or press the new play button on a folder row in the Library: everything in the folder and below it plays, in folder order. Before, only the files directly inside the folder played, and a folder that held only subfolders said "No playable files".
- **Paste a path.** The folder picker has a path box: paste `D:\Videos\Memes` (with or without quotes, `file:///` addresses, `%USERPROFILE%`, `~` and either kind of slash all work) and press Enter. A folder path on the clipboard is offered the moment the picker opens. The same works from the new "Paste a path" button on the start screen and by pasting a path into Ctrl+K.
- **Easier browsing.** The picker opens where you last were, shows a clickable path, a count of what is inside each folder ("142 videos, 18 GIFs, 6 subfolders") and filters the list as you type. The start screen lists your recent folders with their counts, one click to play.
- **While it plays,** a message says "Playing all of Memes: 312 files" with Shuffle (a true shuffle: every file once, the current one first) and Options (include subfolders, videos, GIFs, music, pictures, shuffle; remembered per folder). The Queue shows which subfolder each file came from. Folders you play are kept in your Library, with a Don't keep button.
- **The rules for moving on are unchanged and now pinned by tests:** videos and songs go to the next file by themselves, a GIF keeps looping until you press next, a picture stays until you move on (Repeat works on top). Pictures are left out of Play all unless you tick them.
- Private mode remembers no folder; Clean identity and `--wipe` clear the recent folders and the counts.

## 0.3.3 — updating brings you back to where you were
- After an update restart, kinoz opens the file you had open at the same second, playing or paused, with the same queue, and says "Updated to X. Continuing where you were." If the file is gone it tells you. This is only done when you press Restart now (not for an update applied at the next start), never in Private mode or with "Clean identity when kinoz closes" on, the note is erased as soon as it has been read, and Clean identity and `--wipe` remove it too.
- The "downloaded and verified" message now shows a piece of the checksum (`a3f9c1…8e21`) so the check is visible.
- Release safety: the release build downloads every published file back and checks it against its `.sha256`, and a CI rule keeps any browser call out of the updater.

## 0.3.2 — closed sidebar on start, a quieter engine log, security hardening
- The library sidebar is closed every time kinoz starts. Tab (or the button at the top left) opens it.
- The engine no longer logs a bogus "OpenGL error INVALID_ENUM" at start: it came from a flag Qt leaves set in a core-profile OpenGL context, not from a real problem. The harmless FFmpeg "UDTA parsing failed" note is no longer logged for every such file.
- Hardening: more compiler and linker protections on every system (RELRO, stack clash protection, fortify, CET, DLL load flags), Windows refuses DLLs from network shares and ends the process on heap corruption, the single-instance channel is private to your user, the updater needs TLS 1.2 or newer and refuses redirects away from GitHub, and parsers are tested with random garbage. CI also builds with the memory sanitizers and runs the self-test under them.
- The bug report template now asks for Copy diagnostics, which is the quickest way to help.

## 0.3.1 — album art, gapless songs, keyboard and screen-reader basics, more builds
- Album art in the Music lists (artists, albums, songs) and the library: embedded covers, or folder.jpg / cover.jpg / front.png next to the songs, cached as small pictures.
- Gapless songs: a song that follows another in the queue is handed to the engine ahead of time, so they run into each other without a pause. Settings → Playback → Gapless songs (on by default). Not used with shuffle, repeat-one or video.
- Keyboard and screen readers: Settings can be used with Tab, Shift+Tab, Space, Enter and the arrow keys, with a visible focus ring; buttons, switches and choices have names a screen reader can read, the control bar describes what is playing, and messages are announced.
- New builds for Intel Macs (`-macos-intel.dmg`) and ARM Linux (`-aarch64.AppImage`). They are attached to a release only when their build works, and the updater picks the file for your processor. Never run on real hardware yet.
- Sturdier: a playlist with tens of thousands of lines loads at once, thumbnails and the music index are written all or nothing, a failing cache folder is logged once instead of silently, the launcher entry for the Linux "make default" is written safely.

## 0.3.0 — one-click updates, a real Doctor, logs that survive a crash
**Updating**
- Updating is entirely inside kinoz now, on Windows, Linux and macOS: press Update (or do nothing in Automatic mode), then Restart. The "Direct download" and "Download page" buttons are gone; if something fails the message stays in the app with Try again.
- Sturdier: a failed check is retried (1 hour, then 6), a dropped download is retried and continues where it stopped, the check also runs every 6 hours while kinoz stays open, GitHub's API rate limit no longer blocks it (it reads the releases page instead), there is a "Skip this version" button, the free disk space is checked first, and kinoz tells you once after an update ("updated to X").
- Linux: the AppImage replaces itself and relaunches (the old one stays next to it as .previous). macOS: the app is swapped from the downloaded disk image by a small helper. Both are new and untested on real machines, flagged as such in the known issues.
- The release build now fails if any file the updater needs is missing.

**Logs and the Doctor**
- The last three runs keep their logs (app.log, app.previous.log, app.previous2.log), every line has a time, level and area, with a header (version, system, install type). A crash on macOS and Linux leaves crash.txt. `--debug` turns on verbose logging for one run. The updater, settings and engine now log what they decide and why.
- The Doctor checks more: the playback engine starts, secure connections work, settings files are healthy (a damaged one is restored from the backup made at the previous start), crash reports, leftover update files, cache sizes, and whether GitHub is reachable, each with a fix button where one makes sense. macOS and Linux get `kinoz --doctor` (add --fix), Windows also has `--doctor-text`, and Ctrl+K "Health check" copies a report anywhere. Copy diagnostics now includes updates and health.

**Sturdier files**
- Settings, resume points and marks keep a backup and recover from it if the file is damaged; the keymap and the staged update are saved all or nothing.

## 0.2.3 — skip buttons with your own step, change shortcuts inside the app
- Two new buttons beside play skip back and forward. The step is yours: Settings → Playback → Skip step, 5, 10, 15 seconds or any number from 1 to 600. The same step is used by J and L.
- Settings → Shortcuts is now an editor. Click an action, press the new key, done, no restart and no file to open. A key already used elsewhere moves over and the page tells you, Esc cancels, Delete clears, and Reset all returns to the defaults. Actions without a key (like Next file) are listed too. The file option is still there, labelled advanced.

## 0.2.2 — arrow keys that mean the same everywhere, remembered mute
- Left and Right arrows now go to the previous and next file for every kind of media: video, music, GIF and pictures. Holding the key flips quickly through a folder. Seeking moves to Ctrl+Left / Ctrl+Right (small step), Shift+Left / Shift+Right (large step) and J / L (10 s). If you have your own keymap.json, it still wins.
- New setting, Settings → Playback → "Remember mute" (on by default): if you quit muted, kinoz starts muted next time. Clean identity resets it.
- Pictures no longer show sound things: no speaker icon on the playing row in the queue, Up and Down do nothing to the volume, and M, Equalizer, speed and similar commands are left out of the palette and menus where they make no sense.

## 0.2.1 — easier to use, private on request, ready for macOS and Linux
**Easy to use**
- Settings and the "⋯" menu are always in the title bar, including on the empty first screen. Settings has a real gear icon.
- Every icon has a short label with its shortcut after a brief hover (Windows, macOS and Linux key names are shown natively).
- The controls fade out after 2 seconds of stillness while playing, leaving the plain picture, like the Windows 11 media player. The library hides with them (switch off under Settings → Playback) and returns when you touch the left edge.
- The empty screen offers "Make kinoz your default".

**Privacy**
- New Settings → Privacy page: Private mode, Forget on exit, Clean identity, one button per kind of history, "Forget this file", and `kinoz --wipe`. History stays on by default.

**macOS and Linux**
- macOS: opening files from Finder and "Open With", a proper app icon and document types, traffic-light window buttons, ⌘ ⌥ ⇧ shortcut labels, Now Playing and media keys.
- Linux: a fuller desktop entry (file types, keywords, "New window"), "Make kinoz your default" works from an AppImage, and MPRIS for media keys and the desktop's now-playing card.
- A larger, clearer README banner.
- CI runs the self-test on macOS and Linux as an informational step.
- Fixes found by those runs: the playback engine could refuse to start under a locale that writes decimals with a comma, and files would not open at all with libmpv older than 0.38 (Ubuntu 22.04 ships 0.34).

## 0.2.0 — first public release
Everything from 0.1.1 to 0.1.4 (setup with Doctor, fast skimming, Music and playlists, media overlay, updates that finish the job) plus:
- Licensing and credit made airtight: the fonts' OFL license texts now ship next to the fonts, `THIRD_PARTY_NOTICES.md` lists exact versions and where each component's source is (with a written source offer), every source file carries a copyright and SPDX line, README explains the credit in plain words.
- Windows hardening: Control Flow Guard, high-entropy ASLR and DEP are on, and libraries load only from kinoz's folder and System32.
- README: a "Make kinoz your default player" section for each system, an honest comparison with the built-in players, and an up-to-date status. `docs/KNOWN_ISSUES.md` and `SECURITY.md` brought up to date.

## 0.1.4 — updates that finish the job, audit fixes
**Updates that finish the job**
- Hit "Update" and a real progress bar shows the background download; the file is verified (SHA-256) and kinoz asks **Restart now / Later**.
- Choose Later (or ignore it) and the verified update installs by itself the next time kinoz starts. It rechecks the file's checksum first, gives up after two attempts so it can never loop, and tells you if it couldn't.
- A failed update reopens the previous working version instead of leaving you without a player.
- **Settings → About → Updates**: Automatic (default: download quietly, ask to restart), Notify me, or Off. "Download page" and "Direct download" buttons are always there for doing it yourself.
- Opting out (Off) cancels any staged update. A background download never interrupts a playing video; it shows a small notice instead.

**Audit fixes**
- The Music list no longer jumps back to the top every half second while tags are still being read.
- Playlist files can no longer point at network paths (`\server\share`): checking such a file makes Windows sign in to that server, which could leak the user's login hash. Local files only.
- With Automatic updates and kinoz left open for days, the daily check no longer downloads an already staged update again.

## 0.1.3 — fresh visuals and release checks
- Every screenshot and the README banner are regenerated from the current build (library marks, Music, playlists, queue, all setup pages, Settings), using generated demo media. README updated for skimming, music, playlists, the media overlay, setup and the new shortcuts.
- Releasing now always refreshes the visuals: `scripts/refresh-visuals.ps1`, `scripts/make-hero.ps1` (run by `scripts/release.ps1`), a checklist in docs/RELEASING.md, and a CI check that fails a release tag if the images did not change since the previous release.

## 0.1.2 — fast skimming, music library, playlists, media overlay
**Stability**
- Crash-loop protection: if kinoz ends abnormally twice in a row (crash, driver reset, power cut) it starts in safe mode: software decoding, no glass effect, taskbar-friendly fullscreen, with a notice. Settings can switch it all back.
- Default decoding is "Auto": every file starts in software; only 1440p and larger video uses the GPU.

**Music, playlists and the Windows media overlay**
- New **Music** tab in the sidebar: Artists, Albums, Songs and Playlists, drilling down from artist to album to track. Tags (title, artist, album, track, length) are read once in the background from the folders in your library, cached in `data/music.json`, and updated as files change.
- **Saved playlists** are plain `.m3u8` files in `data/playlists`. Save the queue from the Queue tab, the Playlists list or `Ctrl+K` ("Save the queue as a playlist"); rename or delete from inside a playlist. `.m3u`, `.m3u8` and `.pls` files open as a queue (drop one on the window or open it).
- **Windows media overlay (SMTC)**: the now-playing card in the volume flyout and on the lock screen shows the title, artist and progress, with working play, pause, next, previous, stop and seeking.

**Fast skimming (built in, always on)**
- Clicking through files or spamming Next opens only the last file (150 clicks measured: 2 files opened, UI never frozen more than 25 ms). The next file's head and tail are pre-read so it opens faster.
- Hover preview on the seek bar is served from a frame strip built in the background (coarse first), then replaced by the exact frame.
- `1`-`9` jump to 10%-90% of a video or track, `0` back to the start. `Y` keeps a file, `N` marks it to reject, `U` jumps to the next file you haven't seen, `Delete` moves the current file to the Recycle Bin after a confirmation. Palette: "Delete all rejected files...".
- The library and queue show keep / reject badges, a watched-progress bar and an unseen dot. Sort menu: Show everything / not seen yet / kept / marked to reject.
- Video decoding "Auto" starts every file in software (about 30% faster click to picture) and switches 1440p and larger to the GPU; GPU and CPU-only are still options.
- Controls fade after 2 s of no pointer activity (setting: 2 s / 3 s / 5 s / never).
- Settings are written by a background thread, never on the UI thread.
- `kinoz --bench <video>` measures all of this and checks it against budgets (docs/PERFORMANCE.md).

**Fullscreen**
- Entering fullscreen from a maximised window no longer plays the restore animation first (the blink); leaving goes straight back to maximised.
- Rapid fullscreen toggles (double-click, F-F) are ignored for 350 ms.
- Unplugging or adding a monitor while fullscreen re-fits the window; leaving fullscreen can't put the window off-screen.

- Uninstall is one click inside kinoz: Settings → General → Uninstall… (Windows) or `Ctrl+K` → "Uninstall kinoz…". Opens the same Remove screen with the delete-all-data switch.

## 0.1.1 — custom setup, Doctor, default player

**Setup**
- Custom setup window drawn by the app itself (Install, Update/Reinstall, Repair, Remove), light and dark.
- Setup files are verified against a SHA-256 manifest; copy keeps the old files aside and rolls back on any failure; checks free space and refuses system folders. Log at `%TEMP%\kinoz-setup.log`.
- Built-in Doctor (`kinoz.exe --doctor`, also in the command palette): verifies program files, runtime, shortcut, Apps entry, right-click entries, data folder, settings files, disk space, and fixes what it can.
- Remove with one switch to delete all data too (settings, resume points, thumbnails, logs, exported frames). Your own media is never touched. Silent flags: `--uninstall --silent [--delete-data]`.

**Default player**
- Settings → Default player, the palette command "Make kinoz my default player", and a button on setup's last page. On Windows kinoz is registered under Settings → Default apps and its page opens there; Linux uses `xdg-mime`; macOS shows the Get Info steps.
- `` ` `` (backtick) toggles the library sidebar, as well as `Tab`.

**Motion**
- Apple's standard easing curve on sheets, menus, the sidebar and the side panel (longer, softer landings); switches use a springy knob that stretches as it travels; segmented controls glide their selection pill; buttons shrink slightly while pressed. All of it is off with Animations → Off.

**Fixes**
- Closing kinoz no longer ends with a crash inside libmpv (the video widget is now freed before the player core).
- Setup only ever removes what it installed: files listed in its manifest (plus `data` if you chose to delete data). A folder without kinoz's file list is refused, and unrelated files in a shared folder are left alone.

## 0.1.0 — first public build
First version. Windows build is the one that has been run and tested; the macOS and Linux builds are produced by CI and have **not** been tested by hand yet (see [docs/KNOWN_ISSUES.md](docs/KNOWN_ISSUES.md)).

**Playback**
- Plays video, audio, images and animated GIFs in one window (libmpv + FFmpeg, no codec packs).
- Speed 0.25×–4× with pitch correction, frame step, resume position per file, subtitle and audio-track menus, subtitle delay and size.
- Picture adjust (brightness, contrast, saturation, gamma, hue), 10-band equalizer with presets, loudness normalizer, output-device picker.
- Images and GIFs: zoom, pan, rotate, browse a folder with the arrow keys.

**Library**
- Sidebar with your folders, thumbnails, list/grid view, type filter, search, sort, and a drag-reorderable queue.
- `Ctrl+K` command palette that searches your library and every command.
- Seek-bar hover shows a frame preview.

**Interface**
- Fully custom: no OS title bar, menus or dialogs. Light and dark theme (follows the system or manual).
- Glass control bar with a blurred backdrop; liquid-metal accents.
- Mini always-on-top player, fullscreen, "Safe fullscreen" option.
- Windows Media Player-style keyboard shortcuts, editable in `keymap.json`.

**Tools**
- Annotate a frame or image (pen, highlighter, arrow, shapes, text) and export a full-resolution PNG, or copy it.

**Settings and polish**
- Settings: General (theme, six accent colours, animations System/On/Off, glass, density, hardware decoding, safe fullscreen), Playback (resume, autoplay, queue folder, normalize, starting speed, seek steps, volume step, controls auto-hide, slideshow), Shortcuts (every key and mouse action, with a keymap.json editor), Info (system, graphics, engine, current file, formats, storage, copy diagnostics), About, Legal.
- A-B loop, sleep timer, aspect ratio, audio and subtitle sync, show in folder, copy path.
- Open/close fades and soft menu animations (all removed when animations are off).
- 4K and 8K handling: larger read-ahead for big frames and high-quality downscaling.
- Hardening: no external tools or scripts, no playlist references, crash dumps for diagnosis.

**Everyday**
- Several independent windows (`Ctrl+N`); a minimized video keeps playing sound without decoding the picture.
- Errors are shown plainly; a broken file is skipped instead of stopping the queue.
- Auto-updater (GitHub Releases, SHA-256 verified, can be switched off).
- Free software under GPLv3 with author credit ([ADDITIONAL_TERMS.md](ADDITIONAL_TERMS.md)).
