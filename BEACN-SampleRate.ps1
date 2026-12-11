<#
.SYNOPSIS
    Set the sample rate of a BEACN Mic or BEACN Studio on Windows (for example to 48 kHz).

.DESCRIPTION
    BEACN's Windows driver supports more than one sample rate (48 kHz and 96 kHz on the
    BEACN Studio), but neither the BEACN app nor Windows Sound settings let you choose.
    This tool talks to BEACN's own installed driver API to read and change the rate.
    It does not modify the driver or the firmware.

    Run without parameters for a guided menu.

.PARAMETER Rate
    Apply this sample rate once, for example 48000.

.PARAMETER Install
    Apply -Rate now and automatically at every Windows sign-in and after waking from sleep.

.PARAMETER Uninstall
    Remove the automatic apply.

.PARAMETER Status
    Show devices, current and supported rates, and whether automatic apply is on.

.PARAMETER Background
    Used by the scheduled task: waits for the device, applies -Rate quietly and logs the result.

.EXAMPLE
    .\BEACN-SampleRate.ps1 -Rate 48000
.EXAMPLE
    .\BEACN-SampleRate.ps1 -Rate 48000 -Install
.EXAMPLE
    .\BEACN-SampleRate.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [int]$Rate = 0,
    [switch]$Install,
    [switch]$Uninstall,
    [switch]$Status,
    [switch]$Background
)

$ErrorActionPreference = 'Stop'
$ToolName    = 'BEACN Sample Rate'
$TaskName    = 'BEACN Sample Rate'
$InstallDir  = Join-Path $env:LOCALAPPDATA 'BEACN-SampleRate'
$LogFile     = Join-Path $InstallDir 'log.txt'
$DefaultRate = 48000
$Interactive = -not ($Rate -or $Install -or $Uninstall -or $Status -or $Background)

# The driver API DLL is 64-bit, so make sure we run in 64-bit PowerShell.
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $ps64 = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    $relaunch = @()
    foreach ($p in $PSBoundParameters.GetEnumerator()) {
        if ($p.Value -is [switch]) { if ($p.Value) { $relaunch += "-$($p.Key)" } }
        else { $relaunch += "-$($p.Key)"; $relaunch += "$($p.Value)" }
    }
    & $ps64 -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @relaunch
    exit $LASTEXITCODE
}

function Write-Log([string]$Message) {
    if (-not $Background) { return }
    try {
        New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
        Add-Content -Path $LogFile -Value ("{0:yyyy-MM-dd HH:mm:ss}  {1}" -f (Get-Date), $Message) -Encoding UTF8
        $lines = Get-Content $LogFile
        if ($lines.Count -gt 300) { $lines | Select-Object -Last 200 | Set-Content $LogFile -Encoding UTF8 }
    } catch { }
}

function Stop-WithError([string]$Message) {
    Write-Log "ERROR: $Message"
    if (-not $Background) { Write-Host ""; Write-Host "  $Message" -ForegroundColor Red }
    if ($Interactive) { Write-Host ""; Read-Host "  Press Enter to close" | Out-Null }
    exit 1
}

function Find-ApiDll {
    $roots = @("$env:ProgramFiles\BEACN", "${env:ProgramFiles(x86)}\BEACN") | Where-Object { $_ -and (Test-Path $_) }
    foreach ($root in $roots) {
        $dll = Get-ChildItem -Path $root -Recurse -Filter '*UsbAudioapi_x64.dll' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($dll) { return $dll.FullName }
    }
    return $null
}

function Initialize-Api {
    $dll = Find-ApiDll
    if (-not $dll) {
        Stop-WithError "Could not find BEACN's USB audio driver. Install the BEACN app (it includes the driver) and try again."
    }
    $source = @"
using System;
using System.Runtime.InteropServices;
public static class BeacnApi {
    const string Dll = @"$dll";
    [DllImport(Dll)] public static extern uint TUSBAUDIO_EnumerateDevices();
    [DllImport(Dll)] public static extern uint TUSBAUDIO_GetDeviceCount();
    [DllImport(Dll)] public static extern uint TUSBAUDIO_OpenDeviceByIndex(uint index, out IntPtr handle);
    [DllImport(Dll)] public static extern uint TUSBAUDIO_CloseDevice(IntPtr handle);
    [DllImport(Dll)] public static extern uint TUSBAUDIO_GetDeviceProperties(IntPtr handle, byte[] props);
    [DllImport(Dll)] public static extern uint TUSBAUDIO_GetSupportedSampleRates(IntPtr handle, uint max, uint[] rates, out uint count);
    [DllImport(Dll)] public static extern uint TUSBAUDIO_GetCurrentSampleRate(IntPtr handle, out uint rate);
    [DllImport(Dll)] public static extern uint TUSBAUDIO_SetSampleRate(IntPtr handle, uint rate);
    [DllImport(Dll)] public static extern IntPtr TUSBAUDIO_StatusCodeStringA(uint status);
    public static string StatusText(uint status) {
        IntPtr p = TUSBAUDIO_StatusCodeStringA(status);
        return p == IntPtr.Zero ? "" : Marshal.PtrToStringAnsi(p);
    }
}
"@
    Add-Type -TypeDefinition $source
}

function Get-Devices {
    $devices = @()
    [void][BeacnApi]::TUSBAUDIO_EnumerateDevices()
    $count = [BeacnApi]::TUSBAUDIO_GetDeviceCount()
    for ($i = 0; $i -lt $count; $i++) {
        $h = [IntPtr]::Zero
        if ([BeacnApi]::TUSBAUDIO_OpenDeviceByIndex($i, [ref]$h) -ne 0) { continue }
        try {
            $name = "BEACN device $($i + 1)"
            $props = New-Object byte[] 4096
            if ([BeacnApi]::TUSBAUDIO_GetDeviceProperties($h, $props) -eq 0) {
                # Layout: 3 x uint32 (VID, PID, revision), then serial, manufacturer and product as WCHAR[128] each.
                $product = [Text.Encoding]::Unicode.GetString($props, 12 + 256 + 256, 256).Split([char]0)[0]
                if ($product) { $name = $product }
            }
            $rates = New-Object uint32[] 32
            $n = [uint32]0
            [void][BeacnApi]::TUSBAUDIO_GetSupportedSampleRates($h, 32, $rates, [ref]$n)
            $cur = [uint32]0
            [void][BeacnApi]::TUSBAUDIO_GetCurrentSampleRate($h, [ref]$cur)
            $supported = @()
            if ($n -gt 0) { $supported = @($rates[0..($n - 1)] | ForEach-Object { [int]$_ }) }
            $devices += [pscustomobject]@{ Index = $i; Name = $name; Current = [int]$cur; Supported = $supported }
        } finally {
            [void][BeacnApi]::TUSBAUDIO_CloseDevice($h)
        }
    }
    return ,$devices
}

function Set-DeviceRate([int]$Index, [int]$NewRate) {
    $h = [IntPtr]::Zero
    $st = [BeacnApi]::TUSBAUDIO_OpenDeviceByIndex($Index, [ref]$h)
    if ($st -ne 0) { return "could not open device ($([BeacnApi]::StatusText($st)))" }
    try {
        $last = ''
        for ($try = 1; $try -le 5; $try++) {
            $st = [BeacnApi]::TUSBAUDIO_SetSampleRate($h, $NewRate)
            $cur = [uint32]0
            [void][BeacnApi]::TUSBAUDIO_GetCurrentSampleRate($h, [ref]$cur)
            if ($st -eq 0 -and $cur -eq $NewRate) { return $null }
            $last = if ($st -ne 0) { "{0} (0x{1:x8})" -f [BeacnApi]::StatusText($st), $st } else { "device still reports $cur Hz" }
            Start-Sleep -Seconds 2
        }
        return $last
    } finally {
        [void][BeacnApi]::TUSBAUDIO_CloseDevice($h)
    }
}

function Invoke-Apply([int]$NewRate) {
    $devices = Get-Devices
    if ($devices.Count -eq 0) { return "No BEACN device found. Check that it is plugged in." }
    $problems = @()
    foreach ($d in $devices) {
        if ($d.Supported -notcontains $NewRate) {
            $problems += "$($d.Name) does not support $NewRate Hz (supported: $($d.Supported -join ', ') Hz)."
            continue
        }
        if ($d.Current -eq $NewRate) {
            Write-Log "$($d.Name): already at $NewRate Hz"
            if (-not $Background) { Write-Host "  $($d.Name): already at $NewRate Hz" -ForegroundColor Green }
            continue
        }
        $err = Set-DeviceRate $d.Index $NewRate
        if ($err) {
            $problems += "$($d.Name): could not switch to $NewRate Hz: $err. Close apps that are using the device (Discord, OBS, games) and try again."
        } else {
            Write-Log "$($d.Name): $($d.Current) Hz -> $NewRate Hz"
            if (-not $Background) { Write-Host "  $($d.Name): $($d.Current) Hz -> $NewRate Hz" -ForegroundColor Green }
        }
    }
    if ($problems.Count) { return ($problems -join "`n  ") }
    return $null
}

function Get-AutoApply {
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if (-not $task) { return $null }
    $m = [regex]::Match(($task.Actions | Select-Object -First 1).Arguments, '-Rate\s+(\d+)')
    if ($m.Success) { return [int]$m.Groups[1].Value }
    return 0
}

function Install-AutoApply([int]$NewRate) {
    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    $target = Join-Path $InstallDir 'BEACN-SampleRate.ps1'
    if ($PSCommandPath -ne $target) { Copy-Item -Path $PSCommandPath -Destination $target -Force }

    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $taskArgs = "--headless `"$ps`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$target`" -Rate $NewRate -Background"
    $ps = Join-Path $env:SystemRoot 'System32\conhost.exe'
    $esc = { param($s) [Security.SecurityElement]::Escape($s) }
    $resumeQuery = "<QueryList><Query Id=`"0`" Path=`"System`"><Select Path=`"System`">*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]</Select></Query></QueryList>"

    $xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Sets BEACN Mic / BEACN Studio sample rate to $NewRate Hz at sign-in and after sleep. Installed by BEACN-SampleRate.ps1.</Description>
  </RegistrationInfo>
  <Triggers>
    <LogonTrigger>
      <Enabled>true</Enabled>
      <UserId>$(& $esc $user)</UserId>
      <Delay>PT15S</Delay>
    </LogonTrigger>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>$(& $esc $resumeQuery)</Subscription>
      <Delay>PT10S</Delay>
    </EventTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$(& $esc $user)</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <ExecutionTimeLimit>PT10M</ExecutionTimeLimit>
    <Enabled>true</Enabled>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>$(& $esc $ps)</Command>
      <Arguments>$(& $esc $taskArgs)</Arguments>
    </Exec>
  </Actions>
</Task>
"@
    Register-ScheduledTask -TaskName $TaskName -Xml $xml -Force | Out-Null
}

function Uninstall-AutoApply {
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    }
    if (Test-Path $InstallDir) { Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction SilentlyContinue }
}

function Show-Status {
    $devices = Get-Devices
    if ($devices.Count -eq 0) {
        Write-Host "  No BEACN device found. Check that it is plugged in." -ForegroundColor Yellow
    }
    foreach ($d in $devices) {
        Write-Host ("  Device:        {0}" -f $d.Name)
        Write-Host ("  Current rate:  {0} Hz" -f $d.Current) -ForegroundColor Cyan
        Write-Host ("  Supported:     {0} Hz" -f ($d.Supported -join ', '))
        Write-Host ""
    }
    $auto = Get-AutoApply
    if ($null -eq $auto) { Write-Host "  Auto-apply:    off" }
    else { Write-Host ("  Auto-apply:    on, {0} Hz at sign-in and after sleep" -f $auto) -ForegroundColor Green }
    return ,$devices
}

function Read-Rate($devices) {
    $rates = @($devices | ForEach-Object { $_.Supported } | Sort-Object -Unique)
    if ($rates.Count -eq 0) { return 0 }
    Write-Host ""
    Write-Host "  Which sample rate?"
    for ($i = 0; $i -lt $rates.Count; $i++) {
        $note = if ($rates[$i] -eq $DefaultRate) { "  (recommended: matches Discord, games and most apps)" } else { "" }
        Write-Host ("    [{0}] {1} Hz{2}" -f ($i + 1), $rates[$i], $note)
    }
    $pick = Read-Host "  Choose a number (Enter for 48000 Hz)"
    if ([string]::IsNullOrWhiteSpace($pick) -and ($rates -contains $DefaultRate)) { return $DefaultRate }
    $n = 0
    if ([int]::TryParse($pick, [ref]$n) -and $n -ge 1 -and $n -le $rates.Count) { return $rates[$n - 1] }
    Write-Host "  Not a valid choice." -ForegroundColor Yellow
    return 0
}

function Show-Menu {
    while ($true) {
        Clear-Host
        Write-Host ""
        Write-Host "  $ToolName" -ForegroundColor White
        Write-Host "  Set the sample rate of your BEACN Mic / BEACN Studio" -ForegroundColor DarkGray
        Write-Host "  -----------------------------------------------------" -ForegroundColor DarkGray
        Write-Host ""
        $devices = Show-Status
        $auto = Get-AutoApply
        Write-Host ""
        Write-Host "  [1] Set the sample rate once"
        Write-Host "  [2] Set it now and automatically at every Windows sign-in"
        if ($null -ne $auto) { Write-Host "  [3] Turn off automatic apply" }
        Write-Host "  [R] Refresh"
        Write-Host "  [Q] Quit"
        Write-Host ""
        $choice = "$(Read-Host '  Choose')".Trim().ToUpper()
        switch ($choice) {
            '1' {
                $r = Read-Rate $devices
                if ($r) {
                    Write-Host ""
                    $err = Invoke-Apply $r
                    if ($err) { Write-Host "  $err" -ForegroundColor Red }
                    else { Write-Host "  Done. Restart Discord or other apps that were open so they pick up the new rate." }
                    Write-Host ""; Read-Host "  Press Enter to continue" | Out-Null
                }
            }
            '2' {
                $r = Read-Rate $devices
                if ($r) {
                    Write-Host ""
                    $err = Invoke-Apply $r
                    if ($err) { Write-Host "  $err" -ForegroundColor Red }
                    try {
                        Install-AutoApply $r
                        Write-Host "  Automatic apply is on: $r Hz at every sign-in and after waking from sleep." -ForegroundColor Green
                        Write-Host "  A copy of this tool was saved to $InstallDir so you can delete the download." -ForegroundColor DarkGray
                    } catch {
                        Write-Host "  Could not create the scheduled task: $($_.Exception.Message)" -ForegroundColor Red
                    }
                    Write-Host ""; Read-Host "  Press Enter to continue" | Out-Null
                }
            }
            '3' {
                if ($null -ne $auto) {
                    Uninstall-AutoApply
                    Write-Host ""; Write-Host "  Automatic apply removed. The current rate stays as it is until the device resets." -ForegroundColor Green
                    Write-Host ""; Read-Host "  Press Enter to continue" | Out-Null
                }
            }
            'Q' { return }
            default { }
        }
    }
}

# ---- main ----

if ($Uninstall) {
    Uninstall-AutoApply
    Write-Host "  Automatic apply removed."
    exit 0
}

Initialize-Api

if ($Background) {
    if (-not $Rate) { $Rate = $DefaultRate }
    # At sign-in or resume the device can take a moment to show up.
    $deadline = (Get-Date).AddSeconds(120)
    while ((Get-Devices).Count -eq 0 -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 5 }
    $err = Invoke-Apply $Rate
    if ($err) { Write-Log "ERROR: $err" }
    # Check once more in case something switched it back right after startup.
    Start-Sleep -Seconds 45
    $err = Invoke-Apply $Rate
    if ($err) { Write-Log "ERROR: $err"; exit 1 }
    exit 0
}

if ($Interactive) { Show-Menu; exit 0 }

if ($Status) { Write-Host ""; Show-Status | Out-Null; exit 0 }

if (-not $Rate) { $Rate = $DefaultRate }
$err = Invoke-Apply $Rate
if ($err) { Stop-WithError $err }
if ($Install) {
    Install-AutoApply $Rate
    Write-Host "  Automatic apply is on: $Rate Hz at every sign-in and after waking from sleep."
}
exit 0
