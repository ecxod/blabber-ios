Private Synchronisierung der Anrufliste
======================================

Blabber speichert Anrufmetadaten über XEP-0223 in einem privaten PEP-Knoten
``urn:xmpp:blabber:call-history:0`` des jeweiligen Kontos. Der Roster bleibt eine
Kontaktliste. Synchronisiert werden Gesprächspartner, Richtung, Audio/Video,
Beginn, Verbindungszeit, Ende, Ergebnis und Gelesen-Status. Gesprächsinhalte,
SDP, IP-Adressen und Schlüssel gehören nicht dazu. Die Metadaten sind für den
Kontoserver lesbar; es wird keine Ende-zu-Ende-Verschlüsselung behauptet.

Vor dem ersten Hochladen und bei jeder Aktualisierung werden die tatsächliche
Konfiguration und Besitzerliste geprüft: persistente Speicherung, Whitelist,
nur berechtigte Herausgeber, keine fremden Mitglieder oder Herausgeber, kein
Löschen beim Abmelden und kein konfiguriertes kleines oder ablaufendes Archiv.
Ein nicht ausreichend unterstützender Server führt zu einem sichtbaren Hinweis
in der Anrufliste. Es gibt keinen Rückfall auf öffentliche PEP-Knoten.

Jede Änderung hat eine unveränderliche ID. Offline-Änderungen bleiben bis zur
bestätigten Veröffentlichung in einer lokalen Warteschlange. Beim Verbinden,
Öffnen bzw. Herunterziehen der Liste und bei PEP-Benachrichtigungen werden die
Servereinträge zusammengeführt. Fehlen zuvor bestätigte Änderungen in einer
vollständigen Serverabfrage, werden sie erneut vorgemerkt; auch ein neu angelegter
Knoten wird dadurch aus dem lokalen Cache wiederhergestellt. Ein tatsächlich verbundenes Gespräch hat
Vorrang vor einer verspäteten Meldung „verpasst“ oder „anderswo angenommen“.
Nur auf diesem Gerät begonnene laufende Gespräche werden beim Neustart als
unterbrochen/verpasst wiederhergestellt.

Einzelnes Löschen und „Anrufliste leeren“ gelten für alle Blabber-Geräte desselben
Kontos. Gesonderte Löschvermerke verhindern das Wiedererscheinen durch ältere
Offline-Daten. Leeren schützt laufende Anrufe; neue Anrufe bleiben erhalten.
Das Entfernen eines Kontos nur vom Telefon entfernt ausschließlich den lokalen
Cache und löst keine Löschung auf dem Server aus.

Die Serverprüfung meldet fehlende Unterstützung. Serverseitige administrative
Speicherlimits gelten weiterhin. Die App berücksichtigt auch eine im Formular
angegebene Obergrenze für den Wert „max“ (z. B. Prosodys PEP-Grenze). Vor dem
Erreichen dieser Grenze stoppt die Veröffentlichung mit einem sichtbaren Hinweis,
anstatt weitere bekannte Änderungen durch eine volle Liste zu verdrängen.
Gleichzeitige Änderungen und administrative Eingriffe können trotzdem eine
erneute vollständige Abfrage erfordern; „max“ ist keine unbegrenzte Zusage. Die Abfrage ist zum Schutz der App auf 10.000
Änderungen und 16 MiB begrenzt; bei Überschreitung wird keine vollständige
Synchronisierung behauptet und keine ausstehende Änderung verworfen. Dieses
Blabber-Datenformat ist keine Zusage, dass andere XMPP-Clients diese Liste
anzeigen. Interoperabilität der Anrufe selbst bleibt davon getrennt.

Validierung: unabhängige lokale Stores simulieren zwei Geräte, doppelte und
vertauschte Zustellung, echte Verbindungsdauer, Gelesen-Status, Neustart,
Offline-Wiederholung, Einzel-/Gesamtlöschung und Kontogrenzen. Ein Echtbetrieb
mit mehreren angemeldeten Geräten und dem jeweiligen Zielserver bleibt zu
prüfen; die Tests löschen keine echten Konten oder Serverdaten.
