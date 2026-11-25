#!/usr/bin/env bash
# Send one Telegram message. Bot token and chat id come from the concert notifier's .env.
set -euo pipefail
source /home/haziq/concert-notifier/.env
curl -fsS -o /dev/null "https://api.telegram.org/bot${TELEGRAM_TOKEN}/sendMessage" \
  --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" --data-urlencode "text=[B2 BACKUP]
$1"
