Blabber 7.7.1: korrigierter Build 149
==================================

Build 149 wurde am 21. Dezember 2026 mit GitHub Actions erfolgreich gebaut,
signiert und zu Apple hochgeladen. Apple bestätigt ``VALID`` und nach Aufnahme
in dieselbe interne TestFlight-Gruppe wie Build 148 ``IN_BETA_TESTING``.
Der Gerätetest mit Build 149 ist bestanden. Die neue öffentliche Einreichung
erfolgte am 2026-12-21 um 13:20:46 UTC. Apple bestätigt für
Version und Einreichung ``WAITING_FOR_REVIEW``. Nach Freigabe wird die Version
automatisch veröffentlicht (``AFTER_APPROVAL``).

Die vorherige App-Store-Einreichung von Build 148 wurde wegen des bestätigten
Zeichenverlusts bei Videoanrufen zurückgenommen. Apple bestätigt die abgeschlossene
Rücknahme und den Versionsstatus ``DEVELOPER_REJECTED``. Dies betrifft die neue
Version 7.7.1; die bisherige öffentliche Version bleibt bestehen. Build 149 ersetzt nun
Build 148 in derselben Version 7.7.1 für die erneute Prüfung.

Korrektur
---------

Die verwendete XMPP-Bibliothek Martin 3.2.4 entfernt am Ende der letzten
Medienbeschreibung zwei Swift-``Character``. CRLF zählt als ein Zeichen; dadurch
geht zusätzlich das letzte Zeichen der letzten SDP-Zeile verloren. Bei einem
Videoanruf betrifft dies die Kennung der Wiederholungsquelle. Android interpretiert
sie dann als eigene Videospur und lehnt das Angebot nach der Annahme ab.

``JingleSDPParserInput`` übergibt zwei abschließende CRLF-Zeichen an den Parser und
erhält sämtliche Attribute. Das native WebRTC-Angebot bleibt unverändert. Der
neue Test verwendet den echten Martin-3.2.4-Parser, reproduziert den alten Fehler
und prüft acht Audio-/Video-Fälle mit unterschiedlichen Zeilenabschlüssen.

Validierung und Artefakt
-----------------------

* Sämtliche GitHub-Actions-Jobs erfolgreich, einschließlich nativer App-Prüfungen,
  Archivierung, Signierung und Export von App und beiden Erweiterungen.
* IPA-Prüfung für SDK, Datenschutzdeklarationen und SDK-Ursprungssignaturen bestanden.
* Apple-Verarbeitung ``VALID``; interne TestFlight-Freigabe ``IN_BETA_TESTING``.
* SDK: ``iphoneos26.2``.
* Bundle-ID: ``de.xmpp.blabber``.
* App-Store-App-ID: ``6844179039``.
* Binär-Quellstand: ``bc6a1a62ceda45acd0ad36cb0ea78e20a14991d2``.
* IPA-SHA-256: ``bdc055fcb386a2c5065722e2e965631d1da51aca5825bf6dd3683cd6b4c5abcc``.

Ein realer Videoanruf vom bisherigen iPhone-Build 148 zu Android 3.1.15 (360)
war nach dessen zusätzlicher FID-Korrektur erfolgreich; der Nutzer bestätigte
Bild und Ton. Damit ist die Verträglichkeit mit ausgelieferten iPhones geprüft.
Auch der direkte Videoanruf von Build 149 zu Android 360 war erfolgreich.
Beim Minimieren lief der Anruf im Bildfenster weiter; über die Android-
Anrufbenachrichtigung wurde derselbe Anruf wieder geöffnet und beendet. Eine
begrenzte Beobachtung nur der RTP-Quellangaben bestätigte übereinstimmende
FID-Spurkennungen im neuen iPhone-Angebot. Der temporäre Beobachter wurde entfernt.

Für die erneute App-Store-Einreichung wurden die bestehenden deutschen und
englischen Beschreibungen, Kontaktdaten, der Demo-Zugang und die zwölf vollständigen
Screenshots weiterverwendet. Die Änderungsnotizen enthalten zusätzlich den Video-Fix. Zugangsdaten werden nicht im Repository dokumentiert.
Die Veröffentlichung nach Apples Freigabe ist weiterhin automatisch vorgesehen.

Build und Tests:
https://github.com/ecxod/blabber-ios/actions/runs/50803179187
