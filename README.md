# BEACN 48 kHz: set your BEACN Mic / BEACN Studio to 48000 Hz on Windows

Stuck at **96 kHz (96000 Hz)** with your **BEACN Studio** or **BEACN Mic** on Windows? Windows Sound settings only show 96000 Hz, the BEACN app has no sample rate option, and Discord screen share audio, OBS, or games misbehave because of it?

The hardware already supports 48 kHz. It's just not exposed anywhere. This small tool switches it to **48000 Hz** (or back to 96000 Hz) through BEACN's own installed driver. You can apply it once, or have it apply automatically at every Windows sign-in.

- No driver replacement, no firmware flashing, no admin rights needed
- Guided menu: double-click and pick an option
- Optional auto-apply at sign-in and after waking from sleep
- One PowerShell script you can read in a few minutes

```
  BEACN Sample Rate
  Set the sample rate of your BEACN Mic / BEACN Studio
  -----------------------------------------------------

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

1. Download this repository: green **Code** button, then **Download ZIP**. Extract it anywhere.
2. Double-click **`Setup.cmd`**.
3. Choose **[1]** to switch to 48000 Hz once, or **[2]** to switch now and keep it at 48000 Hz after every sign-in.
4. Restart Discord, OBS, or any app that was open, so they pick up the new rate.

If Windows SmartScreen warns about `Setup.cmd`, choose **More info**, then **Run anyway**. Or right-click the extracted files, open **Properties**, and tick **Unblock**.

## Command line

```powershell
# Show device, current rate, supported rates, and auto-apply status
.\BEACN-SampleRate.ps1 -Status

# Set 48000 Hz once
.\BEACN-SampleRate.ps1 -Rate 48000

# Set 48000 Hz now and at every sign-in / after sleep
.\BEACN-SampleRate.ps1 -Rate 48000 -Install

# Remove auto-apply
.\BEACN-SampleRate.ps1 -Uninstall

# Go back to 96000 Hz
.\BEACN-SampleRate.ps1 -Rate 96000
```

If PowerShell refuses to run scripts, use:

```powershell
powershell -ExecutionPolicy Bypass -File .\BEACN-SampleRate.ps1 -Rate 48000
```

## Auto-apply at sign-in

Option **[2]** (or `-Install`) does the following:

- Copies the script to `%LOCALAPPDATA%\BEACN-SampleRate\`, so you can delete the download afterwards
- Creates a Task Scheduler task named **BEACN Sample Rate** for your user, which runs:
  - 15 seconds after you sign in
  - 10 seconds after Windows wakes from sleep
- The task waits for the device to appear (up to 2 minutes), sets the rate, checks once more 45 seconds later, and then exits. It doesn't keep running in the background.
- Results are logged to `%LOCALAPPDATA%\BEACN-SampleRate\log.txt`

A PowerShell window may flash briefly when the task runs. To remove auto-apply, choose **[3]** in the menu or run `-Uninstall`. That deletes the task and the copied files.

## How it works

On Windows, BEACN devices use a USB audio driver licensed from Thesycon (installed with the BEACN app as `BEACNUsbAudio`). That driver comes with an API DLL, `BEACNUsbAudioapi_x64.dll` in `C:\Program Files\BEACN\Mic Device Driver\x64\`, which can list the sample rates the device supports and switch between them. The BEACN app doesn't expose the setting, and Thesycon's usual control panel isn't shipped, but the API is there.

This script loads that DLL and calls:

- `TUSBAUDIO_GetSupportedSampleRates`: what the device supports (48000 and 96000 on a BEACN Studio)
- `TUSBAUDIO_GetCurrentSampleRate`
- `TUSBAUDIO_SetSampleRate`

Nothing is patched or replaced. To undo the change, set the rate back to 96000.

## Compatibility

| Device | Status |
|---|---|
| BEACN Studio | Tested: 48000 and 96000 Hz supported, switching works |
| BEACN Mic | Should work: uses the same driver. Run `-Status` to see the supported rates. Reports welcome. |

Tested on Windows 11 with BEACN driver 6.16 and Windows PowerShell 5.1. The script only offers rates the device itself reports, so it won't set anything the hardware can't do.

## FAQ

**Does the BEACN app's processing (EQ, compressor, noise suppression) still work at 48 kHz?**
Yes. On a BEACN Studio I recorded the same text at 96 kHz and at 48 kHz with the same profile. The frequency balance and loudness matched within normal take-to-take variation, so the on-device processing behaves the same.

**Will the BEACN app switch it back to 96 kHz?**
In my testing, opening the BEACN app and loading profiles did not change the rate. If anything resets it, auto-apply puts it back at the next sign-in or wake from sleep, or you can run the tool again.

**The rate change fails.**
The driver may refuse while apps are actively streaming audio. Close Discord, OBS, games, and browsers that use the mic or headphones, then try again.

**Why would I want 48 kHz?**
Discord, most games, and most streaming setups run at 48 kHz. When the device runs at 96 kHz, Windows has to resample everything, and some apps (Discord screen share in particular) handle that poorly.

## Disclaimer

This is an unofficial community tool, not affiliated with or endorsed by BEACN. It uses the driver BEACN installs and only calls documented driver functions. Use at your own risk.

## License

[MIT](LICENSE)
