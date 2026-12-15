#Requires -Version 7.6
<#
.SYNOPSIS
    Traegt die Server von woy Systems in die hosts-Datei dieses Rechners ein (run hosts).

.DESCRIPTION
    Globales run-Skript aus Mds/scripts, gilt von ueberall:
      1. Liest die hosts-Datei (Windows: C:\Windows\System32\drivers\etc\hosts, macOS: /etc/hosts).
      2. Je Eintrag aus -Eintraege: fehlt der Name, wird "Adresse Name" angehaengt; steht der Name mit einer
         anderen Adresse da, wird die Zeile ersetzt; stimmt er schon, bleibt alles, wie es ist.
      3. Geschrieben wird nur bei einer Aenderung, vorher als hosts.bak gesichert. Windows: ohne
         Administratorrechte startet sich das Skript selbst neu mit "Als Administrator ausfuehren"
         (UAC-Abfrage); macOS: Schreiben mit sudo. Danach wird der DNS-Cache geleert.
    Andere Zeilen der Datei (z. B. SRV-SQL, Docker) bleiben unveraendert.

.PARAMETER Eintraege
    Name = Adresse. Standard: SQL-SRV 192.168.50.17, TEST-SRV 192.168.50.28

.PARAMETER Liste
    Nur anzeigen, welche Eintraege fehlen oder abweichen; nichts schreiben.

.EXAMPLE
    run hosts
    run hosts -Liste
    run hosts -Eintraege @{ 'SQL-SRV' = '192.168.50.17' }

.NOTES
    Version  Datum       Wer           Was
    1.0.0    2026-12-15  Hubi/Claude   Erste Version
#>
[CmdletBinding()]
param(
    [hashtable]$Eintraege = [ordered]@{ 'SQL-SRV' = '192.168.50.17'; 'TEST-SRV' = '192.168.50.28' },
    [switch]$Liste
)

$ErrorActionPreference = 'Stop'
$hostsFile = if ($IsWindows) { Join-Path $env:SystemRoot 'System32\drivers\etc\hosts' } else { '/etc/hosts' }

# Zeilen der Datei; je Name die Zeilennummer seines Eintrags (Kommentare und Leerzeilen zaehlen nicht)
$lines = [System.Collections.Generic.List[string]]::new([string[]](Get-Content -LiteralPath $hostsFile))
function Find-Line([string]$name) {
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $text = ($lines[$i] -replace '#.*$', '').Trim()
        if ($text.Length -eq 0) { continue }
        $parts = $text -split '\s+'
        if ($parts.Count -ge 2 -and ($parts[1..($parts.Count - 1)] -contains $name)) { return $i }
    }
    return -1
}

$changes = 0
foreach ($name in $Eintraege.Keys) {
    $address = $Eintraege[$name]
    $index = Find-Line $name
    $entry = "$address $name"
    if ($index -lt 0) {
        Write-Host "neu:       $entry"
        $lines.Add($entry)
        $changes++
    }
    elseif ((($lines[$index] -replace '#.*$', '').Trim() -split '\s+')[0] -ne $address) {
        Write-Host "geaendert: $($lines[$index].Trim()) -> $entry"
        $lines[$index] = $entry
        $changes++
    }
    else {
        Write-Host "vorhanden: $entry"
    }
}

if ($changes -eq 0 -or $Liste) {
    if ($Liste -and $changes -gt 0) { Write-Host "$changes Aenderung(en) offen - ohne -Liste schreiben." }
    return
}

if ($IsWindows) {
    $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $admin) {
        # Neu starten als Administrator mit denselben Eintraegen
        Write-Host 'Administratorrechte noetig - UAC-Abfrage folgt.'
        $arg = ($Eintraege.Keys | ForEach-Object { "'$_'='$($Eintraege[$_])'" }) -join ';'
        $command = "& '$PSCommandPath' -Eintraege @{$arg}; Read-Host 'Fertig - Enter schliesst das Fenster'"
        Start-Process pwsh -Verb RunAs -ArgumentList '-NoProfile', '-Command', $command
        return
    }
    Copy-Item -LiteralPath $hostsFile -Destination "$hostsFile.bak" -Force
    Set-Content -LiteralPath $hostsFile -Value $lines -Encoding ascii
    ipconfig /flushdns | Out-Null
}
else {
    $temp = [System.IO.Path]::GetTempFileName()
    Set-Content -LiteralPath $temp -Value $lines -Encoding ascii
    sudo cp $hostsFile "$hostsFile.bak"
    sudo cp $temp $hostsFile
    Remove-Item $temp
    sudo dscacheutil -flushcache
    sudo killall -HUP mDNSResponder
}
Write-Host "hosts geschrieben ($changes Aenderung(en)), Sicherung: $hostsFile.bak"
