#!/bin/bash

BROWSER="chromium"   # this machine has chromium

while [[ $# -gt 0 ]]; do
    case $1 in
        --browser|-b) BROWSER="$2"; shift 2 ;;
        --help|-h)
            echo "Usage: $0 [--browser firefox|epiphany|chromium]"; exit 0 ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
done

notify-send "WeighIt" "Starting Food Pantry Scale... with $BROWSER" -t 10000 \
  -i /home/slfp/code/weighit/src/weigh/assets/scale_icon.png 2>/dev/null

# Activate conda
source /home/slfp/miniforge3/etc/profile.d/conda.sh
conda activate weighit

export PYTHONPATH=/home/slfp/code/weighit/src:$PYTHONPATH
export WEIGHIT_WEIGHT_UPDATE_INTERVAL="${WEIGHIT_WEIGHT_UPDATE_INTERVAL:-3}"
export WEIGHIT_CACHE_TTL="${WEIGHIT_CACHE_TTL:-5.0}"

cd /home/slfp/code/weighit

# Start Streamlit only if not already running
if ! curl -s http://localhost:8501 >/dev/null 2>&1; then
    streamlit run src/weigh/app.py \
      --server.port=8501 \
      --server.headless=true \
      --server.runOnSave=false \
      --server.fileWatcherType=none \
      --browser.gatherUsageStats=false &
    until curl -s http://localhost:8501 >/dev/null 2>&1; do sleep 0.5; done
fi

case $BROWSER in
    firefox)  firefox --kiosk http://localhost:8501 & ;;
    epiphany) epiphany --application-mode http://localhost:8501 & ;;
    chromium)
        chromium --kiosk --app=http://localhost:8501 \
          --password-store=basic --no-first-run --disable-extensions --disable-sync & ;;
esac
