# Anrufdiagnose

TestFlight und Debug-Builds senden standardmäßig ausführliche Anrufphasen an
unser GlitchTip-Projekt 47 auf `sentry.zp1.net`. Reguläre App-Store-Builds senden
Fehler und Verbindungszusammenfassungen. Der Schalter in den Chat-Einstellungen
hat Vorrang: ausgeschaltet bedeutet keine Diagnoseereignisse und keine Abfrage
der Fernkonfiguration.

## Fernsteuerung auf obsi

Die private Datei `/etc/blabber/diagnostics.conf` wird nur vom Betreiber und dem
Webserver gelesen. Die App fragt `https://xmpp.de/api/blabber-diagnostics.php`
per HTTPS POST mit ihrer eigenen nackten Konto-JID ab. Sie erhält ausschließlich
den für dieses Konto geltenden Modus und zwei Prüfsummen, niemals die Datei oder
die Liste anderer Konten. Die Anfrage wird nicht in URL-Parametern protokolliert.

```text
# Alle Geräte aller Konten ausführlich:
verbous

# Individuelle Ausnahmen haben Vorrang, unabhängig von der Zeilenreihenfolge:
c@xmpp.de normal
other@xmpp.de off
```

Für nur ein Konto:

```text
normal
c@xmpp.de verbose
```

`verbous` und `verbose` bedeuten dasselbe. `normal` begrenzt auf Fehler und
Zusammenfassungen, `off` unterdrückt Ereignisse, `default` übernimmt den
Build-Standard. Kommentare beginnen mit `#`. Bei mehrfachen Regeln für dasselbe
Konto gilt die letzte. Die tatsächliche XMPP-Konto-JID verwenden, keine
abweichende E-Mail-Adresse. Eine Konto-Regel gilt für alle Geräte dieses Kontos.

Die App fragt im Vordergrund ungefähr jede Minute und bei Aktivierung ab;
Antworten laufen nach 15 Minuten ab. Ohne erreichbare Konfiguration gilt danach
der Build-Standard. In den Diagnose-Einstellungen steht eine kopierbare
Installations-ID. In GlitchTip nach `client_id`, `call_id`, `call_stage` oder
`call_failure` suchen. Pro Anruf werden höchstens 400 ausführliche Ereignisse
und 80 Schritte je Zusammenfassung erfasst. Nach Schließen und Öffnen der
Einstellungen erscheint der zuletzt geladene Modus.

## Umfang und Grenzen

Die Diagnose enthält Phasen, Zeitabstände, numerische Fehlercodes, fest begrenzte
Fehlerstichwörter sowie ICE-Kandidaten- und Audiozähler. Weder Konto-/Kontakt-JIDs
noch Nachrichten, Schlüssel, SDP, IP-Adressen, Passwörter, Audio oder Video
stehen in Ereignissen. Automatische Bildschirm-, Netzwerk-, Breadcrumb- und
Crash-Speicheraufzeichnungen bleiben ausgeschaltet. Apple-Crashberichte gibt es
weiterhin über TestFlight. Ein frühes Verbindungsende zeigt am iPhone eine
Meldung mit Diagnose-ID; die tatsächliche Zustellung benötigt Netzverbindung.

## Befund am 6. Dezember 2026: Aufbauabbruch in Build 61

Projekt 47 wurde über den vorhandenen SSH-Zugang `lenz.zp1.net` und lesende
Django-Abfragen im Container `glitchtip-web-1` geprüft. Es wurde kein zusätzliches
Benutzerkonto angelegt. Der alte SSH-Alias `root_sentry` verweist auf einen alten
Server; der aktuelle HTTPS-Host liegt auf Lenz. Bestehende bekannte Lenz-/IP-
Hostschlüssel verwendet; keine Hostschlüssel gelöscht oder Prüfungen abgeschaltet.

Die angegebenen Versuche sind in GlitchTip vorhanden:

- Eingehend am 06.12.2026 um 13:03:41 MEZ,
  `4973705D-FE65-43E3-89D9-81C5EFDA42E4`:
  CallKit angenommen, vier Dienste gefunden, `peerCreated` mit Code 0,
  anschließend Sitzung beendet/abgelehnt. Keine Medienverbindung.
- Ausgehend am 06.12.2026 um 13:19:23 MEZ,
  `59B919FA-6B05-4DB9-8C42-3CD611AFDCD5`:
  Gegenstellen-Capabilities vorhanden, vier Dienste gefunden,
  `peerCreated` mit Code 0 nach 170 ms, beendet nach 256 ms.
  Noch keine Jingle-Anrufeinleitung an Android erfolgt.

Gemeinsames Fehlerbild: `peerCreation`, GlitchTip-Issue 900973. Die App fängt den
Fehler ab und schließt die Anrufansicht; die angezeigte Fehlermeldung entsteht
in `VideoCallController.callDidEnd`. Das ist für sich kein Prozessabsturz und
erzeugt folglich keinen passenden TestFlight-Crashbericht.

Der Adapter erzeugte für STUN/UDP und STUN/TCP URLs wie
`stun:turn.xmpp.de:3478?transport=udp`. RFC 7064 erlaubt keine STUN-Query;
libwebrtc lehnt deshalb die gesamte ICE-Konfiguration schon bei der lokalen
Peer-Erzeugung ab. Der Server bietet neben STUN/UDP und TURN/UDP auch explizit
STUN/TCP und TURN/TCP an. Die korrigierte Client-Konfiguration übernimmt STUN/UDP
ohne Query, verwirft nicht darstellbares STUN/TCP und behält TURN/UDP und TURN/TCP
mit dem jeweiligen Transportparameter. Unvollständige TURN-Zugangsdaten werden
nicht mehr an die Peer-Erzeugung übergeben. Neue Diagnosephase
`iceServicesRejected` zählt ausgesonderte Dienste ohne URLs oder Zugangsdaten.

Linux testet den tatsächlichen URI-Generator. Für den nächsten Sammelbuild ist
zusätzlich ein iOS-Simulator-Test mit dem eingebundenen WebRTC M122 vorbereitet:
alte STUN-Query muss Peer-Erzeugung ablehnen; korrigierte STUN- und gemischte
STUN/TURN-Konfiguration muss sie erlauben. Keine Tracks/Offers, keine externen
Testanrufe. Dieser native Test und echte Sprache zwischen iPhone und Android
sind bis zum nächsten App-Build noch ausstehend. Die Pause für Apple-Builds bleibt
bestehen; bestehende iPhone-Installationen enthalten die Korrektur noch nicht.

Quellen:
- https://www.rfc-editor.org/rfc/rfc7064.html#section-3.1
- https://webrtc.googlesource.com/src/+/refs/heads/main/pc/ice_server_parsing.cc
