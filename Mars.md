# Mars – Umstellung in einem Stück

Erst beginnen, wenn [Luna.md](Luna.md) leer ist. Die Liste wird in einem Durchgang abgearbeitet; erledigte Punkte
werden gelöscht. Es braucht Admin-Rechte. Auf MARS gibt es keinen TaskScheduler; die REST-Dienste laufen direkt in
der Auftragsabwicklung und stehen für die Abschnitte 1–2 still.

## 0. Vorher prüfen

- [ ] Alle Repos auf GitHub aktuell (LUNA: `PushAll`), auf MARS keine lokalen Änderungen in `C:\woyCode\*`.
- [ ] Sicherung von `D:\Root\Config` und `D:\woySystems\Config`.

## 1. Root umziehen (`D:\Root` → `D:\woySystems`)

Seit MdsTools 8.5 ist Root unter Windows `D:\woySystems` (Laufzeit-Root der Auftragsabwicklung), Data liegt in
`D:\woySystems\Daten`. `D:\woySystems` gibt es schon, deshalb wird nicht verschoben, sondern zusammengeführt.
`D:\Root\Bin` wird nicht kopiert, sondern in Abschnitt 3 neu gebaut; `Data`, `Logs` und `Temp` in `D:\Root` sind leer.

- [ ] Programme der Auftragsabwicklung (samt REST) beenden und prüfen, dass nichts mehr aus `D:\Root` läuft
      (PowerShell als Admin):

  ```powershell
  Get-Process | Where-Object Path -like 'D:\Root\*'    # muss leer sein
  ```

- [ ] Config zusammenführen: nur kopieren, was in `D:\woySystems\Config` fehlt; gleichnamige Dateien einzeln
      vergleichen und entscheiden:

  ```powershell
  robocopy D:\Root\Config D:\woySystems\Config /E /XC /XN /XO /L    # /L = nur anzeigen; ohne /L kopieren
  ```

- [ ] Umgebungsvariablen prüfen:

  ```powershell
  'DEV_ROOT', 'DEV_BIN', 'DEV_CONFIG', 'DEV_DATA', 'DEV_LOGS', 'DEV_TEMP' | ForEach-Object {
      [Environment]::GetEnvironmentVariable($_, 'Machine'), [Environment]::GetEnvironmentVariable($_, 'User')
  }   # muss leer sein bzw. darf nicht mehr auf D:\Root zeigen
  ```

## 2. MdsTools installieren und Pfade korrigieren

- [ ] Modul installieren, neue Shell:

  ```powershell
  cd C:\woyCode\Mds; git pull; ./Install.ps1
  ```

- [ ] `Show-Mds` zeigt `woy 26`, Repos `C:\woyCode`, Root `D:\woySystems`, `mdsData` `D:\woySystems\Daten`
      (Quelle `Standard`, `Vorhanden = True`).
- [ ] Config auf `D:\Root` prüfen und korrigieren (Sicherung `*.bak-85`):

  ```powershell
  $alt = Get-ChildItem D:\woySystems\Config -Recurse -File -Exclude *.bak* |
      Select-String -List -Pattern 'D:\\\\?Root'
  $alt.Path
  foreach ($f in $alt.Path) {
      Copy-Item $f "$f.bak-85"
      (Get-Content -Raw $f) -replace 'D:\\Root\\Data', 'D:\woySystems\Daten' -replace 'D:\\Root', 'D:\woySystems' |
          Set-Content -NoNewline $f
  }
  ```

  In JSON-Dateien stehen Backslashes doppelt (`D:\\Root`). Vorher mit `$alt` prüfen und gegebenenfalls zusätzlich
  `-replace 'D:\\\\Root\\\\Data', 'D:\\woySystems\\Daten' -replace 'D:\\\\Root', 'D:\\woySystems'` anwenden.
- [ ] Aufgabenplanung prüfen: `Get-ScheduledTask | Where-Object { $_.Actions.Execute -like 'D:\Root\*' }`.

## 3. Bauen, starten, testen

- [ ] Net und Maui aktualisieren und bauen (Ziel `$mdsBin` = `D:\woySystems\Bin`, derselbe Ordner wie `$mdsWoyRun`):

  ```powershell
  go net;  git pull; mk net
  go maui; git pull; mk maui
  ```

- [ ] Auftragsabwicklung samt REST starten.
- [ ] `%USERPROFILE%\.woy\woy.env` vollständig (`Get-WoyEnvPath`, `Get-WoyValue …`), Vergleich mit `woy.env.example`.
- [ ] `Get-WoyCredential server` liefert eine Anmeldung.
- [ ] `go`, `mk`, `run` in `C:\woyCode`.
- [ ] Kopieren: `run auf copy`, `run auf copy t` (TEST-SRV), `run auf copy s` (SQL-SRV).
- [ ] `run auf version`, `run auf desktop` (keine Ziele unter `D:\Root`).
- [ ] `Copy-FileWithCredential` kopiert eine Datei auf eine SMB-Freigabe.
- [ ] `Invoke-Pester ./tests` in `C:\woyCode\Mds`.
- [ ] Kopieren vom Entwicklungsrechner nach TERRA klären.

## 4. Aufräumen

- [ ] `D:\Root` löschen, wenn alles aus `D:\woySystems` läuft.
- [ ] `C:\woyCode\_Alt\mdsPackage` löschen.
- [ ] `Maui/Make-MauiApps.ps1` und `Maui/Make-Single.ps1` entfernen (durch `mk maui` ersetzt).
- [ ] Doku auf den aktuellen Stand bringen, `Luna.md` und `Mars.md` löschen.
