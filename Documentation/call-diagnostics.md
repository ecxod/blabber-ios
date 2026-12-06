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
