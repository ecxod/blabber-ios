OpenPGP-Fingerabdruck und Kontolöschung
======================================

Stand: 10. Dezember 2026.

Unter Chats → Einstellungen → Konten → Konto und Du → Kontoeinstellungen zeigt
„Verschlüsselung“ unter dem unveränderten OMEMO-Eintrag den Fingerabdruck des
aktiven eigenen OpenPGP-Schlüssels. Ein Antippen öffnet „OpenPGP-Schlüssel und
Sicherungen“ für genau dieses Konto. Ohne aktiven Schlüssel bleibt der Einstieg
verfügbar. Schlüsselwechsel und Importe aktualisieren die Anzeige. OTR ist für
eine spätere Erweiterung vorgesehen und wird hier noch nicht angeboten.

Die Kontoeinstellungen bieten getrennte Aktionen zum Entfernen vom Telefon
und zum endgültigen Löschen vom Server. Die Serverlöschung verlangt eine
bestehende Verbindung und eine zusätzliche Bestätigung in der „Gefahrenzone“.
Der Warntext lautet ausdrücklich: „Dabei gehen gespeicherte Daten verloren.“
Das Eingabefeld ist leer; erst die exakt eingegebene vollständige Konto-JID
aktiviert „Endgültig löschen“. Der Löschpfad prüft die JID nochmals, bevor er
eine Anfrage sendet. Abbrechen sendet keine Anfrage.

Die registrierte XMPP-Verbindung muss weiterhin zum bestätigten Konto gehören.
Die App verwendet XEP-0077 zur Löschung am eigenen Server. Erst eine erfolgreiche
Antwort erlaubt das Entfernen der lokalen Kontozugangsdaten. Bei Fehlern oder
Zeitüberschreitungen bleibt das lokale Konto erhalten; eine fehlende Antwort
beweist nicht, dass der Server die Löschung abgelehnt hat. Bestätigt der Server
die Löschung, scheitert aber die lokale Entfernung, wird dies getrennt gemeldet
und kann über die Aktion „Konto vom Telefon löschen“ abgeschlossen werden.

Während der Anfrage sind Navigation, erneutes Auslösen und das Schließen des
Profilblatts gesperrt. Doppelte und verspätete Antworten werden nur einmal bzw.
nur für den aktuellen Versuch verarbeitet. Nach bestätigter Serverlöschung
wird dieselbe Serveranfrage nicht erneut gesendet. Die Bereinigung einer
verbliebenen Push-Gateway-Registrierung benötigt keine erneute Kontoanmeldung.
Die Aktion zum Entfernen nur vom Telefon löst keine XMPP-Serverlöschung aus.

``Tests/AccountServerRemovalTests.swift`` prüft mit simulierten Operationen
falsche und exakte JIDs, doppelte Klicks, Serverfehler, Wiederholungen,
verspätete Antworten und Fehler bei der lokalen Bereinigung. Diese Tests
löschen keine echten Konten. Der Simulator-Build prüft zusätzlich die reale
UIKit-/Martin-Integration.
