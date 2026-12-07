# Freie Zeitbuchungen bearbeiten und löschen

Im Reiter „Zeiten“ bieten eigene freie Buchungen sichtbare Stift- und Papierkorb-Schaltflächen sowie weiterhin Wischaktionen und ein Kontextmenü für „Bearbeiten“ und „Löschen“ an. Der Editor übernimmt Leistungsposition, Leistungsdatum, Dauer und Notiz. Vor einer Löschung ist eine Bestätigung erforderlich. Buchungen zu Aufträgen und Prüfungen verwenden weiterhin ihre bisherigen Abläufe.

Voraussetzung ist das zugehörige Backend-Update mit `allow_free_time_changes`, `free_time_change_days` und den Endpunkten `PATCH /api/my-time/free/{id}` sowie `DELETE /api/my-time/free/{id}`. Administratoren aktivieren die Funktion unter Einstellungen → Zeiterfassung. Ohne die neue Konfiguration bleiben die Aktionen deaktiviert, auch wenn ein älteres Backend bereits `can_edit` liefert.

Die optionale Frist läuft ab `created_at`, also der ursprünglichen Erfassung, bis einschließlich zum eingestellten Kalendertag nach diesem Datum in Europe/Berlin. Bearbeitungen und ein geändertes Leistungsdatum verlängern sie nicht. Leer oder 0 bedeutet im Backend unbegrenzt. Die App berücksichtigt zusätzlich die serverseitige Berechtigung und prüft die Frist beim Speichern und Löschen erneut; das Backend erzwingt sie unabhängig davon.

Erfassung, Bearbeitung und Löschung freier Zeiten benötigen eine Verbindung zum Backend. Nach erfolgreicher Änderung werden die betroffenen Tagesdaten aus dem Zwischenspeicher entfernt. Andere Tage und vorgemerkte Auftragsbuchungen bleiben erhalten. Bei einem geänderten Leistungsdatum werden der ursprüngliche und der neue Tag aktualisiert, damit auch die Monatsübersicht die richtigen Summen verwendet.

Im Backend können Administratoren freie Buchungen unabhängig von dieser App-Freigabe und Frist löschen. Löschungen und Änderungen werden dort mit Benutzer und Buchungsdaten protokolliert.
