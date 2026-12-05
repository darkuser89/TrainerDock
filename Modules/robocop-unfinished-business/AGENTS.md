# RoboCop: Rogue City – Unfinished Business

Die projektweite AGENTS.md und docs/MODULES.md gelten. Dies ist ein eigenes Spiel;
`Modules/robocop` und die ursprünglichen Referenzprojekte bleiben unverändert.

- Nur Steam-App 3527760, Build 27096891, Bundle 0.0.7 (7), arm64-UUID
  3F56FBEA-0177-3DA9-B2B8-9EF775C297BC. Die ausdrücklich genehmigte Originalprüfung
  bindet neun Dateien in 50 vollständigen SHA-256-Abschnitten. Keine stillen
  Hashupdates, fremden UUIDs, Signaturänderungen oder weiteren Buildfreigaben.
- Alle nativen Einstiege, Parameter und Feldlayouts aus diesem Original belegen.
  Ähnliche Namen ersetzen keine ABI-Prüfung. GetComponentByClass verwendet hier
  einen indirekten TSubclassOf-Parameter, keinen rohen Klassenzeiger.
- Gameplay nur auf dem bestätigten Original-GameThread, AppKit nur auf MainThread.
  Weak-Serienkennung, lokale Besitzer, aktive Welt und Rücklesung frisch prüfen.
  Eigene Änderungen bedingt zurücknehmen und fremde Änderungen erhalten.
- Stabile IDs 0–16. EP und Fähigkeitspunkte sind ausdrückliche Einmalaktionen;
  niemals beim Start, Poll oder Wiederherstellen automatisch vergeben. Netzwerkstatus
  allein darf keine Funktion sperren oder einen Aktivierungswunsch löschen.
- Keine Spielbytes, Signaturen, Entitlements, Schutzmechanismen oder Saves verändern.
  Kein ausführbarer Patch, Ersatzstart, simulierter Effekt oder fiktiver Erfolg.
- Vollständige Anbindung und Overlay bleiben in diesem Modul; keine Spiellogik im
  Launcher. Isolierten MHTOverlayHost, HiDPI und gespeicherten Glasregler erhalten.
- Unbelegte Funktionen und Profile gesperrt lassen; developmentOnly erst nach
  belegter Anbindung entfernen. README nennt tatsächliche Prüfungen und Grenzen.
- Spielstarts/Beenden nur mit konkretem Nutzerauftrag. Vor Prüfungen
  docs/OVERLAY_INPUT.md lesen, Diagnose vorbereiten und reversible Tests bündeln.
  Geladene Bibliotheken nicht überschreiben, keine Doppelstarts.
- Fixtures ausschließlich unter Tests/RoboCopUnfinishedBusiness, Builds extern unter
  ~/Library/Developer/TrainerDock. Keine Apps, Spielkopien, Logs oder Audits im Code.
- Änderungen am Trainer erfordern kein App-Update. Veröffentlichungsumfang und
  bestätigte Paket-/Katalogbelege nach docs/RELEASING.md erhalten.
