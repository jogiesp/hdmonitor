#!/bin/bash
# hdd_mqtt.sh - publish SMART values of a hard drive via MQTT
# Intended for a daily cron run as root.

# ===== Settings =====
BROKER="192.168.1.10"                              # address of the MQTT broker
PORT=1883
MQTT_USER=""                                       # leave empty if no login is needed
MQTT_PASS=""
TOPIC="hdd/extern"                                 # base topic
DEV="/dev/disk/by-id/wwn-0xXXXXXXXXXXXXXXXX"       # stable drive identifier (see README)
LIMIT=300000                                       # load cycle rating from the datasheet
STATE="/var/tmp/hdd_mqtt_last_cycles"              # remembers the value of the last run
# ====================

command -v mosquitto_pub >/dev/null || { echo "mosquitto_pub missing (sudo apt install mosquitto-clients)"; exit 1; }

AUTH=()
[ -n "$MQTT_USER" ] && AUTH=(-u "$MQTT_USER" -P "$MQTT_PASS")

pub() {
  mosquitto_pub -h "$BROKER" -p "$PORT" "${AUTH[@]}" -r -t "$TOPIC/$1" -m "$2"
}

SMART=$(smartctl -A -d sat "$DEV" 2>/dev/null)
attr() { echo "$SMART" | awk -v id="$1" '$1==id {print $10}'; }

CYCLES=$(attr 193)
if [ -z "$CYCLES" ]; then
  pub status "smart_lesefehler"
  exit 1
fi

HOURS=$(attr 9)
REALLOC=$(attr 5)
PENDING=$(attr 197)
UNCORR=$(attr 198)
TEMP=$(attr 194)
HEALTH=$(smartctl -H -d sat "$DEV" 2>/dev/null | awk '/overall-health/ {print $NF}')
APM=$(hdparm -B "$DEV" 2>/dev/null | awk -F'= *' '/APM_level/ {print $2}')

# Increase since the last run
if [ -f "$STATE" ]; then LAST=$(cat "$STATE"); else LAST=$CYCLES; fi
DELTA=$((CYCLES - LAST))
echo "$CYCLES" > "$STATE"

REST=$((LIMIT - CYCLES))
PROZENT=$(awk -v c="$CYCLES" -v l="$LIMIT" 'BEGIN {printf "%.1f", c*100/l}')

# Overall status: warning on SMART failure or sector problems
STATUS="ok"
if [ "$HEALTH" != "PASSED" ] || [ "${REALLOC:-0}" != "0" ] || [ "${PENDING:-0}" != "0" ] || [ "${UNCORR:-0}" != "0" ]; then
  STATUS="warnung"
fi

pub load_cycles "$CYCLES"
pub zyklen_seit_letztem_lauf "$DELTA"
pub zyklen_verbleibend "$REST"
pub zyklen_verbraucht_prozent "$PROZENT"
pub zyklen_limit "$LIMIT"
pub betriebsstunden "${HOURS:-0}"
pub temperatur "${TEMP:-0}"
pub sektoren_realloziert "${REALLOC:-0}"
pub sektoren_wartend "${PENDING:-0}"
pub sektoren_unkorrigierbar "${UNCORR:-0}"
pub smart_status "${HEALTH:-unbekannt}"
pub apm_level "${APM:-unbekannt}"
pub status "$STATUS"
