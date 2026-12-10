# Außendienst: Kartenpunkte, Prüfaktionen und Priorität

Die gemeinsame Karte zeigt den eigenen Standort und bündelt Aufträge und Prüfungen nativ. Bedienung, Filter, Entfernungssortierung und Prüfungen sind in [Karte mit Standort und nativen Gruppen](clustered-map.md) beschrieben.

Zuerst das zugehörige Backend-Update in `seb-bau/datlaeuft` einschließlich Datenbankmigration `df59a7b1c324` bereitstellen. Anschließend die App aktualisieren.

Administratoren verwalten unter Verwaltung → System → Kartenpunkte eigene Standorte, Koordinaten, Beschreibungen und Logos. Aktive Punkte erscheinen in jeder Ansicht der Übersichtskarte, unabhängig von Auftrags- und Prüfungsfiltern. Antippen öffnet die Beschreibung und die Routenführung. `GET /api/map-points` und die geschützten PNG-Logos werden über den bestehenden, benutzergebundenen Offline-Speicher geladen. Bereits geladene Punkte und Logos bleiben ohne Verbindung nutzbar. Neue und geänderte Punkte benötigen zunächst eine Synchronisierung.

Unter Einstellungen → Prüfungen aktiviert „Nicht vorhanden direkt anzeigen“ eine weitere direkte Prüfaktion. Die Einstellung gilt für den angemeldeten Benutzer und das aktuelle Backend auf diesem Gerät. Sie erscheint bei noch nicht bewerteten Punkten. Sperrt die Prüfvorlage dieses Ergebnis, bleibt die Aktion mit einem erklärenden Hinweis deaktiviert. Bei erlaubtem Ergebnis öffnet der vorhandene Editor mit „Nicht vorhanden“; vor dem Speichern ist eine Begründung erforderlich.

Das Badge „Hohe Priorität“ öffnet bei bearbeitbaren Aufträgen eine bestätigungspflichtige Auswahl zum Herabsetzen. `POST /api/commissions/{id}/priority` mit `{"priority":"normal"}` wird auch offline vorgemerkt. Die Synchronisierung berücksichtigt vorherige Annahme- und Abschlussaktionen sowie zwischenzeitliche Serveränderungen. Das Backend protokolliert die tatsächlich ausgeführte Entfernung einmalig mit Benutzer und Serverzeitpunkt. Bei Offline-Nutzung entspricht dieser Zeitpunkt der erfolgreichen Übertragung. Die manuelle Priorität verhindert, dass Wowiport den Auftrag beim nächsten Abgleich automatisch wieder hochstuft.

Die Listen und Auftragsdetails bündeln ihre oberen Aktionen in einer scrollbaren Auswahlliste. Auch Besuchsaktionen und Auftragsfilter verwenden scrollbare Listen mit vollständig lesbaren Einträgen. Das vermeidet abgeschnittene Popups auf kleinen Geräten im Querformat und bei großer Schrift. Die Filter zeigen im Header kurze Sortierungsnamen. Sichtbare Aktionen für freie Zeiten berücksichtigen die bestehenden Berechtigungen und Fristen.

Die iOS-Prüfung umfasst Unit-Tests für Einstellungen, Kartenkoordinaten und Offline-Prioritäten. UI-Tests prüfen die gemeinsam verwendeten Aktionsmenüs, Filter und Zeitbuchungs-Schaltflächen auf kompaktem iPhone, iPhone und iPad in Hoch- und Querformat, zusätzlich mit großer Schrift. Die Testansicht wird nur in Debug-Builds durch das Testargument `--layout-tests` aktiviert und verwendet keine Backend-Anmeldung.


## Spielplatzstandort mit dem Gerät erfassen

In der Spielplatzübersicht und in offenen Spielplatzprüfungen gibt es für bearbeitungsberechtigte Prüfer den Button „Aktuellen Standort übernehmen“. Die Rückfrage erklärt, dass bestehende Koordinaten dauerhaft ersetzt und passende offene Prüfungen aktualisiert werden. Erst nach der Bestätigung wird eine neue Position ermittelt. Auf dem Spielplatz stehen bleiben, bis die Erfolgsmeldung erscheint.

Die Übernahme verlangt Standortzugriff, „Genauer Standort“, eine nach Beginn der Ermittlung gemessene Position mit höchstens 50 Metern Abweichung und eine Internetverbindung zum Speichern. Nach 30 Sekunden ohne passende Position erscheint eine Fehlermeldung. Abbrechen und fehlende Berechtigungen ändern keine Koordinaten. Bei einem Speicherfehler die Prüfungen aktualisieren, um den Serverstand zu prüfen. Nicht synchronisierte Prüfungsdaten bleiben erhalten.

Zuerst das Backend mit `PATCH /api/safety-inspections/<job_id>/playground-coordinates` bereitstellen. Die App zeigt den Button erst an, wenn das Backend einen `coordinate_token` liefert. Zwischenzeitliche Koordinatenänderungen führen zu einem Konflikt; dann die Prüfungen aktualisieren und die Übernahme erneut starten.

