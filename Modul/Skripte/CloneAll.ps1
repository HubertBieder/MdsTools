<#
.SYNOPSIS
    Holt bzw. aktualisiert die Entwicklungs-Repositories (macOS: ~/Repos, Windows: C:\woyCode).

.DESCRIPTION
    Für jedes Repository aus der Repo-Tabelle (GitHub-Name -> lokaler Kurzname):
      - nicht vorhanden          -> git clone nach Repos/<Kurzname>
      - vorhanden, sauber        -> git pull --ff-only
      - vorhanden, mit lokalen Änderungen -> Warnung, wird übersprungen (nichts wird gelöscht)
    Wurde Mds neu geklont oder hat der pull neue Commits geholt, läuft danach sofort Mds/Install.ps1.
    macOS/Linux: Repos ist der Ordner, in dem das Skript liegt (~/Repos).
    Windows:     feste Basis C:\woyCode, die Repos liegen direkt darin (wie $mdsRepos in MdsTools).
    $env:DEV_REPOS übersteuert.

.PARAMETER Repos
    Kurznamen oder GitHub-Namen. Standard: Mds, Net, Maui, PHB, AEF.
    Auf und V26 stehen in der Repo-Tabelle, werden aber nur auf ausdrückliche Angabe geholt
    (-Repos Auf bzw. -Repos V26); sie bleiben auf MARS.

.EXAMPLE
    ./CloneAll.ps1
    ./CloneAll.ps1 -Repos Maui
    ./CloneAll.ps1 -Repos NetMauiApps

.NOTES
    Version  Datum       Wer           Was
    1.0.0    2026-01-14  Hubi          Erste Version (nur macOS, löscht und klont neu)
    2.0.0    2026-10-29  Claude/Hubi   Windows + macOS, pull statt löschen, Schutz lokaler Änderungen,
                                       neue Repo-Liste, Root aus Skriptpfad
    2.1.0    2026-10-29  Claude/Hubi   GitHub-User HubertBieder fest in der URL, Prüfung Credential-Helper
    3.0.0    2026-10-31  Hubi/Claude   Repo-Tabelle mit Kurznamen, Ziel ~/Dev/Repos, MdsTools statt mdsPackage
    3.1.0    2026-11-01  Hubi/Claude   DEV_HOME statt DEV_ROOT, DEV_REPOS
    3.2.0    2026-11-03  Hubi/Claude   Windows: Repos direkt in C:\woyCode statt C:\woyCode\Repos;
                                       Zielverzeichnis am Ende ausgeben
    3.3.0    2026-11-04  Hubi/Claude   Im Repo unter Modul/Skripte (statt Skripte)
    3.4.0    2026-11-05  Hubi/Claude   Ohne Dev-Ordner: Skript liegt direkt in Repos (~/Repos), DEV_HOME entfällt
    3.5.0    2026-11-06  Hubi/Claude   Mds geändert (neu geklont oder neue Commits) -> sofort Mds/Install.ps1;
                                       Status 'Aktuell', wenn der pull nichts geholt hat
    3.6.0    2026-11-10  Claude/Hubi   Am Ende Set-RepoColors.ps1: VS-Code-Farben je Repo-Typ
                                       (C# lila, Python gold, PowerShell blau)
    3.7.0    2026-11-21  Hubi/Claude   WinForms-Auftragsabwicklung woyV26 -> Repos/Auf
    3.8.0    2026-11-21  Hubi/Claude   URL ohne Benutzername (vermeidet "Umleitung nach ..."-Warnung);
                                       origin vorhandener Repos wird auf die richtige URL korrigiert
    3.9.0    2026-11-26  Hubi/Claude   Warnung, wenn neben den Repos Ordner mit GitHub-/Altnamen liegen
                                       (MdsTools, NetCoreLib ...) - geklont wird immer nur nach <Kurzname>
    3.10.0   2026-11-30  Hubi/Claude   Auf = woyV27 (aktuelle Version), woyV26 -> Repos/V26
    3.11.0   2026-12-01  Hubi/Claude   Neues Repo AufV27 -> Repos/AEF (AuftragEF)
    3.12.0   2026-12-01  Hubi/Claude   Auf wird ohne -Repos nicht mehr übertragen (nur noch ausdrücklich:
                                       -Repos Auf bzw. CloneAuf.ps1)
    3.13.0   2026-12-01  Hubi/Claude   Auch V26 nur noch ausdrücklich (-Repos V26); Standard: Mds, Net, Maui,
                                       PHB, AEF - Auf und V26 bleiben auf MARS
#>
[CmdletBinding()]
param(
    [string[]]$Repos = @()
)

$ScriptVersion = '3.13.0'
$GitHubUser    = 'HubertBieder'
# 2026-11-21 Hubi/Claude: ohne "User@" in der URL - GitHub leitet sonst um (Warnung bei jedem fetch/pull).
#            Die Anmeldung läuft über den Credential-Helper.
$GitHubBase    = "https://github.com/$GitHubUser/"

# --- Repo-Tabelle: GitHub-Repo -> lokaler Kurzname (MDS-Development.md) ---
$RepoTable = [ordered]@{
    'MdsTools'       = 'Mds'
    'NetCoreLib2026' = 'Net'
    'NetMauiApps'    = 'Maui'
    'PythonHB'       = 'PHB'
    'woyV26'         = 'V26'    # Vorjahr, wird nicht mehr geaendert (Vereinbarung 30.11.2026)
    'woyV27'         = 'Auf'    # aktueller Stand
    'AufV27'         = 'AEF'    # 2026-12-01 Hubi/Claude: AuftragEF (Neubau auf Entity Framework, WPF, MAUI)
}

# 2026-12-01 Hubi/Claude: Repos, die ein Lauf ohne -Repos nicht mehr holt oder aktualisiert (Auf und V26
# bleiben auf MARS). Sie bleiben in der Tabelle, damit ein ausdrücklicher Aufruf (CloneAll.ps1 -Repos Auf,
# -Repos V26, CloneAuf.ps1) weiter funktioniert.
$NurAufAnforderung = @('Auf', 'V26')

# 2026-11-26 Hubi/Claude: Frühere Ordnernamen, die es neben den Kurznamen nicht mehr geben soll
# (zusätzlich zu den GitHub-Namen aus der Repo-Tabelle). Nur für die Warnung am Ende.
$AlteNamen = @('NetCoreLib', 'mdsPackage')

# --- Betriebssystem erkennen (auch Windows PowerShell 5.1) ---
$onWindows = ($PSVersionTable.PSEdition -eq 'Desktop') -or $IsWindows
$osName    = if ($onWindows) { 'Windows' } elseif ($IsMacOS) { 'macOS' } else { 'Linux' }
$hostName  = [System.Net.Dns]::GetHostName()

# --- Repos bestimmen (gleiche Logik wie InitModule.ps1 in MdsTools).
#     Windows: feste Basis C:\woyCode, Repos direkt darin.
#     macOS/Linux: Ordner des Skripts (~/Repos); laeuft es direkt aus dem Repo (Repos/Mds/Modul/Skripte),
#     drei Ebenen nach oben.
#     $env:DEV_REPOS uebersteuert. ---
if ($onWindows) {
    $ReposDir = if ($env:DEV_REPOS) { $env:DEV_REPOS } else { 'C:\woyCode' }
}
else {
    $ReposDir = $PSScriptRoot
    # 2026-11-04 Hubi/Claude: Skripte liegen im Repo unter Modul/Skripte (Repos/Mds/Modul/Skripte)
    if ((Split-Path $ReposDir -Leaf) -eq 'Skripte' -and (Split-Path (Split-Path $ReposDir -Parent) -Leaf) -eq 'Modul') {
        $ReposDir = Split-Path (Split-Path (Split-Path $ReposDir -Parent) -Parent) -Parent
    }
    if ($env:DEV_REPOS) { $ReposDir = $env:DEV_REPOS }
}

# --- Auswahl: Kurz- oder GitHub-Namen auf Tabelleneinträge abbilden ---
$auswahl = [ordered]@{}
if ($Repos.Count -eq 0) {
    foreach ($key in $RepoTable.Keys) {
        if ($NurAufAnforderung -contains $RepoTable[$key]) { continue }
        $auswahl[$key] = $RepoTable[$key]
    }
}
foreach ($name in $Repos) {
    $treffer = $RepoTable.Keys | Where-Object { $_ -eq $name -or $RepoTable[$_] -eq $name } | Select-Object -First 1
    if ($treffer) {
        $auswahl[$treffer] = $RepoTable[$treffer]
    }
    else {
        Write-Warning "Unbekanntes Repo '$name'. Bekannt: $(($RepoTable.Values) -join ', ')"
    }
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Error 'git wurde nicht gefunden. Bitte zuerst Git installieren.'
    exit 1
}

# --- Anmeldung bei GitHub: ohne Credential-Helper fragt git jedes Mal nach User/Token ---
$helper = git config --get credential.helper
if (-not $helper) {
    Write-Warning ('Kein git credential.helper konfiguriert - git wird nach Benutzer/Token fragen. ' +
                   'Einmalig einrichten: "gh auth login" und "gh auth setup-git" (GitHub CLI) ' +
                   'oder Git Credential Manager installieren.')
}

if (-not (Test-Path $ReposDir)) {
    New-Item -Path $ReposDir -ItemType Directory -Force | Out-Null
}

# Wird auf $true gesetzt, wenn Mds neu geklont wurde oder der pull neue Commits geholt hat.
$mdsGeaendert = $false

Write-Host "CloneAll $ScriptVersion auf $hostName ($osName) - Repos: $ReposDir" -ForegroundColor Cyan

$result = foreach ($repo in $auswahl.Keys) {
    $kurz   = $auswahl[$repo]
    $target = Join-Path $ReposDir $kurz
    Write-Host "`n=== $kurz ($repo)" -ForegroundColor Yellow

    if (Test-Path (Join-Path $target '.git')) {
        $dirty = git -C $target status --porcelain
        if ($dirty) {
            Write-Warning "$kurz hat lokale Änderungen ($(@($dirty).Count) Dateien) - übersprungen. Erst committen (PushAll.ps1)."
            [pscustomobject]@{ Repo = $kurz; GitHub = $repo; Status = 'Übersprungen (lokale Änderungen)' }
            continue
        }
        # 2026-11-21 Hubi/Claude: origin auf die richtige URL setzen (alte Klone hatten "HubertBieder@" drin)
        $sollUrl = "$GitHubBase$repo.git"
        $istUrl  = git -C $target remote get-url origin 2>$null
        if ($istUrl -ne $sollUrl) {
            Write-Host "origin korrigiert: $istUrl -> $sollUrl" -ForegroundColor DarkYellow
            git -C $target remote set-url origin $sollUrl
        }
        $vorher = git -C $target rev-parse HEAD
        git -C $target pull --ff-only
        if ($LASTEXITCODE -ne 0) {
            $status = "FEHLER beim pull ($LASTEXITCODE)"
        }
        elseif ((git -C $target rev-parse HEAD) -ne $vorher) {
            $status = 'Aktualisiert (pull)'
            if ($kurz -eq 'Mds') { $mdsGeaendert = $true }
        }
        else {
            $status = 'Aktuell'
        }
    }
    elseif (Test-Path $target) {
        Write-Warning "$target existiert, ist aber kein Git-Repository - übersprungen."
        $status = 'Übersprungen (kein Git-Repo)'
    }
    else {
        git clone "$GitHubBase$repo.git" $target
        $status = if ($LASTEXITCODE -eq 0) { 'Neu geklont' } else { "FEHLER beim clone ($LASTEXITCODE)" }
        if ($LASTEXITCODE -eq 0 -and $kurz -eq 'Mds') { $mdsGeaendert = $true }
    }
    [pscustomobject]@{ Repo = $kurz; GitHub = $repo; Status = $status }
}

Write-Host ''
$result | Format-Table -AutoSize | Out-Host
Write-Host "Zielverzeichnis: $ReposDir" -ForegroundColor Cyan

# --- Ordner mit GitHub- oder Altnamen neben den Repos melden ---
# 2026-11-26 Hubi/Claude: CloneAll klont nur nach <Kurzname> (Mds, Net ...). Liegt daneben ein Ordner
# MdsTools, NetCoreLib o. ä., stammt er von einem anderen Werkzeug (alter fester Pfad, fehlgeschlagene
# Installation). Er wird nur gemeldet, nie gelöscht.
foreach ($name in @($RepoTable.Keys) + $AlteNamen) {
    if ($RepoTable.Values -contains $name) { continue }
    $fremd = Join-Path $ReposDir $name
    if (-not (Test-Path -LiteralPath $fremd -PathType Container)) { continue }
    $kurz    = if ($RepoTable.Contains($name)) { $RepoTable[$name] } else { $null }
    $hinweis = if ($kurz) { "das Repo liegt unter $(Join-Path $ReposDir $kurz)" } else { 'früherer Ordnername' }
    $art     = if (Test-Path -LiteralPath (Join-Path $fremd '.git')) { 'Git-Repository' } else { 'kein Git-Repository' }
    Write-Warning "$fremd gehört nicht hierher ($hinweis; $art). Bitte prüfen und löschen."
}

# --- Mds geaendert: MdsTools sofort neu installieren (Modul, Profil, globale Skripte) ---
# 2026-11-06 Hubi/Claude: erstellt
if ($mdsGeaendert) {
    $install = Join-Path (Join-Path $ReposDir 'Mds') 'Install.ps1'
    Write-Host "`nMds wurde geändert - $install wird ausgeführt." -ForegroundColor Cyan
    if ($PSVersionTable.PSVersion -lt [version]'7.6') {
        Write-Warning "Install.ps1 braucht PowerShell 7.6 - bitte in pwsh ausführen: $install"
    }
    elseif (-not (Test-Path -LiteralPath $install -PathType Leaf)) {
        Write-Warning "$install nicht gefunden."
    }
    else {
        & $install
    }
}

# --- VS-Code-Farben je Repo-Typ setzen (Set-RepoColors.ps1 liegt neben diesem Skript) ---
# 2026-11-10 Claude/Hubi: erstellt
$colorScript = Join-Path $PSScriptRoot 'Set-RepoColors.ps1'
if (-not (Test-Path -LiteralPath $colorScript -PathType Leaf)) {
    Write-Warning "$colorScript nicht gefunden - VS-Code-Farben nicht gesetzt."
}
elseif ($PSVersionTable.PSVersion.Major -lt 7) {
    Write-Warning "Set-RepoColors.ps1 braucht PowerShell 7 - bitte in pwsh ausführen: $colorScript"
}
else {
    Write-Host "`nVS-Code-Farben je Repo-Typ:" -ForegroundColor Cyan
    & $colorScript -Root $ReposDir
}
