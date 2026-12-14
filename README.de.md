[English](README.md) | **Deutsch**

# HDD Head-Parking Fix + MQTT-Monitoring

Verhindert, dass externe bzw. 2,5-Zoll-Festplatten ständig die Köpfe parken (hoher *Load Cycle Count*), und meldet den Zustand der Platte per MQTT an ioBroker oder jeden anderen MQTT-Empfänger.

Getestet auf einem Raspberry Pi (Raspberry Pi OS / Debian) mit einer WD-Platte am USB-Port.

## Das Problem

Viele Platten parken ihre Köpfe schon nach wenigen Sekunden Leerlauf (Power-Management, APM). Bei sporadischen Schreibzugriffen, zum Beispiel Logdateien, passiert das ständig. Jedes Parken zählt als Load Cycle. 2,5-Zoll-Platten sind oft nur für ca. 300.000 Zyklen spezifiziert (je nach Modell auch 600.000, siehe Datenblatt).

Bei mir waren es über 250.000 Zyklen in 3 Monaten, also etwa ein Parkvorgang alle 30 Sekunden.

## Diagnose

```bash
sudo smartctl -A -d sat /dev/sda | grep -E "Load_Cycle|Power_On_Hours"
```

`Load_Cycle_Count` (Rohwert, letzte Spalte) durch `Power_On_Hours` teilen. Ein Wert von deutlich mehr als ein paar Zyklen pro Stunde im Dauerbetrieb ist auffällig.

## Lösung 1: APM von Hand setzen

```bash
sudo hdparm -B 254 /dev/sda
sudo hdparm -B /dev/sda
```

Die zweite Zeile sollte `APM_level = 254` zeigen. 254 bedeutet maximale Leistung ohne Energiesparen für die Köpfe. 255 würde APM komplett abschalten, das unterstützen aber nicht alle Platten.

- Die Meldung `SG_IO: bad/missing sense data` kommt bei USB-Gehäusen vor und ist harmlos.
- Nicht jedes USB-Gehäuse reicht den Befehl an die Platte durch.
- Die Einstellung geht beim Abstecken oder Neustart der Platte verloren, deshalb Lösung 2.

## Lösung 2: dauerhaft per udev-Regel

Feste Kennung (WWN) der Platte herausfinden:

```bash
ls -l /dev/disk/by-id/ | grep wwn | grep -v part
```

In `99-hdd-apm.rules` den Platzhalter `0xXXXXXXXXXXXXXXXX` durch deine WWN ersetzen (mit `0x`, ohne `wwn-`), dann installieren:

```bash
sudo cp 99-hdd-apm.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger --action=change --name-match=sda
sudo hdparm -B /dev/sda
```

Die Regel hängt am Erkennen der Platte, nicht am Einhängen. Es spielt also keine Rolle, wie lange das Mounten nach dem Booten dauert.

## MQTT-Monitoring (`hdd_mqtt.sh`)

Liest SMART-Werte aus und sendet sie per MQTT (mit retain). Eignet sich für einen täglichen Cron-Lauf.

Voraussetzungen:

```bash
sudo apt install smartmontools hdparm mosquitto-clients
```

Einrichtung:

1. In `hdd_mqtt.sh` oben `BROKER`, `DEV` (WWN), `TOPIC` und `LIMIT` anpassen, bei Bedarf `MQTT_USER` und `MQTT_PASS`.
2. Ausführbar machen: `chmod +x hdd_mqtt.sh`
3. Testlauf: `sudo ./hdd_mqtt.sh`
4. Täglich um 6:00 Uhr in der Root-Crontab (`sudo crontab -e`):

```
0 6 * * * /home/pi/script/hdd_mqtt.sh >/dev/null 2>&1
```

Das Skript braucht Root-Rechte, weil `smartctl` und `hdparm` direkt auf die Platte zugreifen.

### Datenpunkte

Alle Topics liegen unter `hdd/extern/` (im Skript änderbar). In ioBroker erscheinen sie mit dem MQTT-Adapter als `mqtt.0.hdd.extern.*`.

| Topic | Bedeutung |
|---|---|
| `load_cycles` | Rohwert von `Load_Cycle_Count` |
| `zyklen_seit_letztem_lauf` | Zuwachs seit dem letzten Skriptlauf (bei täglichem Lauf: pro Tag) |
| `zyklen_verbleibend` | `LIMIT` minus `load_cycles` |
| `zyklen_verbraucht_prozent` | Anteil des Limits, der verbraucht ist |
| `zyklen_limit` | eingestelltes Limit |
| `betriebsstunden` | `Power_On_Hours` |
| `temperatur` | Plattentemperatur in °C |
| `sektoren_realloziert` | SMART 5 |
| `sektoren_wartend` | SMART 197 |
| `sektoren_unkorrigierbar` | SMART 198 |
| `smart_status` | Gesamtstatus von SMART (`PASSED` oder `FAILED`) |
| `apm_level` | aktueller APM-Wert |
| `status` | `ok`, `warnung` oder `smart_lesefehler` |

`status` steht auf `warnung`, wenn SMART nicht `PASSED` meldet oder einer der drei Sektorwerte größer als 0 ist. Darauf lässt sich in ioBroker leicht ein Alarm legen.

## Hinweise

- `LIMIT` ist die Herstellerangabe und kein Ablaufdatum. Viele Platten laufen weit darüber hinaus. Den richtigen Wert findest du im Datenblatt deines Modells.
- Mit APM 254 ist der Stromverbrauch im Leerlauf etwas höher.
- Bei manchen WD-Green- und Caviar-Platten steuert ein eigener Timer (idle3) das Parken. Dort reicht APM nicht, das Tool `idle3ctl` kann helfen.
- Die Skripte laufen als root. Bitte vor dem Einsatz lesen. Nutzung auf eigene Verantwortung, keine Gewähr.

## Screenshot

![ioBroker visualization](visualisierung.jpg)
