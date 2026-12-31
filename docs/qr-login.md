# Anmeldung per QR-Code

Oben rechts auf dem Anmeldebildschirm öffnet das QR-Symbol die Kamera. Der Code enthält einen JSON-Text mit diesen Feldern:

```json
{"server":"blabla.example.org","login_type":"microsoft"}
```

`server` enthält den Servernamen, bei Bedarf mit Port und Basispfad. Wie bei der manuellen Einrichtung verwendet WattNu immer HTTPS. Die App ergänzt ein fehlendes `https://` und ersetzt `http://` vor der ersten Anfrage durch `https://`. So wird aus `http://example.org:8443/MachMa/` die Adresse `https://example.org:8443/MachMa/`. Benutzerinformationen, URL-Abfragen und Fragmente sind nicht erlaubt.

`login_type` erlaubt `microsoft` oder `password`. Die App lädt die öffentlichen Anmeldeeinstellungen vom angegebenen Server und prüft, ob die gewünschte Methode verfügbar ist. Erst nach erfolgreicher Prüfung speichert sie die Serveradresse dauerhaft in den vorhandenen Verbindungseinstellungen. Fehlerhafte Codes, unerreichbare Server und dort nicht verfügbare Anmeldearten lassen die bisherige Verbindung unverändert.

Bei `microsoft` öffnet sich anschließend direkt die Microsoft-Anmeldung mit der Konfiguration dieses Servers. Bei `password` wird das E-Mail-Feld der Kennwortanmeldung aktiviert. E-Mail und Kennwort gibt der Benutzer selbst ein; der QR-Code enthält keine Zugangsdaten. Bereits eingegebene Zugangsdaten werden beim erfolgreichen Übernehmen einer QR-Konfiguration geleert.

Zum Scannen benötigt die App Kamerazugriff. Ohne Kamerazugriff bleibt die manuelle Einrichtung unter „Verbindung einrichten“ verfügbar.
