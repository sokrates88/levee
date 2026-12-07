# WEITER — Übergabe an den nächsten Chat

Stand: 7. Dezember 2026, 02:15 CET. Diese Datei ist für den nächsten Chat geschrieben.
Lies sie **zuerst**, dann `STATUS.md` (Stand dort: 6. Dezember, 09:35 — die App-Beschreibung
stimmt weiter, die Umgebungsangaben sind veraltet).

## Ein Satz zum Projekt

Levee ist eine native iOS-App (SwiftUI, TextKit 2), ein Markdown-Editor im Levity-Design,
der Obsidian-Vaults direkt in iCloud Drive öffnet. Auslieferungsziel ist ein unsigniertes
IPA für SideStore. Bundle-ID `app.levee.editor`.

## Wo wir stehen

Die App ist **fertig gebaut, kompiliert und läuft in CI**. Details in `STATUS.md`
(126 lokale Prüfungen, CI baut Simulator-App und IPA, Screenshots in `build/screens/`).
Letzter Commit `90dc4a3` ist gepusht.

**Neu in der Nacht auf den 7. Dezember** (alles committet und gepusht):

- Suche in der Notizliste (Titel, Vorschau, Pfad).
- Umbenennen und Löschen per Langdruck auf eine Notiz (Löschen fragt nach).
- Der Info-Knopf im Editor öffnet ein Blatt mit Pfad, Zeichen, Wörtern, Änderungsdatum.
- Wikilink-Vorschläge: `[[` öffnet eine Leiste über der Tastatur mit den Notiztiteln.
- Typografie an `levity png/` angeglichen: kein zusätzlicher Absatzabstand mehr
  (die Leerzeile im Quelltext reicht), Zeilenhöhe 1,5.
- Dunkelmodus geprüft: korrekt (im Zoom bestätigt, kein dunkler Text auf dunklem Papier).
- Beschriftungen einheitlich englisch (vorher halb deutsch).
- Die Liste ist jetzt eine echte `List`: **nach links wischen** zeigt Löschen und
  Umbenennen, **nach rechts wischen** pinnt die Notiz. Angepinnte Notizen stehen oben,
  über einer „NOTES"-Trennzeile, und der Pin überlebt einen Neustart
  (`UserDefaults`, Schlüssel `levee.pinned`).
- **Sidebar** wie in Apple Notes: Swipe vom ganz linken Rand (schmaler 14-pt-Streifen)
  öffnet eine Schublade mit Ordnern des Vaults und darunter den Tags. Auswahl filtert
  die Liste, Titelzeile zeigt Ordner bzw. `#tag`. Schliessen per Tipp auf den Rand
  oder Wischen nach links.
- Der Editor scrollt beim Tippen so, dass immer etwa **zwei leere Zeilen** zwischen
  der Schreibzeile und der Tastatur bleiben.

**Neu in der zweiten Runde** (Feedback vom Gerät):

- Zurückwischen aus einer Notiz öffnet nicht mehr die Sidebar.
- Der Titel einer Notiz ist ihre erste Zeile (Liste und Editor-Kopf), nicht mehr
  „Untitled" bzw. der Dateiname. Die Datei behält ihren Namen.
- Formatierungsleiste über der Tastatur (B, I, U, Listen, Checkliste, Tabelle),
  schwebend und abgerundet, in den Einstellungen abschaltbar.
- Tabellen werden als Raster gezeichnet: Spaltenbreite = breiteste Zelle,
  kürzere Zellen per Kerning aufgefüllt, Kopfzeile hinterlegt, `|---|` versteckt.
  Der Text bleibt unangetastet, Zellen bleiben direkt editierbar.
- Startseite im Stil von Apple Notes: grosse Überschrift, Karten je Datumsgruppe
  (Pinned, Today, Yesterday, Previous 7 / 30 Days, Monat), Zeile mit Titel,
  Uhrzeit/Datum + Snippet und Ordner; unten „N Notes" und ein Stift-Knopf.
- Löschen: Wischen nach links zeigt einen roten Delete-Knopf; durchwischen löscht
  ohne Nachfrage in `.trash/` **im Vault** (damit es in iCloud stimmt).
  Sidebar → „Recently Deleted" listet sie, Wiederherstellen legt sie zurück
  (bei belegtem Namen mit „ 2").

**Neu in der dritten Runde** (wieder vom Gerät):

- Formatierungsleiste schwebt jetzt wirklich über dem Text (kein abgeschnittener
  Rand mehr) und hat rechts einen Knopf zum Ausblenden der Tastatur.
- Langes Drücken auf eine Notiz: Umbenennen, Favorit, Duplizieren, Teilen,
  Löschen (rot) — wie in Freeform.
- Tabellen: Pipes sind versteckt, die Kopfzeile liegt auf einem Band, die
  Spalten sind ausgerichtet; Tippen mit dem Cursor in der Tabelle und die
  Tabellen-Taste in der Leiste öffnet einen Tabellen-Editor mit abgerundeter
  Karte (Zellen, Zeilen und Spalten bearbeiten).
- Der Löschknopf beim Wischen ist rot statt amber.
- Die Sidebar lässt sich erst 0,8 s nach dem Rücksprung aus einer Notiz öffnen.

Die IPA aus der CI liegt frisch in `build/ipa/Levee-unsigned.ipa`
(`MinimumOSVersion 16.0`, arm64, Bundle `app.levee.editor`) — für SideStore
geeignet, aber **vor dem Icon-Commit gebaut**: nach dem neuesten CI-Lauf neu laden.

**Neu seit der letzten Übergabe: Xcode ist installiert und einsatzbereit.**

| Prüfung | Ergebnis |
|---|---|
| `xcode-select -p` | `/Applications/Xcode.app/Contents/Developer` ✅ |
| `xcodebuild -version` | `Xcode 14.2`, Build `14C18` ✅ |
| `xcodebuild -showsdks` | `iphoneos16.2`, `iphonesimulator16.2` ✅ |
| `xcrun simctl list runtimes` | `iOS 16.2 (20C52)` ✅ |
| Simulator-Geräte | iPhone SE 3, iPhone 14 / Plus / Pro / Pro Max, iPads — alle `Shutdown` ✅ |
| Freier Platz | 83 GiB |

**Der Build gegen iOS 16 ist grün** (Commit `7ecd42a`): Xcode 14.2, iPhone-14-Simulator,
App installiert und mit `--demo` gestartet, Screenshots in `build/screens/lokal-0*.png`.
Offen ist jetzt das **Bedienen** — niemand hat die App je angetippt.

### ⚠️ Vor dem ersten Build: Neustart empfohlen

Avast wurde deinstalliert, aber seine **Systemerweiterung wartet noch auf einen Neustart**.
Solange der aussteht, kann der Datei-Scanner teilweise noch aktiv sein — und er hat das
Entpacken von Xcode von ~2 Stunden auf ~3 Stunden gestreckt (Prozess bei 2 % statt 300 % CPU).
Ein `xcodebuild` schreibt zehntausende kleine Dateien; derselbe Flaschenhals trifft es genauso.

**Prüfen mit:**

```sh
systemextensionsctl list | grep -i avast
```

Steht dort `[terminated waiting to uninstall on reboot]`, ist der Neustart noch offen.
Dann dem Nutzer **aktiv empfehlen, jetzt neu zu starten** (und Xcode danach einmal öffnen,
damit die Lizenz-/Komponentenabfrage durch ist). Erst danach bauen. Danach ist
`systemextensionsctl list` ohne Avast-Zeile — dann ist der Weg frei.


### Umgebung dieses Macs

- MacBook Air 7,2 (2015), macOS **12.7.6**, 8 GB RAM.
- Xcode 14.2 in `/Applications/Xcode.app` (23 GB). Passt zu macOS 12 und ist die
  höchste Version, die auf diesem Mac läuft — Ventura verlangt neuere Hardware.
- Platte ist sehr langsam (~11 MB/s bei vielen kleinen Dateien). Grosse Operationen
  brauchen Geduld; nicht vorschnell abbrechen.

## Was in der letzten Runde passiert ist (wichtig, damit es sich nicht wiederholt)

1. **`xip --expand` ist nicht hängen geblieben — es war Avast.** Fast drei Stunden lang
   sah es aus, als würde nichts passieren: keine `Xcode.app`, kein Plattenverbrauch,
   Prozess bei 2–5 % CPU. Ursache war Avasts Datei-Scanner (EndpointSecurity), der jede
   Dateioperation ausgebremst hat. Nach der Deinstallation sprang `xip` auf 300 % CPU und
   ~12 MB/s. **Avast ist deinstalliert; die Systemerweiterung wartet noch auf einen
   Neustart** — der ist bei der nächsten Gelegenheit sinnvoll.
2. **Der Zielordner war unsichtbar.** `xip` entpackt nicht direkt nach `/Applications`,
   sondern in `$TMPDIR/TemporaryItems/<UUID>/Xcode.app` und verschiebt erst am Ende.
   `TemporaryItems` ist ein prozess-privater Ordner: `ls` und `find` zeigen ihn **leer**,
   obwohl eine 23-GB-App darin liegt. Fortschritt liest man deshalb über
   `df -h /` (sinkender freier Platz) und die Spalte „Geschrieben Bytes" in der
   Aktivitätsanzeige — nicht über Verzeichnislisten.
3. **Nie während einer laufenden Extraktion aufräumen.** Ein `rm -rf` auf den Zielordner
   lief parallel zum Entpacken und hat Stunden gekostet.
4. **Harte Regel: Quellen erst löschen, wenn das Ergebnis geprüft ist.**
   `Xcode_14.2.xip` (7 676 134 463 Byte) liegt noch in `/Applications/` und ist derzeit
   die einzige Sicherung. Löschen erst, wenn ein Simulator-Build durchgelaufen ist.
   Sie steht in `.gitignore`; nicht einchecken.

## Was im Arbeitsbaum noch nicht committet ist

```
M Levee.xcodeproj/project.pbxproj     (objectVersion 56, explizite Dateireferenzen, iOS 16.0)
M Packages/MarkdownCore/Package.swift (swift-tools 5.7, .iOS(.v16))
M Packages/VaultKit/Package.swift     (swift-tools 5.7, .iOS(.v16))
M README.md                           ("iOS 16+", Xcode 14.2)
?? WEITER.md
```

Das ist die iOS-16-Umstellung. Sie ist **noch nicht gebaut und nicht gepusht**.

## Reihenfolge für den nächsten Chat

1. **Bauen — nur über den Workspace:** `xcodebuild -workspace Levee.xcworkspace
   -scheme Levee -destination 'platform=iOS Simulator,name=iPhone 14' build`.
   Xcode 14.2 löst die beiden lokalen Pakete **nicht** aus einem blossen `.xcodeproj`;
   `-project` scheitert mit „Missing package product". Deshalb gibt es jetzt
   `Levee.xcworkspace` (Projekt + beide Paketordner). Das ist erledigt und grün:
   Commit `7ecd42a`, App läuft im iPhone-14-Simulator mit iOS 16.2.
2. **Simulator:** `xcrun simctl boot "iPhone 14"`, `open -a Simulator`, App installieren
   (`xcrun simctl install booted <app>`) und starten. Debug-Startargumente:
   `--demo` (Demo-Notizen) und `--open-note=<pfad>` (Notiz direkt öffnen) — damit lässt
   sich jeder Zustand ohne Tippen auf Koordinaten erreichen.
3. **Selbst bedienen:** Notiz öffnen, tippen, Marker-Verhalten prüfen, Bild einfügen,
   Wikilink antippen, Tabelle ansehen, Einstellungen öffnen. Screenshots mit
   `xcrun simctl io booted screenshot`, verkleinern mit `sips -Z 900`.
   Bislang hat **niemand** die App bedient — das ist der eigentliche Zweck von Xcode hier.
4. **Design gegen die Referenz** in `levity png/` kalibrieren. Der vertikale Rhythmus
   wirkt luftig (12 pt Absatzabstand, 1.65 Zeilenhöhe).
5. **iOS-16-Umstellung committen und pushen**, danach `STATUS.md` aktualisieren
   (dort steht noch „iOS 17" und „kein Xcode").

## Bekannte Baustellen (bewusst zurückgestellt)

- Tabellenzellen direkt bearbeiten (Antippen einer Zelle → nur dieser Bereich).
- Verschachtelte Betonung in Fettschrift, Setext-Überschriften, neue Notizen landen im
  Vault-Wurzelverzeichnis, Tabellen als ausgerichteter Monospace-Text.
- Die Wikilink-Leiste, die Swipe-Aktionen und die Sidebar sind über Startargumente
  sichtbar gemacht (`--show-sidebar`, `--pin=<pfad>`) und im Screenshot geprüft, aber
  **nicht mit echten Fingern bedient** — im Simulator lässt sich nicht tippen und
  nicht wischen. Auf dem Gerät zuerst prüfen:
  1. Notiz nach links wischen → roter Delete-Knopf, durchwischen löscht sofort.
  2. Notiz nach rechts wischen → Pin, Notiz springt nach oben.
  3. Vom linken Rand wischen → Sidebar; Ordner/Tag antippen filtert.
  4. Lange Notiz: Cursor hat beim Tippen zwei Zeilen Luft über der Tastatur.
5. Formatierungsleiste: Text markieren, B/I/U drücken; Tabelle einfügen und in
   eine Zelle tippen.
6. Sidebar → Recently Deleted: löschen, wiederherstellen.

## Nützliche Befehle

```sh
xcode-select -p                                  # muss auf Xcode.app zeigen
xcodebuild -showsdks | grep -i sim               # iphonesimulator16.2
xcrun simctl list devices available              # Geräte
xcrun simctl boot "iPhone 14" && open -a Simulator
df -h /                                          # Fortschritt bei grossen Kopien

export PATH="$HOME/.local/bin:$PATH"             # gh
gh run list --limit 1 --json databaseId --jq '.[0].databaseId'
gh run download <RUN> -n levee-sim-screens -D build/screens
./scripts/verify-local.sh                        # 109 Prüfungen ohne Xcode
```

`build/` ist git-ignoriert. `python3` nur über
`/Library/Developer/CommandLineTools/usr/bin/python3` aufrufen, wenn das System-`python3`
Probleme macht. `DEVELOPER_DIR` nicht exportieren — sonst zeigt `xcode-select` falsch.
