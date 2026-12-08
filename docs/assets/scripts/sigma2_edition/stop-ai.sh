#!/usr/bin/env bash

# Share the Gateway PID checks with the matching start script.
set -u
if [[ ! -f "$HOME/start-ai.sh" ]]; then
    echo "❌ Download the matching start-ai.sh to your Home folder first."
    exit 1
fi
source "$HOME/start-ai.sh"

main_stop() {
    local status=0 gateway_job
    lock_ai
    echo "🛑 Stopping AI services..."
    # Begin both shutdowns together instead of waiting for the Gateway first.
    (stop_gateway) &
    gateway_job=$!
    ovms_api stop || status=1
    wait "$gateway_job" || status=1
    if (( status == 0 )); then
        echo "============================================"
        echo "✅ All AI services stopped"
        echo "============================================"
    else
        echo "❌ Shutdown is incomplete. Review the messages above."
    fi
    return "$status"
}

trap finish EXIT
main_stop
