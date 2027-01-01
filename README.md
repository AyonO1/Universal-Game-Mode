# Universal Game Mode

A small "before gaming" script for Windows 10 and 11. It closes background apps, switches to the High performance power plan and pauses a few background services. When you finish playing, it puts the plan and services back.

It is plain PowerShell, with nothing to install and nothing running in the background.

> **v0.9.3 beta:** tested on one Windows 10 PC so far. Not yet tested on Windows 11 or laptops.

## How to use

1. Click **Code > Download ZIP** and extract it.
2. Run **`Preview.cmd`** to see what it would do. This changes nothing.
3. Run **`Start.cmd`** before you play. Save your work first.
4. Run **`Restore.cmd`** when you finish.

Windows asks for administrator permission only to pause or start services. If you click No, the rest still works.

SmartScreen may warn you because the files came from the internet. Read the script before you run it. It is one file: `GameMode.ps1`.

## What it changes

| Step | Start | Restore |
|---|---|---|
| Apps | Lists the running apps from `config.json`, asks you, then closes them | Not reopened |
| Power plan | Switches to High performance (skipped on battery) | Returns to your previous plan |
| Services | Pauses Windows Search and Delivery Optimization | Starts the ones it paused |
| Raw Accel (optional) | Applies your gaming profile | Applies your normal Raw Accel settings |

It does not touch games, anti-cheat software, Windows Defender or the registry. It installs no drivers. If you set up the optional Raw Accel step, it loads settings into the Raw Accel driver you already have.

If you restart without running Restore, paused services return to their normal startup behaviour, but the power plan stays on High performance. Run `Restore.cmd` to put it back.

## Will it give me more FPS?

It depends on your PC. It can help when background apps are using a lot of CPU, RAM or internet. If your PC is already idle while you play, expect little or no difference. It cannot fix overheating or replace a hardware upgrade.

## Settings

Edit `config.json` in Notepad.

| Setting | Meaning |
|---|---|
| `highPerformancePlan` | `true` or `false` |
| `pauseServices` | Any of `WSearch`, `DoSvc`, `Spooler` (printing). Other names are ignored |
| `pauseWindowsUpdate` | `false` by default. If `true`, it is still skipped while an update is installing or waiting for a restart |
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

[Raw Accel](https://github.com/RawAccelOfficial/rawaccel) is a separate mouse acceleration driver by other developers. It is not included here, and Game Mode works without it. If you do not use mouse acceleration, skip this section.

If you already have Raw Accel 1.7 or newer, run **`RawAccel-Setup.cmd`**. The first `Start.cmd` also offers this. It asks for:

1. Your mouse DPI
2. Your game (Valorant, CS2 or Apex Legends, Overwatch 2, or another game)
3. Your in-game sensitivity

It works out how far you move the mouse for a full 360 turn and suggests a profile:

| 360 turn | Sens multiplier | Small, slow aim | Fast flicks |
|---|---|---|---|
| Under 25 cm (fast) | 0.70 | 30% slower | Up to 5% faster |
| 25 to 45 cm | 0.85 | 15% slower | Up to 28% faster |
| Over 45 cm (slow) | 1.00 | Same | Up to 50% faster |

These speeds are compared with not using Raw Accel.

The curve is Natural with Gain on and a limit of 1.5. The offset and decay rate are scaled to your DPI. You can type your own multiplier instead.

- This is a starting point, not a perfect setting. Aim is personal, so run the setup again to adjust it.
- Keep your DPI and in-game sensitivity the same after setup.
- If you already have your own Raw Accel settings, you can choose to keep them.
- Your Raw Accel `settings.json` is never edited. The gaming profile is saved separately.
- Check that your game or tournament allows mouse acceleration software.

## Processor limit

Some PCs have a power plan that limits the processor to 99%, which turns Turbo Boost off. `Start.cmd` warns you if it finds this. It does not change it, because some people set a limit on purpose to keep a laptop cool.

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
```

The previous settings are saved in `%LOCALAPPDATA%\UniversalGameMode\state.json` until you restore them.

## Licence

MIT. See [LICENSE](LICENSE).
