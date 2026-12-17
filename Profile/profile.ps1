#========================================================================================
# Scriptname    profile.ps1 (CurrentUserAllHosts) – wird von Install.ps1 kopiert
# Developer:    Hubert Bieder
# Last Changes: 27.03.2024 Optimierung und Trennung Profil und Development
#               18.12.2024 Update auf V25
#               28.12.2025 Restrukturierung
#               14.01.2026 Anaconda Pfad korrigiert
#               30.10.2026 macOS: cdBin -> woyRoot/Bin, cdAuf/2Auf nur Windows, Conda-Hinweis
#               31.10.2026 Hubi/Claude: Umstellung auf MdsTools; cd*/2*-Aliase durch go ersetzt,
#                          woy-Variablen durch $mds*, zip-Alias entfernt (verdeckte /usr/bin/zip)
#               05.11.2026 Hubi/Claude: prompt zeigt den User-Ordner als ~ (PS ~/Repos>)
#               08.11.2026 Hubi/Claude: Anaconda auf macOS (Homebrew), $condaRoot/Get-CondaPython, py/py313/py315
#               08.11.2026 Hubi/Claude: MARS auf Anaconda 2026.07, py/py313/py315/pyb fuer Windows und macOS gleich
#               10.11.2026 Hubi/Claude: macOS: ping sendet wie unter Windows 4 Pakete
#               14.11.2026 Hubi/Claude: maui oeffnet den Maui-Workspace (Maui.code-workspace) in VS Code
#               15.11.2026 Hubi/Claude: mars@, test@, prod@ oeffnen die Remote-Shell (woyShell.ps1 aus Modul/Skripte)
#               15.11.2026 Hubi/Claude: Admin-Shell startet in $mdsRepos statt C:\Windows\System32
#               16.12.2026 Hubi/Claude: Set-Video/Get-Video schalten die LG-Monitore um (DDC/CI)
#               17.12.2026 Hubi/Claude: Set-Video/Get-Video nach Profile/Video.ps1 ausgelagert (Laden aus dem Repo)
#========================================================================================

# MdsTools setzt beim Laden UTF-8-Ausgabe, die globalen $mds*-Variablen und den PATH auf $mdsBin.
Import-Module -Name MdsTools -ErrorAction Stop

# Sichert alle Git-Repos unter $mdsRepos als datierte ZIP (Backup-Develop je Repo).
function Save-Develop() {
    foreach ($repo in Get-ChildItem -LiteralPath $mdsRepos -Directory) {
        if (Test-Path -LiteralPath (Join-Path $repo.FullName '.git') -PathType Container) {
            Backup-Develop -sourceDir $repo.FullName -force | Out-Null
        }
    }
}

# 2026-11-14 Hubi/Claude: oeffnet den Maui-Workspace (Maui + Net-Bibliotheken) statt nur des Ordners
function maui {
    $ws = Join-Path $mdsRepos 'Maui/Maui.code-workspace'
    if (Test-Path -LiteralPath $ws) { code $ws } else { Write-Warning "Workspace nicht gefunden: $ws" }
}

# 2026-11-15 Hubi/Claude: Remote-Shell auf die Rechner mit Auftragsabwicklung (AufServiceNT).
# Adresse und Schluessel je Rechner in woyshell.json: iCloud Drive Documents/Config (alle eigenen Rechner),
# sonst ~/.woy (einmal: woyShell.ps1 <Name> -Token ... -Merken).
# Eigener pwsh-Prozess, damit Verlauf und Tab-Belegung dieser Sitzung unberuehrt bleiben.
# Weitere Argumente gehen durch, z. B.  mars@ -Command 'Show'
# ("@mars" geht nicht: ein @ vor dem Namen liest PowerShell immer als Splatting.)
function Open-WoyShell([string] $rechner, [object[]] $rest) {
    # Install.ps1 kopiert es nach $mdsRepos; vorher direkt aus dem Repo
    $skript = @((Join-Path $mdsRepos 'woyShell.ps1'), (Join-Path $mdsRepos 'Mds/Modul/Skripte/woyShell.ps1')) |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $skript) { Write-Warning "woyShell.ps1 nicht gefunden (Mds/Install.ps1 ausfuehren)"; return }
    & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -File $skript $rechner @rest
}
function mars@ { Open-WoyShell MARS $args }
function test@ { Open-WoyShell TEST $args }
function prod@ { Open-WoyShell PROD $args }

# 2026-12-17 Hubi/Claude: Set-Video/Get-Video (LG-Monitore umschalten) direkt aus dem Repo, siehe Profile/Video.md
$videoSkript = Join-Path $mdsRepos 'Mds/Profile/Video.ps1'
if (Test-Path -LiteralPath $videoSkript) { . $videoSkript }
Remove-Variable videoSkript

# Anaconda-Basisordner: Windows systemweit, macOS per Homebrew (brew install --cask anaconda)
$condaRoot = if ($IsWindows) { "C:\ProgramData\Anaconda" } elseif ($IsMacOS) { "/opt/homebrew/anaconda3" } else { $null }

# Python einer Conda-Umgebung ('base' = Anaconda-Basis); envs liegen unter $condaRoot/envs oder ~/.conda/envs
function Get-CondaPython([string] $envName = 'base') {
    $exe = if ($IsWindows) { 'python.exe' } else { 'bin/python' }
    $dirs = if ($envName -eq 'base') { @($condaRoot) } else {
        @((Join-Path $condaRoot "envs/$envName"), (Join-Path $HOME ".conda/envs/$envName"))
    }
    foreach ($d in $dirs) {
        $p = Join-Path $d $exe
        if (Test-Path -LiteralPath $p) { return $p }
    }
    throw "Conda-Umgebung '$envName' nicht gefunden"
}

# Aktiviert conda in der aktuellen Sitzung (danach: conda activate py314)
function Use-Conda() {
    $conda = if ($IsWindows) { Join-Path $condaRoot 'Scripts\conda.exe' } else { Join-Path $condaRoot 'bin/conda' }
    if (Test-Path -LiteralPath $conda) {
        (& $conda "shell.powershell" "hook") | Out-String | Where-Object { $_ } | Invoke-Expression
        Write-Host "Conda Umgebung initialisiert" -ForegroundColor Green
    }
    else {
        Write-Warning "Conda nicht installiert ($conda)"
    }
}

# 2026-11-05 Hubi/Claude: Prompt wie der Standard, aber $HOME als ~ (PS ~/Repos/Mds>)
function prompt {
    $p = $PWD.Path
    if ($PWD.Provider.Name -eq 'FileSystem' -and
        ($p -eq $HOME -or $p.StartsWith($HOME + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase))) {
        $p = '~' + $p.Substring($HOME.Length)
    }
    "PS $p$('>' * ($NestedPromptLevel + 1)) "
}

function Show-Header([string] $os) {
    $lMax = 80
    $ps = $PSVersionTable.PSVersion
    $message = "+--- [PWS $($ps.Major).$($ps.Minor).$($ps.Patch)] --- <$([Environment]::UserName)> [$os] -"
    $version = "- [MdsTools $mdsVersion] -"
    return "$message".PadRight($lMax, '-') + "$version--+"
}

Clear-Host
# 2026-11-15 Hubi/Claude: Eine Shell "als Administrator" startet in C:\Windows\System32 -
# dort kennt run nur die globalen Skripte. Stattdessen in den Repos beginnen.
if ($IsWindows -and $PWD.Provider.Name -eq 'FileSystem' -and $PWD.Path -eq [Environment]::SystemDirectory) {
    Set-Location -LiteralPath $mdsRepos
}
$os = if ($IsWindows) { "Windows" } elseif ($IsMacOS) { "MacOS" } else { "Linux" }
Write-Host (Show-Header -os $os) -ForegroundColor blue
Remove-Variable os

if ($IsMacOS) {
    # ping wie unter Windows: 4 Pakete, sofern kein -c angegeben ist (ping mars, ping 192.168.104.59)
    function ping {
        if ($args -contains '-c') { & /sbin/ping @args } else { & /sbin/ping -c 4 @args }
    }

    # Android-/iOS-Entwicklung (nur macOS): JDK + SDK aus InstallAndroidDependencies.
    # ${env:PATH} mit Klammern — "$env:PATH:..." liest PowerShell als Variable "PATH:" (leer)
    # und löscht damit /usr/bin, /bin, … aus PATH (xcrun fehlt → Mac-Catalyst-Build scheitert).
    $env:JAVA_HOME = "$HOME/Library/Android/jdk"
    $env:ANDROID_HOME = "$HOME/Library/Android/sdk"
    foreach ($dir in "${env:ANDROID_HOME}/platform-tools", "${env:ANDROID_HOME}/emulator") {
        if (($env:PATH -split ':') -notcontains $dir) { $env:PATH = "${env:PATH}:$dir" }
    }
    Remove-Variable dir
}
if ($IsWindows) {
    function androidbuild { dotnet build src/Apps/DataBrowser/DataBrowser.csproj --framework net10.0-android --configuration Debug -t:Run -p:AdbTarget=-d }
    New-Alias -Name "nubia" -Value androidbuild -Force

    # DataCLI (PHB) laeuft weiter in der alten Umgebung Hubi_311 (Python 3.11)
    function data_cli { & (Get-CondaPython Hubi_311) (Join-Path $mdsRepos 'PHB/src/DataCLI/Data_cli.py') @args }
    Set-Alias -Name DataCLI -Value data_cli -Force -option private
    function py311 { & (Get-CondaPython Hubi_311) @args }
}

# Python aus Anaconda, auf Windows (MARS) und macOS (LUNA) identisch:
# py314 (Alltag), py313 (Kompatibilitaet/ML), py315 (nur testen); base bleibt unveraendert
if ($IsWindows -or $IsMacOS) {
    function py_314 { & (Get-CondaPython py314) @args }
    Set-Alias -Name py -Value py_314
    function py313 { & (Get-CondaPython py313) @args }
    function py315 { & (Get-CondaPython py315) @args }

    function pyBase { & (Get-CondaPython base) @args }
    Set-Alias -Name pyb -Value pyBase
}
