**English** | [Deutsch](README.de.md)

# HDD Head-Parking Fix + MQTT Monitoring

Stops external / 2.5-inch hard drives from constantly parking their heads (high *Load Cycle Count*) and reports the drive's health via MQTT to ioBroker or any other MQTT consumer.

Tested on a Raspberry Pi (Raspberry Pi OS / Debian) with a WD drive on a USB port.

## The problem

Many drives park their heads after just a few seconds of idle time (power management, APM). With sporadic writes, for example log files, this happens all the time. Every park counts as one load cycle. 2.5-inch drives are often only rated for about 300,000 cycles (some models 600,000, check the datasheet).

In my case it was over 250,000 cycles in 3 months, roughly one park every 30 seconds.

## Diagnosis

```bash
sudo smartctl -A -d sat /dev/sda | grep -E "Load_Cycle|Power_On_Hours"
```

Divide `Load_Cycle_Count` (raw value, last column) by `Power_On_Hours`. Significantly more than a few cycles per hour in continuous operation is a red flag.

## Fix 1: set APM manually

```bash
sudo hdparm -B 254 /dev/sda
sudo hdparm -B /dev/sda
```

The second command should show `APM_level = 254`. 254 means maximum performance without power saving for the heads. 255 would disable APM completely, but not every drive supports that.

- The message `SG_IO: bad/missing sense data` is common with USB enclosures and harmless.
- Not every USB enclosure passes the command through to the drive.
- The setting is lost when the drive is unplugged or the system reboots, hence fix 2.

## Fix 2: make it permanent with a udev rule

Find the stable identifier (WWN) of your drive:

```bash
ls -l /dev/disk/by-id/ | grep wwn | grep -v part
```

In `99-hdd-apm.rules`, replace the placeholder `0xXXXXXXXXXXXXXXXX` with your WWN (with `0x`, without `wwn-`), then install it:

```bash
sudo cp 99-hdd-apm.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger --action=change --name-match=sda
sudo hdparm -B /dev/sda
```

The rule triggers when the drive is detected, not when it is mounted. It does not matter how long mounting takes after boot.

## MQTT monitoring (`hdd_mqtt.sh`)

Reads SMART values and publishes them via MQTT (with retain). Well suited for a daily cron run.

Requirements:

```bash
sudo apt install smartmontools hdparm mosquitto-clients
```

Setup:

1. Edit `BROKER`, `DEV` (WWN), `TOPIC` and `LIMIT` at the top of `hdd_mqtt.sh`, and `MQTT_USER` / `MQTT_PASS` if your broker needs a login.
2. Make it executable: `chmod +x hdd_mqtt.sh`
3. Test run: `sudo ./hdd_mqtt.sh`
4. Daily at 6:00 in root's crontab (`sudo crontab -e`):

```
0 6 * * * /home/pi/script/hdd_mqtt.sh >/dev/null 2>&1
```

The script needs root because `smartctl` and `hdparm` access the drive directly.

### Data points

All topics live under `hdd/extern/` (changeable in the script). With the ioBroker MQTT adapter they show up as `mqtt.0.hdd.extern.*`.

The topic names are in German, kept as in the original setup. Edit the `pub` lines at the end of the script if you prefer English names.

| Topic | Meaning |
|---|---|
| `load_cycles` | Raw value of `Load_Cycle_Count` |
| `zyklen_seit_letztem_lauf` | Increase since the last script run (with a daily run: per day) |
| `zyklen_verbleibend` | `LIMIT` minus `load_cycles` |
| `zyklen_verbraucht_prozent` | Share of the limit already used |
| `zyklen_limit` | Configured limit |
| `betriebsstunden` | `Power_On_Hours` |
| `temperatur` | Drive temperature in °C |
| `sektoren_realloziert` | SMART 5 (reallocated sectors) |
| `sektoren_wartend` | SMART 197 (pending sectors) |
| `sektoren_unkorrigierbar` | SMART 198 (uncorrectable sectors) |
| `smart_status` | SMART overall health (`PASSED` or `FAILED`) |
| `apm_level` | Current APM value |
| `status` | `ok`, `warnung` (warning) or `smart_lesefehler` (SMART read error) |

`status` is `warnung` if SMART does not report `PASSED` or any of the three sector values is greater than 0. That makes it easy to build an alert on top of it in ioBroker.

## Notes

- `LIMIT` is the manufacturer's rating, not an expiry date. Many drives run far beyond it. Check the datasheet of your model for the right value.
- With APM 254, idle power consumption is slightly higher.
- On some WD Green and Caviar drives a separate timer (idle3) controls the parking. APM does not help there, the tool `idle3ctl` may.
- The scripts run as root. Please read them before use. Use at your own risk, no warranty.

## Screenshot

## Screenshot

![ioBroker visualization](visualisierung.jpg)
