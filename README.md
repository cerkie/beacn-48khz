# BEACN 48 kHz: set your BEACN Mic / BEACN Studio to 48000 Hz on Windows

Switch your **BEACN Studio** or **BEACN Mic** from **96 kHz** to **48 kHz (48000 Hz)** on Windows, fixing sample rate mismatch issues in Discord screen share, OBS and other apps.

The hardware already supports 48 kHz, it's just not exposed anywhere: Windows Sound settings only show 96000 Hz and the BEACN app has no sample rate option. This tool switches it to **48000 Hz** (or back to 96000 Hz) through BEACN's own installed driver, either once or automatically at every Windows sign-in. No driver replacement, no firmware flashing, no admin rights.

```
  Device:        BEACN Studio
  Current rate:  96000 Hz
  Supported:     48000, 96000 Hz
  Auto-apply:    off

  [1] Set the sample rate once
  [2] Set it now and automatically at every Windows sign-in
  [R] Refresh
  [Q] Quit
```

## Quick start

1. Download **BEACN-48kHz.zip** from the [latest release](../../releases/latest) and extract it.
2. Double-click **`Setup.cmd`**.
3. Choose **[1]** to switch to 48000 Hz once, or **[2]** to also keep it at 48000 Hz after every sign-in.
4. Restart Discord, OBS, or any app that was open.

If SmartScreen warns about `Setup.cmd`, choose **More info**, then **Run anyway**.

Option [2] creates a Task Scheduler task, **BEACN Sample Rate**, that sets the rate after sign-in and after waking from sleep, then exits. A PowerShell window may flash briefly when it runs. To remove it, choose [3] in the menu.

Command line: `BEACN-SampleRate.ps1 -Status`, `-Rate 48000`, `-Rate 48000 -Install`, `-Uninstall`.

## How it works

On Windows, BEACN devices use a USB audio driver licensed from Thesycon, installed with the BEACN app. It comes with an API DLL (`C:\Program Files\BEACN\Mic Device Driver\x64\BEACNUsbAudioapi_x64.dll`) that can list the device's supported sample rates and switch between them. The BEACN app just doesn't expose it. This script calls `TUSBAUDIO_GetSupportedSampleRates`, `TUSBAUDIO_GetCurrentSampleRate` and `TUSBAUDIO_SetSampleRate` from that DLL. It only offers rates the device itself reports. Nothing is patched, and setting 96000 again undoes it.

## Compatibility

| Device | Status |
|---|---|
| BEACN Studio | Tested on Windows 11, driver 6.16: 48000 and 96000 Hz |
| BEACN Mic | Should work (same driver), untested. Run `-Status` and please report back. |

## FAQ

**Does the EQ, compressor and noise suppression still work at 48 kHz?** Yes. Recordings with the same profile at 96 and 48 kHz measured the same.

**Will the BEACN app switch it back?** Not in testing. If anything does, auto-apply fixes it at the next sign-in or wake.

**The rate change fails.** Close apps using the device (Discord, OBS, games, browsers) and try again.

## Disclaimer

Unofficial community tool, not affiliated with or endorsed by BEACN. Use at your own risk. [MIT license](LICENSE).
