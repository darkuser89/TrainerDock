# RoboCop: Rogue City – Unfinished Business

Eigenständiges natives TrainerDock-Modul für Steam-App **3527760**, Build
**27096891**, Bundle **0.0.7 (7)**, arm64. Dies ist ein anderes Spiel als
RoboCop: Rogue City; beide Trainer behalten ihre eigenen Module und Originalprofile.

## Profil und Originalbindung

Die 17 Funktionen besitzen eigene native Implementierungen mit unabhängig
ermittelten Originalsymbolen, Feldlayouts und Rücklesung. Das genaue Steam-Profil
ist nach bestätigter Laufzeitanbindung und zwei ausdrücklich genehmigten Ingame-
Läufen freigegeben. Der unten beschriebene Prüfumfang benennt die offenen Grenzen;
eine Auflistung im Katalog allein ist kein Wirkungsnachweis.

Die erfolgreiche Steam-Dateiprüfung und die ausdrückliche Nutzerfreigabe binden
nur UUID `3F56FBEA-0177-3DA9-B2B8-9EF775C297BC` dieses Builds an
`sha256-original`. Neun Originaldateien werden in 50 lückenlosen Abschnitten
vollständig geprüft: Hauptprogramm, Info.plist und sieben native Bibliotheken.
Keine Originaldatei, Signatur oder macOS-Schutzfunktion wird verändert.
Unbekannte Spielbuilds bleiben gesperrt; Prüfsummen werden nicht still aktualisiert.

## Gewünschte 17 Funktionen

| ID | Funktion | Bedienung |
|---|---|---|
| 0 | Unverwundbarkeit | Dauerschalter |
| 1 | Unendliche Gesundheit | Dauerschalter |
| 2 | Unendliche Munition | Dauerschalter |
| 3 | Kein Nachladen | Dauerschalter |
| 4 | Schnellfeuer | Dauerschalter |
| 5 | Superpräzision | Dauerschalter |
| 6 | Kein Rückstoß | Dauerschalter |
| 7 | Mit einem Treffer töten | Dauerschalter |
| 8 | Schaden × | Faktor |
| 9 | Verteidigung × | Faktor |
| 10 | Unbegrenzte EP | ausdrückliche Einmalaktion bis zur Höchststufe |
| 11 | EP × | Faktor für neue Gewinne |
| 12 | Fähigkeitspunkte einstellen | ausdrückliche Einmalaktion |
| 13 | Bewegung × | Faktor |
| 14 | Spielergeschwindigkeit × | persönliche Zeit |
| 15 | KI-Geschwindigkeit × | persönliche Zeit |
| 16 | Spielgeschwindigkeit × | globale Zeit |

EP und Fähigkeitspunkte werden niemals beim Start oder Wiederherstellen einer
Auswahl automatisch vergeben. Bereits ausgeführte Einmaländerungen können vom
Spiel regulär gespeichert werden; „Alles aus“ macht solche Änderungen nicht rückgängig.

Das vollständige Overlay liegt im isolierten `MHTOverlayHost`. Die Überschrift
nennt den vollen Spielnamen. Der gemeinsame Glasregler unten rechts speichert
nur die Hintergrunddeckkraft; Liquid Glass bleibt dauerhaft aktiv und respektiert
macOS-Barrierefreiheit. Spielfenster erhalten keine Trainer-Views oder Constraints.

## Prüfungen

Die Offlineprüfung bestätigt die neun Originaldateien und 74 einzelne
Instruktions-/Symbolbindungen sowie vier globale Adressen. Jeder Einstieg gehört
zum eigenen Unfinished-Business-Build; unbekannte UUIDs besitzen keinen Rückfall
auf Rogue City. `TSubclassOf` wird bei Komponenten- und Actorsuchen indirekt
übergeben. Die ursprünglichen Aufrufer und Feldregistrierungen dieses Spiels
bestimmen Waffen-, Bewegungs-, Gesundheits- und EP-Layouts.

Unverwundbarkeit verwendet die originale Schadensannahmesperre. Der gebundene
Waffentrefferpfad verwendet für One-Hit den originalen Schaden von 10.000.000.
Beides ist eine native Codeanbindung; geskriptete Trefferreaktionen und
Sonderimmunitäten sind damit nicht als vollständig unterdrückt nachgewiesen.

Der Schadensfaktor skaliert die originale ganzzahlige Waffenbasis. Upgrade- und
Fertigkeitsboni sowie die abschließende native Rundung bleiben erhalten. Deshalb
ist ein angezeigter Schaden von 50 bei Faktor zwei nicht zwingend 100: Der
Originalgetter bestätigte im Test 50 → 99 → 50 einschließlich Rücknahme.

## Erster genehmigter Ingame-Lauf

Eine Instanz des exakt gebundenen Originals bestätigte den ursprünglichen
Spielthread, lokale Weak-Besitzer und den echten TrainerDock-Kanal im geladenen
Gameplay. 14 der 15 Dauereffekte wurden über diesen Kanal aktiviert und wieder
ausgeschaltet. Einzelne native Rücklesungen:

- Schadensannahme erlaubt → gesperrt → erlaubt, mit unverändertem Besitzer.
- Eingehender Schadensfaktor 1 → 0,5 → 1.
- Gehen/Ducken/Laufen/Sprinten jeweils ×1,25 und exakte eigene Rücknahme.
- Persönliche Zeit 1 → 1,25 → 1 und globale Zeit 1 → 0,75 → 1.
- Feuerrate 650 → 2600 → 650; Streuung und Rückstoß-/Kameraerschütterungswerte
  auf null gesetzt und anschließend an ihrer ursprünglichen Stelle wiederhergestellt.
- Originale One-Hit-Abfrage aus → an → aus.
- Allgemeiner EP-Bonus 0 → 0,5 → 0; separater Bonus 0,1 → 0,15 → 0,1.
  Die Basisattribute und der tatsächliche EP-Zähler blieben dabei erhalten.
- KI-Zeit meldete erst nach nativer Zustellung und Rücklesen aktiv; die
  Teständerung wurde anschließend gelöst. Einzelne KI-Werte wurden vom
  unabhängigen Nur-Lese-Helfer nicht zusätzlich erfasst.

Prüfgrenzen: Die Auto-9 hatte bereits vorher eine unendliche Reserve; ihre Flag
blieb 1 → 1 → 1. Magazinverbrauch wurde 1 → 0 → 1 zurückgelesen, ohne eigenen
kontrollierten Schussvergleich. Ein gezielter neuer Kampfvergleich und eine
FPS-Messung wurden nicht durchgeführt. Gesundheit wurde in diesem engen
reversiblen Lauf nicht absichtlich abgesenkt oder aufgefüllt. EP-Maximum und
Fähigkeitspunkte wurden nicht ausgeführt; deren Grenzen sind synthetisch und
an den Originalaufrufen geprüft. Es wurden keine Saves direkt bearbeitet.

Der Nutzer bestätigte Schalter und Glasregler mit der echten Maus. Anschließend
meldete er einen beim Öffnen nicht immer sichtbaren Zeiger. Die Analyse fand
den eigenen Cursor hinter der höheren Overlay-Zeichenebene. Der Cursor folgt nun
deren tatsächlicher `zPosition`, ohne den View-Baum oder die Klickkoordinaten zu
verändern. Ein echter Metal-Compositingtest bestätigt die Ursache mit verdeckter
Negativkontrolle und sichtbaren Pfeilpixeln bei 1×/2× sowie jeweils 20 erneuten
Öffnungen. Im zweiten ausdrücklich genehmigten Lauf bestätigte der Nutzer mit
der echten Maus wiederholtes Öffnen/Schließen, Schalter und Glasregler sowie
Fokuswechsel: Der Zeiger blieb sichtbar und Klicks trafen richtig. Dieser Lauf
verwendete den separat geprüften Austauschbuild; die zuvor geladenen Bibliotheken
blieben unverändert. EP-Maximum und Fähigkeitspunkte blieben unangetastet.

Entwicklungsprüfer liegen ausschließlich unter `Tests/RoboCopUnfinishedBusiness`.
Sie bleiben aus Produktquellen ausgeschlossen. `BuildContract.py` prüft das
Original ausschließlich lesend; `BuildCandidate.py` baut einen privaten externen
Kandidaten und führt synthetische Prüfungen aus. Beide starten kein Spiel.

Der oben beschriebene Ingame-Lauf ersetzt keine weiteren Spiel-/Storebuilds oder
die ausdrücklich offenen Wirkungsprüfungen. Ein Build, eine Originalanalyse oder
eine synthetische Fixture sind kein zusätzlicher Ingame- oder FPS-Nachweis.
Weitere Spielstarts und reguläres Beenden benötigen einen entsprechenden Auftrag.

Der gezielte Produktbuild verwendet
`python3 -B script/build.py --module robocop-unfinished-business --configuration Release`.
Der lokale Release-Build von **0.1.0** ist einschließlich nativer Vertrags-,
HiDPI- und tatsächlicher GPU-Cursorprüfung bestanden. Das externe `.mhtmodule`
enthält ausschließlich Metadaten, Konfiguration, Lizenz und die signierte native
Runtime; Quellenfingerprint und tatsächliche Bibliotheksbytes sind durch den
regulären Buildwrapper bestätigt. Der Plan gegen den veröffentlichten Katalog
enthält ausschließlich dieses neue Modul; der Launcher bleibt unverändert.
Entwicklungsprodukte bleiben unter `~/Library/Developer/TrainerDock`; sie werden
nicht automatisch installiert. Veröffentlichung nur nach entsprechendem Auftrag
über den Einzeltrainer-Ablauf in `docs/RELEASING.md`, ohne unnötiges App-Update.
