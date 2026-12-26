# Universal Game Mode

A small "before gaming" script for Windows 10 and 11. It closes background apps, switches to the High performance power plan and pauses a few background services. When you finish playing, it puts the plan and services back.

It is plain PowerShell, with nothing to install and nothing running in the background.

> **v0.9 beta:** tested on one Windows 10 PC so far. Not yet tested on Windows 11 or laptops.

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

It does not touch games, anti-cheat software, drivers, Windows Defender or the registry.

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
