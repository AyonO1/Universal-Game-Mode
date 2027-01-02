<p align="center"><img src="assets/logo.png" width="96" alt=""></p>
<h1 align="center">Universal Game Mode</h1>
<p align="center">One button before you play. One button after.</p>
<p align="center"><a href="https://github.com/AyonO1/Universal-Game-Mode/releases"><b>Download</b></a></p>

![The Home page with Game Mode on](assets/screenshot-home.png)

A free app for Windows 10 and 11. It closes the background apps you choose, switches to the High performance power plan and pauses a few background services. When you finish playing, it puts the plan and services back.

- **Nothing to install.** Extract the ZIP and open it.
- **Nothing running while you play.** You can close the window after turning it on.
- **You stay in control.** It shows which apps it will close and asks first.
- **Open source.** No account, no ads and no tracking.

> **v0.11.0 beta:** tested on one Windows 10 PC so far. Not yet tested on Windows 11 or laptops.

## How to use

1. Open [Releases](https://github.com/AyonO1/Universal-Game-Mode/releases), download **Source code (zip)** from the newest version and extract it.
2. Open **`Game Mode.cmd`**. The first time, it offers to put a shortcut on your desktop.
3. **Before you play:** save your work and press the big button.
4. **After you play:** open it again and press the button once more.

To see what it would do without changing anything, choose **Settings > Preview changes**.

Windows asks for administrator permission only to pause or start services. If you click No, the rest still works.

SmartScreen may warn you because the files came from the internet and are not signed. You can read the code before you run it: `GameMode.ps1` makes the changes to your PC, and `GameMode.UI.ps1` is the window.

Prefer text? Use **Settings > Open text version**, or run `"Game Mode.cmd" text`.
## What it changes

| Step | Turn on | Turn off |
|---|---|---|
| Apps | Lists the running apps from `config.json`, asks you, then closes them | Not reopened |
| Power plan | Switches to High performance (skipped on battery) | Returns to your previous plan |
| Services | Pauses Windows Search and Delivery Optimization | Starts the ones it paused |
| Raw Accel (optional) | Applies your gaming profile | Applies your normal Raw Accel settings |

It does not touch games, anti-cheat software or Windows Defender. The optional Raw Accel step can install, update and load settings into the Raw Accel mouse driver. It installs nothing unless you say yes.

### How services stay paused

Windows and other apps can start a stopped service again. To prevent this, Game Mode sets Windows Search to **Disabled** while it is on. It does the same for the Print Spooler if you added it. Turning Game Mode off sets the original startup type back and starts the service.

If the PC restarts or loses power first, a one-time Windows task called `UniversalGameMode restore services` puts them back at the next start or sign-in, then deletes itself. It uses only Windows' own `sc.exe` and works even if you deleted this folder.

While Game Mode is on, searching for files may be slower or incomplete. To stop services without blocking them, turn off **Settings > Keep Windows Search paused**.

Delivery Optimization and the Windows Update services are only stopped, not blocked, so Windows can still start them. The app shows this when you open it and lets you pause them again.

Restarting the PC also ends Game Mode. Only the power plan stays on High performance. If that is left over, the app still says it is on, and turning it off puts your old plan back.
## Will it give me more FPS?

It depends on your PC. It can help when background apps are using a lot of CPU, RAM or internet. If your PC is already idle while you play, expect little or no difference. It cannot fix overheating or replace a hardware upgrade.

## Settings

Use the **Apps to close** and **Settings** pages for the common choices. For everything else, edit `config.json` in Notepad.

| Setting | Meaning |
|---|---|
| `highPerformancePlan` | `true` or `false` |
| `pauseServices` | Any of `WSearch`, `DoSvc`, `Spooler` (printing). Other names are ignored |
| `keepServicesPaused` | `true` by default. Blocks Windows Search and the Print Spooler from starting again while Game Mode is on |
| `pauseWindowsUpdate` | `false` by default. If `true`, it is still skipped while an update is installing or waiting for a restart |
| `checkRawAccelUpdates` | `true` by default. Only used if you set up Raw Accel |
| `launch` | Optional game to start afterwards: a program path or a link such as `steam://rungameid/730` |
| `launchArguments` | Optional arguments for `launch` |
| `apps` | The apps to close |

To add an app, find its process name in **Task Manager > Details** and leave out `.exe`:

```json
{ "name": "Discord", "processes": ["Discord"], "force": true }
```

- `"force": false` closes the app as if you clicked X, so it can still ask you to save.
- `"force": true` ends the app if it does not close. **Unsaved work in it is lost.**

In JSON, write `\\` for each `\` in a path, for example `"C:\\Games\\game.exe"`.

## Raw Accel (optional)

[Raw Accel](https://github.com/RawAccelOfficial/rawaccel) is a separate mouse acceleration driver by other developers. Game Mode works without it. If you do not want mouse acceleration, skip this section.

Open the **Mouse** page.

![The Mouse page](assets/screenshot-mouse.png)

- **Already have Raw Accel 1.7 or newer?** Setup looks for it on your PC.
- **Do not have it?** Press **Install Raw Accel**. The app downloads the official version from GitHub, checks it and opens its installer. Click Yes when Windows asks, press a key when the installer finishes, and restart the PC once. It goes in `%LOCALAPPDATA%\Programs\RawAccel`. To remove it, run `uninstaller.exe` there and restart. If you install it again later, the old folder is kept under another name.

Then it asks for:

1. Your mouse DPI
2. Your game: Valorant, CS2, Apex Legends, Overwatch 2, Marvel Rivals, Fortnite, Rainbow Six Siege, Call of Duty, or another game
3. Your in-game sensitivity

Everything else is worked out for you. It calculates how far you move the mouse for a full 360 turn and builds a curve from that. Examples for Valorant:

| 360 turn | Example | Slow aim | Fast flicks |
|---|---|---|---|
| 10 cm | 1600 DPI, 0.82 | 58% of normal speed | Up to 105% |
| 18 cm | 1600 DPI, 0.45 | 71% | Up to 105% |
| 30 cm | 800 DPI, 0.54 | 84% | Up to 123% |
| 50 cm | 800 DPI, 0.33 | 100% | Up to 143% |
| 80 cm | 400 DPI, 0.41 | 100% | Up to 160% |

"Normal speed" means without Raw Accel.

**Where the numbers come from**

- Typical turn distances: about 50 cm for Valorant and CS2 professionals, and about 37 cm for Apex Legends, calculated from published settings lists. Overwatch 2 and Marvel Rivals use 35 cm from weaker sources. The other games use 40 cm because no good data was found.
- A [study by NVIDIA Research](https://arxiv.org/abs/2203.12050) found that 0.45 to 1.8 degrees per mm generally works best, which is 20 to 80 cm for a full turn.
- How strongly the curve follows these numbers is this project's own choice. No study shows one best acceleration curve, so this is a sensible starting point and not a proven best setting.

**Good to know**

- The curve is Natural with Gain on, and it is scaled so it feels the same at any DPI.
- Keep your DPI and in-game sensitivity the same after setup.
- If you already have your own Raw Accel settings, you can choose to keep them. Your `settings.json` is never edited.
- For Rainbow Six Siege this assumes the default sensitivity multiplier (0.02).
- Check that your game or tournament allows mouse acceleration software.

### Raw Accel updates

If you set up Raw Accel, turning Game Mode off also checks the official Raw Accel page on GitHub for a newer version. You can also use **Settings > Update Raw Accel** at any time. It asks before it updates anything, and if you say no it does not ask again for that version.

If you agree, it:

1. Downloads the official ZIP and compares it with the checksum GitHub publishes.
2. Checks that the driver is signed by Microsoft.
3. Runs Raw Accel's own installer, only if the driver changed. You then need to restart the PC.
4. Replaces the program files in the same folder and keeps your settings.

Your old version is saved first. If a step fails, the program files are put back. The check contacts GitHub and sends no personal information. To turn it off, set `checkRawAccelUpdates` to `false`.

## Processor limit

Some PCs have a power plan that limits the processor to 99%, which turns Turbo Boost off. Game Mode warns you if it finds this. It does not change it, because some people set a limit on purpose to keep a laptop cool.

To remove the limit, open PowerShell as administrator and run these two lines. They change the plan that is active at that moment:

```powershell
powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMAX 100
powercfg /setactive SCHEME_CURRENT
```

Your processor may run warmer, so check its temperature afterwards. To undo it, run the same lines with your old number.

## Command line

```powershell
powershell -ExecutionPolicy Bypass -File .\GameMode.ps1 -Action Start -DryRun
powershell -ExecutionPolicy Bypass -File .\GameMode.ps1 -Action Start -Yes
powershell -ExecutionPolicy Bypass -File .\GameMode.ps1 -Action Restore
powershell -ExecutionPolicy Bypass -File .\GameMode.ps1 -Action Status
powershell -ExecutionPolicy Bypass -File .\GameMode.ps1 -Action UpdateRawAccel
```

The previous settings are saved in `%LOCALAPPDATA%\UniversalGameMode\state.json` until you restore them.

## Licence

MIT. See [LICENSE](LICENSE).
