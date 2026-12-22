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
weiterhin über TestFlight. Ein unerklärtes frühes Verbindungsende zeigt am iPhone
eine Meldung mit Diagnose-ID; die tatsächliche Zustellung benötigt Netzverbindung.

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

## VoIP-Push und Hintergrundbetrieb (Vorbereitung nach Build 61)

Eingehende Jingle-Anrufe werden von Prosody verschlüsselt als Typ `voip` an den
eigenen Gateway übergeben. Er verwendet den separaten PushKit-Token,
`apns-push-type: voip`, Topic `de.xmpp.blabber.voip` und Priorität 10. Die App
registriert `PKPushRegistry` und meldet den Anruf umgehend an CallKit.

Lesende Betriebsprüfung am 6. Dezember 2026: Gateway `/healthz` antwortete 200,
alle acht gespeicherten Geräteeinträge hatten einen separaten VoIP-Token;
auch der Eintrag des gemeldeten Kontos hatte einen. Keine wartenden Jobs und
keine passenden APNs-Fehler unter den letzten 1000 Gateway-Logzeilen. Es wurden
keine Tokenwerte ausgelesen/ausgegeben und keine Testanrufe oder Push-Nachrichten
an reale Geräte gesendet. Registrierung und leere Warteschlange sind kein
Nachweis für die tatsächliche Zustellung jedes Anrufs an ein gesperrtes Telefon.

Eine Client-Lücke wurde im Quellcode behoben: `XmppService.onCall` war bisher
wirkungslos, während die Verbindungsentscheidung im suspendierten Zustand nur
Vordergrund/Background-Fetch berücksichtigte. Ein klingelnder oder laufender
Anruf hält jetzt die Verbindungsanforderung aufrecht und setzt CSI auf aktiv,
damit die Anrufsignalisierung nicht zurückgehalten wird. Netzverfügbarkeit und
die Aktivierung des Kontos bleiben maßgeblich; kein dauerhaftes Hintergrund-
Polling. Anrufbereinigung/Sitzungsende erfolgen vor Freigabe der letzten
Anrufregistrierung, damit die Verbindung nicht vorzeitig abgebaut wird.

Änderungen an normalen APNs- und VoIP-Tokens lösen die Registrierung auch dann
aus, wenn die Konto-Discovery schon abgeschlossen ist. Wiederverbinden löst
eine Prüfung aus; ein noch leerer Discovery-Platzhalter darf eine bestehende
Registrierung nicht abschalten. PushKit-Token-Invalidierung wird berücksichtigt.
Zusätzliche Stufen für gültige Anruf-Pushs: `voipPushReceived`, `voipPushDecoded`,
`voipPushCallReported` (Code 1/0). Dieselbe Diagnose-ID begleitet den anschließenden
Anruf. Push-Tokens und entschlüsselte Nutzdaten werden nicht mehr ins lokale
CallManager-Log geschrieben. Der alte Abbruchzweig ruft seinen PushKit-
Completion-Handler nun ebenfalls auf; unser Server erzeugt reguläre VoIP-Pushs
weiterhin nur für neue Anrufangebote, nicht für Abbruchnachrichten.

Noch ausstehende Geräteprüfung nach dem nächsten Sammelbuild:
1. App im Vordergrund, Audiogespräch in beide Richtungen.
2. App im Hintergrund und Display gesperrt: eingehenden Anruf anzeigen, annehmen,
   XMPP-Verbindung/CSI aktiv und Audio in beide Richtungen prüfen.
3. Nach normalem System-Neustart der App denselben Versuch wiederholen.
4. Ablehnen, verpasster Anruf, Anrufer legt vor Annahme auf, Netzwechsel,
   Doppellieferung und Tokenwechsel prüfen; keine dauerhaft offene Verbindung
   nach Anrufende. Fokus-/Mitteilungseinstellungen und Netzbedingungen beachten.

Apple-Builds bleiben bis zur Freigabe des Sammelbuilds ausgesetzt.
https://developer.apple.com/documentation/pushkit/responding-to-voip-notifications-from-pushkit

## Ergebnis Build 66 und normale Ablehnung

Die zuvor vorbereiteten Korrekturen sind in Build 66 enthalten, erfolgreich mit
dem tatsächlichen WebRTC-SDK geprüft und am 6. Dezember zu TestFlight hochgeladen.
Der Nutzer bestätigt funktionierende Anrufe in beide Richtungen. Hintergrund- und
Sperrbildschirmtests sind damit noch nicht abschließend bestätigt.

Bei Diagnose-ID `746BF308-41A6-4D48-A8A6-8CF454C6AC75` zeigt die lesende Prüfung
in Projekt 47 um 14:57:20 MEZ: `peerCreated=1`, danach `messageInitiation`,
`messageReject` mit Code 0 nach 8873 ms und reguläres Sitzungsende. Android hat
abgelehnt. Der alte Ended-before-connected-Dialog klassifizierte dies falsch.

Nachfolgende Quellcodekorrektur: Eine Ablehnung durch die Gegenstelle wird als
„Anruf abgelehnt“ angezeigt, lokal als abgelehnt gespeichert und weder CallKit
noch GlitchTip als Aufbaufehler gemeldet. Die normalen Diagnosephasen und die
informative Zusammenfassung bleiben erhalten. Zurückziehen eines eingehenden
Anrufs und Annahme/Ablehnung auf einem anderen eigenen Gerät lösen ebenfalls
keinen falschen Aufbaufehler aus. Unbekannte Abbrüche behalten Fehlermeldung und
Diagnose-ID. Signale zur Klassifizierung müssen Konto, Sitzungs-ID und Gegenstelle
oder eigenes Konto treffen. Die Korrektur ist für den nächsten App-Build vorgesehen;
der bereits veröffentlichte Build 66 wird dadurch nicht nachträglich verändert.

## Sperrbildschirm: Audio erst nach Öffnen der App (nach Build 66)

Der Nutzer meldet: eingehend vom gesperrten iPhone über den CallKit-Schieberegler
annehmen, Ton/Mikrofon erst nach Entsperren und „In Blabber öffnen“. Vordergrund
funktioniert. Die System-Anrufmaske ist korrekt; für einen Audioanruf soll kein
Öffnen der App notwendig sein, sofern die Mikrofonfreigabe bereits vorliegt.

Lesend in GlitchTip bestätigt: `77EBC4A8-27B9-4F3D-8006-410299A9D999`,
`0CE7F14B-DD84-4213-A962-B23332A80C4A` und
`0E6E37FE-DE52-4E6D-8721-0B97B332ACD0` erreichen ICE/connected, liefern bei der
ersten Statistik empfangene Bytes, aber 0 gesendete Bytes. `audioActivated` kommt
erst nach 30,6/40,2/81,0 Sekunden statt unmittelbar nach Annahme. Der spätere
eingehende Versuch `33093354-3993-4C86-AD0B-2845CB23E47D` aktiviert Audio nach
1,8 Sekunden und hat gesendete/empfangene Bytes. Mikrofonfreigabe jeweils Code 3.
Die bisherige Diagnose enthält keine Bildschirmsperr-Erkennung; die Zuordnung
der verzögerten Aktivierung zum Sperrbildschirm stützt sich auf den Nutzerbericht.

Zwei konkrete Lücken korrigiert: Der Answer-Handler erfüllte die CallKit-Aktion,
bevor die asynchrone ICE-Discovery die Audio-Kategorie konfiguriert hatte. Jetzt
playAndRecord/voiceChat bzw. videoChat vor dem Bestätigen vorbereiten. Nur CallKit
aktiviert Audio; WebRTC wird weiterhin erst in didActivate freigegeben. Zusätzlich
UIBackgroundModes um audio ergänzt. Der Anruf besitzt die Audio-Routensteuerung
statt des ViewControllers; Sprache verwendet automatisch den Hörer/angeschlossene
Geräte, Video bevorzugt Lautsprecher. Öffnen der Ansicht initialisiert Audio nicht
erneut. Die Anrufansicht wird nur in der aktiven, entsperrten App präsentiert;
beim späteren Aktivieren an das laufende Gespräch samt vorhandenen Tracks anhängen.

Neue Stufen: audioConfigured (Code ist UIApplication.State: 0 aktiv, 1 inaktiv,
2 Hintergrund) und callkitAnswerFulfilled. Die Reihenfolge muss vor Audioaktivierung
erkennbar sein. Konfigurationsfehler bleiben sichtbar. Ein nativer AVAudioSession-
Test ohne Aktivierung/Mikrofonzugriff ist für den nächsten Apple-Sammelbuild
eingebunden; Linux prüft die Hintergrunddeklaration und Swift-Syntax. Kein neuer
Apple-Build allein für diese Vorbereitung. Mit der nächsten IPA gesperrt annehmen,
beidseitiges Audio ohne Entsperren prüfen; danach sperren/entsperren, App optional
öffnen, Bluetooth und Auflegen in beide Richtungen prüfen.

Apple-Referenzen:
- https://developer.apple.com/documentation/callkit/making-and-receiving-voip-calls
- https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/playandrecord

## Videoanruf iPhone → Android: abgeschnittene Wiederholungsspur (21. Dezember 2026)

Mit iPhone 7.7.1 (148) und Android 3.1.14 (359) kamen Einladung und Annahme
an; Kamera und PeerConnection starteten. Android lehnte anschließend das
Remote-Angebot ab: `Media section has more than one track specified with
a=ssrc lines which is not supported with Unified Plan.`

Eine zeitlich begrenzte Beobachtung nur der RTP-Quellen und ihrer Gruppierung
bestätigte: Primär- und Wiederholungsquelle waren durch FID verbunden, aber bei
der `msid`-Spurkennung der Wiederholungsquelle fehlte das letzte Zeichen.
Nachrichten, ICE-Zugangsdaten und Transport-Fingerprints wurden dabei nicht
erfasst. Der Beobachter wurde nach dem Versuch entfernt.

Der verwendete Martin-SDK-Stand 3.2.4 ruft beim letzten Medienabschnitt
`dropLast(2)` auf. Swift zählt CRLF als ein `Character`; damit wird zusätzlich
das letzte Zeichen der letzten SDP-Zeile entfernt. `JingleSDPParserInput`
übergibt deshalb zwei abschließende CRLF-Zeichen an diesen Parser und erhält
alle Attribute. Das native WebRTC-Angebot selbst bleibt unverändert.

Der neue macOS-Test verwendet den echten, auf 3.2.4 festgelegten Martin-Parser:
Er reproduziert den alten Zeichenverlust und prüft mit dem Produktionsadapter
acht Audio-/Video-Fälle mit unterschiedlichen Zeilenabschlüssen. Android
normalisiert zusätzlich die Spurkennung ausdrücklich gruppierter FID-Quellen
für die Verträglichkeit mit bereits ausgelieferten iPhone-Versionen. Andere
Spuren und Gruppierungen bleiben erhalten.

Die Korrektur ist in 7.7.1 (149) enthalten. Der Test mit dem echten SDK-Parser
und sämtliche nativen App-Prüfungen auf GitHub Actions bestanden. Apple bestätigt
Build 149 als VALID und IN_BETA_TESTING. Der erneute Videoanruf zu Android 360,
Bildfenster und Rückkehr über die Anrufbenachrichtigung waren erfolgreich. Die
Beobachtung ausschließlich der RTP-Quellangaben bestätigte übereinstimmende
FID-Spurkennungen auf dem Übertragungsweg; der Beobachter wurde danach entfernt.
Die neue App-Store-Einreichung wartet mit Build 149 auf Apples Prüfung.
Die öffentliche Einreichung von Build 148 wurde zuvor zurückgenommen; Build 148
wird durch diese Quelländerung nicht nachträglich verändert.

SDK-Quellstand:
https://github.com/tigase/Martin/blob/3.2.4/Sources/Martin/modules/jingle/SDP.swift
