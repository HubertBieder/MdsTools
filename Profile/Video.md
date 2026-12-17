# Video – LG-Monitore zwischen LUNA und MARS umschalten

| Datum      | Version | Wer         | Was                                                   |
| ---------- | ------- | ----------- | ----------------------------------------------------- |
| 2026-12-17 | 1.1     | Hubi/Claude | Stand nach den Tests auf LUNA und MARS, offene Punkte |

`Set-Video` ersetzt einen KVM-Umschalter: Die beiden **LG Ultra HD** hängen an beiden Rechnern, der
Eingang wird per **DDC/CI** umgeschaltet. Jeder Rechner schaltet nur von sich weg.

| Rechner | Anschluss am Monitor | Umschalten auf | Werkzeug              | Code / Wert            | Stand              |
| ------- | -------------------- | -------------- | --------------------- | ---------------------- | ------------------ |
| LUNA    | USB-C                | DP 1 (MARS)    | `m1ddc` (Homebrew)    | 0xF4 = 208             | funktioniert       |
| MARS    | DisplayPort 1        | USB-C (LUNA)   | `dxva2.dll` (Windows) | 0xF4 = 210 (0x60 = 27) | funktioniert nicht |

## Dateien

| Datei                 | Inhalt                                                                                         |
| --------------------- | ---------------------------------------------------------------------------------------------- |
| `Profile/Video.ps1`   | `Set-Video`, `Get-Video`, intern `Initialize-MdsVideo` (C#-Klasse `MdsVideo` für dxva2)        |
| `Profile/profile.ps1` | lädt `Video.ps1` direkt aus `$mdsRepos/Mds/Profile` – nach `git pull` ohne `Install.ps1` aktiv |

## Befehle

```powershell
Set-Video                       # alle Monitore auf den anderen Rechner
Set-Video -Display 2            # nur Monitor 2 (zum Testen; Monitor 1 bleibt fürs Terminal)
Set-Video -Code 0x60            # Standardcode MCCS statt LG-Code (DP 1 = 15, USB-C = 27)
Set-Video -Value 209            # anderen Eingangswert probieren
Set-Video -Force                # ohne ping-Prüfung des anderen Rechners
Set-Video -WhatIf               # nur anzeigen

Get-Video                       # liest je Monitor 0x10 (Helligkeit), 0x60, 0xF4 als aktuell/max
```

`Set-Video` pingt vorher den anderen Rechner (LUNA → `MARS`, MARS → `LUNA`) und schaltet nicht um, wenn er
nicht antwortet.

## Erkenntnisse

- **Nur der LG-Code 0xF4 schaltet zuverlässig.** Über den Standardcode 0x60 melden die Monitore Eingang `0`;
  `0x60 = 15` gibt kurz ein schwarzes Bild, dann springt der Monitor auf USB-C zurück.
- Werte für 0xF4 (laut m1ddc): DP 1 = 208, DP 2 = 209, HDMI 1 = 144, HDMI 2 = 145, USB-C = 210.
  Gelesen liefert 0xF4 auf USB-C `7/65535` statt 210 – ob der Wert den Eingang anzeigt, ist offen.
- **Der Monitor schaltet nur auf einen Eingang mit Bild.** Ist MARS gesperrt, schaltet Windows die
  Monitorausgabe nach kurzer Zeit ab; `Set-Video` auf LUNA zeigt dann keinerlei Reaktion, obwohl MARS
  läuft und per ping erreichbar ist. Abhilfe: auf MARS eine Taste drücken, dann umschalten.
- `Get-Video` und `Set-Video` funktionieren auf MARS nur in einem pwsh-Fenster **auf dem Desktop**, nicht
  über die Remote-Shell (`mars@`): der Dienst AufServiceNT sieht die Monitore nicht.

## Offene Punkte

- [ ] **MARS → LUNA:** `Set-Video` auf MARS zeigt keine Wirkung, weder mit 0xF4 noch mit `-Code 0x60`.
      Nächster Schritt: auf dem MARS-Desktop `Get-Video` und `Set-Video -Display 2 -Verbose` ausführen.
      - `0x10 = Fehler`: DDC/CI erreicht die Monitore nicht (DDC/CI im Monitormenü, Grafiktreiber).
      - 0x10 geht, 0xF4 nicht: vermutlich braucht der LG-Code die I²C-Quelladresse 0x50, die dxva2 nicht
        setzen kann. Ausweg: MARS lässt LUNA zurückschalten (ssh auf LUNA, `m1ddc display N set input-alt 210`),
        sofern m1ddc die Monitore erreicht, während sie MARS zeigen (`m1ddc display list all`).
- [ ] Ob MARS bei Sperre die Monitore anlassen soll (`powercfg`, Zeitlimit „Bildschirm aus bei Sperre“):
      bewusst nicht umgesetzt.
