# Prüfkategorien mit Symbolen und Ordneransicht

Zuerst das zugehörige Backend-Update mit Migration `3b7e9f1a5c62` bereitstellen. Symbole werden dort unter Prüfdetailpläne → Kategorien verwalten gepflegt. Ohne eigenes Bild verwendet WattNu ein Ordnersymbol.

WattNu lädt ein Symbol beim ersten Auftreten der Kategorie einmalig und speichert es dauerhaft getrennt nach Benutzer und Backend. Auch die Antwort „kein eigenes Symbol“ wird gespeichert. Neue Kategorien werden automatisch ergänzt. Ein erneuter App-Start, Listenabruf oder die Navigation zwischen Kategorien lädt bereits gespeicherte Symbole nicht erneut. Fehlgeschlagene Abrufe können beim nächsten Auftreten wiederholt werden. Es gibt keine automatische Aktualisierung gespeicherter Symbole.

Einstellungen → Prüfungen → Kategorie-Symbole neu einlesen fragt die aktuelle Kategorienliste ab und ersetzt alle erfolgreich geladenen Symbole. Bei Verbindungsfehlern bleiben vorherige Symbole erhalten; die App meldet die unvollständige Aktualisierung. Entfernte Bilder werden bei diesem Abruf wieder durch das Platzhaltersymbol ersetzt.

Die Option „Prüfkategorien als Ordner anzeigen“ gilt pro Benutzer und Backend auf diesem Gerät und ist zunächst ausgeschaltet. Eingeschaltet zeigt die Hauptseite der Prüfungsliste Kategorien mit ihren Symbolen. Eine Kategorie öffnet die bestehenden Gebäude- und Prüfungszeilen in dieser Kategorie. Zuständigkeit, Status, Prüfdetailplan, Besuchsvermerke und Suche stehen innerhalb der Kategorie zur Verfügung. Beim Zurücksetzen der Filter bleibt die geöffnete Kategorie erhalten. Der zusätzliche Kategorie-Filter entfällt in diesem Modus. Beim Öffnen eines Gebäudes wird die Kategorie ebenfalls beibehalten, auch wenn dort weitere Prüfungen anderer Kategorien liegen. Prüfungen aus älteren Caches ohne Kategorie bleiben unter „Ohne Kategorie“ erreichbar.

In der bisherigen Listenansicht zeigt die Kategorie-Auswahl ebenfalls die Symbole. Die Auftragsansichten werden nicht geändert.

## Einstellungen für Prüfungen

Unter „Einstellungen → Prüfungen“ stehen die Ordneransicht, die beiden folgenden Schalter und das erneute Einlesen der Kategorie-Symbole zusammen. Die Schalter gelten pro Benutzer und Backend auf diesem Gerät.

- **Alle Prüfbausteine ausklappen** ist standardmäßig eingeschaltet. Beim Öffnen einer Prüfung sind auch gemeinsame Bausteine ausgeklappt. Wer den Schalter ausschaltet, behält diese Auswahl beim nächsten Start. Jeder Baustein lässt sich weiterhin einzeln auf- und zuklappen. Beim Aktualisieren derselben Prüfung bleibt diese Auswahl erhalten.
- **„Besuch / Wiedervorlage“ anzeigen** ist standardmäßig ausgeschaltet. Wer den Schalter einschaltet, sieht die Schaltfläche in der Bereichsliste und in direkt geöffneten Prüfungen und kann dort auch „Kein Zugang melden“ wählen. Eine gespeicherte Auswahl bleibt erhalten. Vorhandene Vermerke und die Filter bleiben immer sichtbar.

## Vom Gebäude zur Prüfung

Ist in der gefilterten Liste genau eine Prüfung für das Gebäude oder den Spielplatz sichtbar, öffnet ein Tipp direkt den Prüfauftrag. Zurück führt direkt in die bisherige Liste. Bei mehreren Prüfungen klappt WattNu den einzigen sichtbaren Bereich automatisch auf. Manuelles Zuklappen bleibt beim Aktualisieren derselben Bereiche erhalten.

Nach dem Abschluss zeigt WattNu drei Sekunden lang „Prüfung abgeschlossen“ mit einem grünen Häkchen. Ist für dasselbe Gebäude oder denselben Spielplatz noch eine Prüfung geplant oder in Bearbeitung, erscheint die Prüfungsauswahl. Das gilt auch bei genau einer verbleibenden Prüfung. Nach der letzten offenen Prüfung führt WattNu zurück zur Gebäude- und Spielplatzauswahl. In der Ordneransicht bleibt die Kategorie geöffnet. Beim Ermitteln der offenen Prüfungen berücksichtigt die App die Zuständigkeit, die Kategorie und den Prüfdetailplan. Die Bestätigung erscheint auch offline, sobald der Abschluss auf dem Gerät gespeichert ist.

## Spielgeräte prüfen

Jedes Gerät hat eine gemeinsame Überschrift. Darunter stehen die gemeinsamen Bausteine und die gerätespezifischen Prüfpunkte in der vorgesehenen Reihenfolge.

„Alle nicht vorhanden“ setzt die zulässigen offenen Punkte des Bausteins sofort auf „Nicht vorhanden“. Benötigt mindestens einer dieser Punkte eine Begründung, fragt WattNu sie vor dem Speichern einmal ab. Nach erfolgreichem Speichern klappt nur dieser Baustein zu, auch bei aktivierter automatischer Ausklappfunktion. Bei Abbruch oder einem Fehler bleibt er offen.

„Gerät nicht vorhanden“ berücksichtigt alle zulässigen Punkte des Geräts, auch in eingeklappten Bausteinen. Verlangt ein Punkt eine Begründung, wird sie einmal eingegeben und bei allen einbezogenen Punkten ergänzt. Bereits vorhandene Notizen und Fotos bleiben erhalten. Für vorhandene Bewertungen zeigt WattNu die Anzahl der betroffenen Bewertungen und Mängel an. Erst „Bewertungen ersetzen“ bestätigt den Wechsel. Ausgenommene Punkte, gesperrte Antworten und Punkte ohne erforderliches Foto bleiben unverändert.

Die Änderungen werden gemeinsam lokal gespeichert und mit den jeweiligen Ergebnisversionen synchronisiert. Wurde eine gemeinsame Vorlage nach der mobilen Vorbereitung auf „ohne Begründung“ umgestellt, nach dem Backend-Update den offenen Prüfauftrag einmal mit Internetverbindung laden.

## Tests

Die CI prüft die dauerhafte Speicherung einschließlich Platzhaltern, neue Kategorien, gleichzeitige Abrufe, manuelles Neuladen, Verbindungsfehler, Benutzer- und Backendwechsel sowie den Kategoriebezug von Gebäuderouten. UI-Tests durchlaufen die echte Prüfungsliste mit lokalen Testdaten, prüfen den Wechsel der Ansicht und die Filter sowie die Erklärung gesperrter direkter Prüfaktionen. Die Testansichten sind nur in Debug-Builds über explizite Testargumente erreichbar.
