#========================================================================================
# Datei:        Video.ps1 (wird von profile.ps1 aus $mdsRepos/Mds/Profile dot-gesourct)
# Beschreibung: KVM-Ersatz fuer die beiden LG Ultra HD: per DDC/CI zwischen LUNA (USB-C)
#               und MARS (DisplayPort 1) umschalten. Stand und offene Punkte: Video.md
#
# Version  Datum       Wer          Was
# 1.0.0    2026-12-16  Hubi/Claude  Set-Video, Get-Video (bis dahin in profile.ps1)
# 1.1.0    2026-12-17  Hubi/Claude  Set-Video prueft vorher per ping, ob der andere Rechner laeuft (-Force);
#                                   als eigene Datei aus profile.ps1 ausgelagert
#
# Oeffentlich: Set-Video, Get-Video
#========================================================================================

# 2026-12-16 Hubi/Claude: KVM-Ersatz fuer die LG-Monitore. Die LG Ultra HD schalten nur ueber
# ihren eigenen Code 0xF4 (m1ddc: input-alt); ueber 0x60 melden sie Eingang 0 und springen zurueck.

# [intern] DDC/CI unter Windows (dxva2.dll), wird einmal je Sitzung uebersetzt.
# Monitore sind 1-basiert durchnummeriert in der Reihenfolge von EnumDisplayMonitors.
function Initialize-MdsVideo {
    if ('MdsVideo' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class MdsVideo
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct PHYSICAL_MONITOR
    {
        public IntPtr hPhysicalMonitor;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string szPhysicalMonitorDescription;
    }

    delegate bool MonitorEnumProc(IntPtr hMonitor, IntPtr hdc, IntPtr lprc, IntPtr data);

    [DllImport("user32.dll")]
    static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonitorEnumProc proc, IntPtr data);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, out uint count);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, uint count, [Out] PHYSICAL_MONITOR[] monitors);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool SetVCPFeature(IntPtr hMonitor, byte code, uint value);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool GetVCPFeatureAndVCPFeatureReply(IntPtr hMonitor, byte code, IntPtr type, out uint current, out uint maximum);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool DestroyPhysicalMonitors(uint count, PHYSICAL_MONITOR[] monitors);

    // Ruft action(Nummer, Monitor) fuer alle (oder ausgewaehlte, 1-basiert) physischen Monitore auf
    static void ForEach(int[] only, Action<int, PHYSICAL_MONITOR> action)
    {
        int index = 0;
        MonitorEnumProc cb = (h, dc, r, d) =>
        {
            uint n;
            if (GetNumberOfPhysicalMonitorsFromHMONITOR(h, out n) && n > 0)
            {
                var arr = new PHYSICAL_MONITOR[n];
                if (GetPhysicalMonitorsFromHMONITOR(h, n, arr))
                {
                    foreach (var m in arr)
                    {
                        index++;
                        if (only != null && only.Length > 0 && Array.IndexOf(only, index) < 0) continue;
                        action(index, m);
                    }
                    DestroyPhysicalMonitors(n, arr);
                }
            }
            return true;
        };
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, cb, IntPtr.Zero);
        GC.KeepAlive(cb);
    }

    // Setzt einen VCP-Code; Ergebnis je Monitor "[n] Name: OK" oder "... Fehler <Win32>"
    public static string[] Set(byte code, uint value, int[] only)
    {
        var results = new List<string>();
        ForEach(only, (i, m) =>
        {
            bool ok = SetVCPFeature(m.hPhysicalMonitor, code, value);
            results.Add(string.Format("[{0}] {1}: {2}", i, m.szPhysicalMonitorDescription,
                ok ? "OK" : "Fehler " + Marshal.GetLastWin32Error()));
        });
        return results.ToArray();
    }

    // Liest VCP-Codes; Ergebnis je Monitor "[n] Name:  0x10=aktuell/max  0x60=...  0xF4=Fehler <Win32>"
    public static string[] Get(byte[] codes, int[] only)
    {
        var results = new List<string>();
        ForEach(only, (i, m) =>
        {
            var s = string.Format("[{0}] {1}:", i, m.szPhysicalMonitorDescription);
            foreach (var c in codes)
            {
                uint cur, max;
                s += GetVCPFeatureAndVCPFeatureReply(m.hPhysicalMonitor, c, IntPtr.Zero, out cur, out max)
                    ? string.Format("  0x{0:X2}={1}/{2}", c, cur, max)
                    : string.Format("  0x{0:X2}=Fehler {1}", c, Marshal.GetLastWin32Error());
            }
            results.Add(s);
        });
        return results.ToArray();
    }
}
'@
}

function Set-Video {
    <#
    .SYNOPSIS
        Schaltet die LG-Monitore auf den jeweils anderen Rechner um.
    .DESCRIPTION
        Prämisse: Jeder Rechner schaltet nur von sich weg.
          LUNA (macOS, USB-C)         -> DisplayPort (MARS)   über m1ddc
          MARS (Windows, DisplayPort) -> USB-C (LUNA)         über dxva2.dll (DDC/CI)
        Standard ist der LG-Code 0xF4: DP 1 = 208 (getestet auf LUNA), USB-C = 210.
        Mit -Code 0x60 (MCCS Input Source): DP 1 = 15, USB-C = 27.
        Zur Fehlersuche: Get-Video.
    .PARAMETER Value
        Überschreibt den Eingangswert (zum Testen).
    .PARAMETER Code
        VCP-Code: 0xF4 (LG, Standard) oder 0x60 (MCCS).
    .PARAMETER Display
        Nur bestimmte Monitore umschalten (1-basiert). Standard: alle.
    .PARAMETER Force
        Ohne vorherige Prüfung, ob der andere Rechner erreichbar ist.
    .NOTES
        Der Monitor schaltet nur um, wenn auf dem Zieleingang ein Bild ankommt. Ein gesperrter
        Windows-Rechner schaltet seine Monitorausgabe nach kurzer Zeit ab: dann passiert nichts.
    .EXAMPLE
        Set-Video
    .EXAMPLE
        Set-Video -Display 2               # nur Monitor 2 (zum Testen)
    .EXAMPLE
        Set-Video -Code 0x60 -Display 2    # auf MARS: USB-C über MCCS-Code (27) testen
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [int]   $Value,
        [ValidateSet(0xF4, 0x60)]
        [int]   $Code = 0xF4,
        [int[]] $Display,
        [switch] $Force
    )

    # 2026-12-17 Hubi/Claude: Nur umschalten, wenn der andere Rechner laeuft - sonst sitzt man vor schwarzen Monitoren
    $ziel = if ($IsMacOS) { 'MARS' } else { 'LUNA' }
    if (-not $Force -and -not $WhatIfPreference -and
        -not (Test-Connection $ziel -Count 1 -TimeoutSeconds 1 -Quiet -ErrorAction SilentlyContinue)) {
        Write-Warning "$ziel ist nicht erreichbar - nicht umgeschaltet (trotzdem: -Force)."
        return
    }

    # Eingangswerte je Code
    $InputDisplayPort = if ($Code -eq 0xF4) { 208 } else { 15 }   # 208 getestet auf LUNA
    $InputUsbC        = if ($Code -eq 0xF4) { 210 } else { 27 }   # noch zu bestätigen auf MARS

    if ($IsMacOS) {
        $target  = if ($PSBoundParameters.ContainsKey('Value')) { $Value } else { $InputDisplayPort }
        $control = if ($Code -eq 0xF4) { 'input-alt' } else { 'input' }

        $m1ddc = Get-Command m1ddc -ErrorAction SilentlyContinue
        if (-not $m1ddc) { throw "m1ddc nicht gefunden. Installieren mit: brew install m1ddc" }

        # Ausgabe: "[1] LG Ultra HD (UUID)"
        $ids = & m1ddc display list |
            ForEach-Object { if ($_ -match '^\[(\d+)\]') { [int]$Matches[1] } }
        if ($Display) { $ids = $ids | Where-Object { $_ -in $Display } }
        if (-not $ids) { Write-Warning "Keine Monitore gefunden."; return }

        $count = 0
        foreach ($id in $ids) {
            if ($PSCmdlet.ShouldProcess("Monitor $id", "Eingang auf $target setzen")) {
                & m1ddc display $id set $control $target | Out-Null
                Write-Verbose "Monitor $id -> $target"
                $count++
            }
        }
        # bei -WhatIf keine Erfolgsmeldung
        if ($count) {
            Write-Host "LUNA: $count Monitor(e) auf DisplayPort (MARS) umgeschaltet (Wert $target)."
            Write-Host "Keine Reaktion? MARS gibt kein Bild aus (Sperrbildschirm/Bildschirm aus) - dort Taste drücken."
        }
    }
    elseif ($IsWindows) {
        $target = if ($PSBoundParameters.ContainsKey('Value')) { $Value } else { $InputUsbC }
        Initialize-MdsVideo

        if ($PSCmdlet.ShouldProcess("Monitore", "Eingang auf $target setzen")) {
            $res = [MdsVideo]::Set([byte]$Code, [uint32]$target, [int[]]$Display)
            $res | ForEach-Object { Write-Verbose $_ }
            if (-not $res) { Write-Warning "Keine Monitore über DDC/CI gefunden."; return }
            if ($res | Where-Object { $_ -match 'Fehler' }) { $res | Write-Warning }
            Write-Host "MARS: $($res.Count) Monitor(e) auf USB-C (LUNA) umgeschaltet (Wert $target)."
        }
    }
    else {
        throw "Set-Video unterstützt nur macOS (LUNA) und Windows (MARS)."
    }
}

# 2026-12-16 Hubi/Claude: Fehlersuche fuer Set-Video, liest nur (schaltet nichts um)
function Get-Video {
    <#
    .SYNOPSIS
        Zeigt je Monitor Helligkeit (0x10), Eingang MCCS (0x60) und Eingang LG (0xF4) als aktuell/max.
    .DESCRIPTION
        macOS über m1ddc (luminance, input, input-alt), Windows über dxva2.dll.
        "Fehler" bei 0x10 heißt: DDC/CI erreicht den Monitor gar nicht (Monitormenü, Grafiktreiber).
        Nicht über die Remote-Shell (mars@) aufrufen: der Dienst sieht die Monitore nicht.
    .PARAMETER Display
        Nur bestimmte Monitore (1-basiert). Standard: alle.
    .EXAMPLE
        Get-Video
    #>
    [CmdletBinding()]
    param([int[]] $Display)

    if ($IsMacOS) {
        if (-not (Get-Command m1ddc -ErrorAction SilentlyContinue)) { throw "m1ddc nicht gefunden. Installieren mit: brew install m1ddc" }
        foreach ($zeile in & m1ddc display list) {
            if ($zeile -notmatch '^\[(\d+)\]\s*(.*?)\s*(\(|$)') { continue }
            $id = [int]$Matches[1]
            if ($Display -and $id -notin $Display) { continue }
            $s = "[$id] $($Matches[2]):"
            foreach ($c in @(@('0x10', 'luminance'), @('0x60', 'input'), @('0xF4', 'input-alt'))) {
                $cur = & m1ddc display $id get $c[1] 2>&1; $ok = $LASTEXITCODE -eq 0
                $max = & m1ddc display $id max $c[1] 2>&1; if ($LASTEXITCODE -ne 0) { $max = '?' }
                $s += if ($ok) { "  $($c[0])=$cur/$max" } else { "  $($c[0])=Fehler" }
            }
            $s
        }
    }
    elseif ($IsWindows) {
        Initialize-MdsVideo
        $res = [MdsVideo]::Get([byte[]](0x10, 0x60, 0xF4), [int[]]$Display)
        if (-not $res) { Write-Warning "Keine Monitore über DDC/CI gefunden (Remote-Shell? Dann direkt auf dem Desktop aufrufen)." }
        $res
    }
    else {
        throw "Get-Video unterstützt nur macOS (LUNA) und Windows (MARS)."
    }
}
