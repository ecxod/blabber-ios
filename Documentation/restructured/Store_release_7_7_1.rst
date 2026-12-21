Blabber 7.7.1: Einreichung für den App Store
=========================================

Am 21. Dezember 2026 um 09:57 UTC wurde die bereits intern getestete
iPhone-Version 7.7.1, Build 148, für den öffentlichen App Store eingereicht.
Apple bestätigte für Version und Einreichung den Status ``WAITING_FOR_REVIEW``.
Die Version wird nach Apples Freigabe automatisch veröffentlicht
(``AFTER_APPROVAL``). Eine Einreichung ist noch keine öffentliche Freigabe.

Es wurde derselbe gültige Build verwendet, der bereits über TestFlight
getestet wurde; ein erneuter Build oder Upload war nicht erforderlich.

* Bundle-ID: ``de.xmpp.blabber``
* App-Store-App-ID: ``6844179039``
* Binär-Quellstand: ``c48a3623479cc92bf26a9414e93e8e07dd0c80f6``
* IPA-SHA-256: ``ac616e7088cfc40a53f326b9aa8ef046f62bb2da8683563509c71b3e8bbf67cc``

Übernommene und geprüfte Angaben
------------------------------

Die bestehenden deutschen und englischen Beschreibungen, Kontaktangaben
für App Review und der bestehende Demo-Zugang wurden übernommen. Zugangsdaten
werden nicht im Repository dokumentiert. Die Zuordnung zu Build 148 mit
Verarbeitungsstatus ``VALID`` wurde über die Apple-API kontrolliert.

Für beide Sprachen wurden die übernommenen iPhone- und iPad-Bildsätze geprüft:
jeweils drei Bilder für ``APP_IPHONE_65`` und drei für
``APP_IPAD_PRO_3GEN_129``, alle mit Auslieferungsstatus ``COMPLETE``.
Die Freigabe betrifft den regulären App Store; die TestFlight-Gruppenzuordnung
wurde dabei nicht verändert.

Änderungsnotizen
---------------

Deutsch:

* Zuverlässigere eingehende Anrufe bei geöffneter App und im Hintergrund.
* Verbesserte Anruferkennung zwischen Blabber auf iPhone und Android.
* Stabilere Verarbeitung mehrfach zugestellter Anrufanfragen.

Englisch:

* More reliable incoming calls while the app is open and in the background.
* Improved call discovery between Blabber on iPhone and Android.
* More robust handling of duplicate call invitations.

Der zugehörige Gerätetest bestätigte Audioanrufe in beiden Richtungen.
Android wurde dabei mit sichtbarem Chat, minimierter App und gesperrtem
Tablet getestet; das iPhone empfing Anrufe auch im Hintergrund.
Der zuvor gesperrte APNs-Topic-Zugriff und der stumm geschaltete individuelle
Android-Anrufkanal wurden separat korrigiert und sind in den jeweiligen
Diagnoseaufzeichnungen beschrieben.
