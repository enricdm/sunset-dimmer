# sunset-dimmer

Gently dims your external monitor's **hardware brightness** every evening, from sunset down to zero at bedtime, on Windows. No app running in the background, no overlay: it talks to the monitor directly over **DDC/CI** (the same thing the buttons on the monitor do) from two Windows scheduled tasks.

## What it does

| When | Brightness |
|---|---|
| Daytime | Left alone — change it manually as you like |
| Sunset → `offTime` (default 22:00) | Ramps from `maxBrightness` down to 0, every 5 minutes |
| `offTime` → `morningTime` (default 06:00) | 0 |
| Sunrise (once a day, if the PC stayed on overnight) | Back to `maxBrightness` |
| Log in / wake from sleep in the daytime | Back to `maxBrightness` |

Sunrise and sunset are calculated locally from your coordinates (NOAA approximation), so the ramp follows the seasons automatically — long in winter, short in summer.

## Requirements

- Windows 10/11 with Windows PowerShell 5.1 (built in)
- An external monitor with **DDC/CI enabled** (usually on by default; check the monitor's OSD menu)

Laptop built-in screens don't support DDC/CI and are skipped. Some USB-C docks and KVM switches block DDC/CI.

## Install

```powershell
git clone https://github.com/enricdm/sunset-dimmer.git
cd sunset-dimmer
copy config.example.json config.json   # then edit it
.\install.ps1
```

No admin rights needed; the tasks run as your user, hidden.

## Configure

`config.json`:

| Key | Meaning |
|---|---|
| `latitude`, `longitude` | Your approximate location (longitude east is positive, west negative) |
| `maxBrightness` | Daytime brightness and ramp starting point (0–100) |
| `offTime` | When brightness reaches 0 (`HH:mm`) |
| `morningTime` | Before this time, waking the PC keeps brightness at 0 |

Changes take effect on the next run (within 5 minutes); no reinstall needed.

## Try it without touching the monitor

```powershell
.\dimmer.ps1 -DryRun
.\dimmer.ps1 -DryRun -At "2026-12-21 19:00"
.\dimmer.ps1 -Mode wake -DryRun -At "2026-06-21 07:30"
```

Every real change is logged to `dimmer.log`.

## Uninstall

```powershell
.\uninstall.ps1
```

## License

MIT
