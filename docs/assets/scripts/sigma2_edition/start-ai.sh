#!/usr/bin/env bash

# Sigma 2 AI Assistant - start on demand, without a Gateway system service.
set -u
umask 077

# The desktop session may not read the shell profile updated by the installer.
export PATH="$HOME/.npm-global/bin:$PATH"

GATEWAY_LOG="$HOME/openclaw.log"
GATEWAY_PID_FILE="$HOME/.openclaw-gateway.pid"
AI_LOCK_FILE="$HOME/.sigma2-ai.lock"
GATEWAY_STOP_WAIT_SECONDS=30
GATEWAY_WAIT_SECONDS=60

finish() {
    local status=$?
    trap - EXIT
    exec 8>&-
    echo
    if [[ -t 0 ]]; then
        read -r -n 1 -s -p "Press any key to close this window..." || true
        echo
    fi
    exit "$status"
}

fail() {
    echo "❌ $*"
    echo "Gateway log: $GATEWAY_LOG"
    exit 1
}

lock_ai() {
    local command
    for command in flock ss tr grep sed head; do
        command -v "$command" >/dev/null 2>&1 || fail "Required command not found: $command"
    done
    exec 8>"$AI_LOCK_FILE" || fail "Cannot open $AI_LOCK_FILE"
    flock -n 8 || fail "Another AI start/stop operation is in progress."
}

process_info() {
    local stat
    local -a fields
    [[ "$1" =~ ^[0-9]+$ && "$1" -gt 1 && -O "/proc/$1" ]] || return 1
    IFS= read -r stat 2>/dev/null < "/proc/$1/stat" || return 1
    read -r -a fields <<< "${stat##*) }"
    [[ "${fields[0]:-Z}" != Z && -n "${fields[19]:-}" ]] || return 1
    proc_parent=${fields[1]}
    proc_started=${fields[19]}
}

gateway_matches() {
    process_info "$1" || return 1
    [[ "$proc_started" == "$2" ]] || return 1
    tr '\0' ' ' < "/proc/$1/cmdline" 2>/dev/null | grep -q 'openclaw'
}

read_gateway_pid() {
    local extra value
    read -r root_pid root_started gateway_pid gateway_started extra < "$GATEWAY_PID_FILE" \
        || fail "Cannot read $GATEWAY_PID_FILE"
    [[ -z "$extra" ]] || fail "Invalid Gateway PID file."
    for value in "$root_pid" "$root_started" "$gateway_pid" "$gateway_started"; do
        [[ "$value" =~ ^[0-9]+$ && "$value" -gt 1 ]] || fail "Invalid Gateway PID file."
    done
}

save_gateway_pid() {
    printf '%s %s %s %s\n' "$root_pid" "$root_started" "$gateway_pid" "$gateway_started" \
        > "$GATEWAY_PID_FILE" || fail "Cannot save the Gateway PID."
}

gateway_listeners() {
    ss -H -ltnp 'sport = :18789'
}

# Only adopt a listener descended from this launch, including a child Node process.
adopt_gateway_listener() {
    local candidate ancestor count
    candidate=$(gateway_listeners | sed -n 's/.*pid=\([0-9]*\),.*/\1/p' | head -n 1)
    [[ "$candidate" =~ ^[0-9]+$ ]] || return 1
    if [[ "$candidate" == "$gateway_pid" ]] && gateway_matches "$gateway_pid" "$gateway_started"; then
        return 0
    fi
    gateway_matches "$root_pid" "$root_started" || return 1
    ancestor=$candidate
    for ((count=0; count<32; count++)); do
        if [[ "$ancestor" == "$root_pid" ]]; then
            process_info "$candidate" || return 1
            gateway_matches "$candidate" "$proc_started" || return 1
            gateway_pid=$candidate
            gateway_started=$proc_started
            save_gateway_pid
            return 0
        fi
        process_info "$ancestor" || return 1
        ancestor=$proc_parent
    done
    return 1
}

wait_for_gateway() {
    local deadline probe_seconds listener_ready
    deadline=$((SECONDS + GATEWAY_WAIT_SECONDS))
    echo "⏳ Waiting for OpenClaw Gateway..."
    while (( SECONDS < deadline )); do
        listener_ready=0
        adopt_gateway_listener && listener_ready=1
        if ! gateway_matches "$gateway_pid" "$gateway_started" \
            && ! gateway_matches "$root_pid" "$root_started"; then
            fail "Gateway exited before it was ready. Check log: $GATEWAY_LOG"
        fi
        probe_seconds=$((deadline - SECONDS))
        (( probe_seconds > 10 )) && probe_seconds=10
        (( probe_seconds > 0 )) || break
        # JSON mode checks the connection without prompting or installing a service.
        # Discard the output: it can contain a private browser pairing URL.
        if (( listener_ready )) && timeout --kill-after=2s "${probe_seconds}s" openclaw dashboard --json \
            > /dev/null 2>&1 < /dev/null 8>&-; then
            adopt_gateway_listener || true
            echo "✅ OpenClaw Gateway is ready"
            return 0
        fi
        (( SECONDS < deadline )) && sleep 2
    done
    fail "Gateway is not ready after $GATEWAY_WAIT_SECONDS seconds. Check log: $GATEWAY_LOG"
}

start_gateway() {
    local listeners
    if [[ -f "$GATEWAY_PID_FILE" ]]; then
        read_gateway_pid
        if gateway_matches "$gateway_pid" "$gateway_started" || gateway_matches "$root_pid" "$root_started"; then
            wait_for_gateway
            return
        fi
        rm -f -- "$GATEWAY_PID_FILE" || fail "Cannot remove stale Gateway PID file."
    fi
    listeners=$(gateway_listeners) || fail "Cannot check port 18789."
    [[ -z "$listeners" ]] || fail "Port 18789 is already in use. Stop that Gateway where it was started; these scripts will not replace it."

    echo "🚀 Starting OpenClaw Gateway..."
    nohup openclaw gateway run > "$GATEWAY_LOG" 2>&1 < /dev/null 8>&- &
    root_pid=$!
    process_info "$root_pid" || fail "Gateway could not be started."
    root_started=$proc_started
    gateway_pid=$root_pid
    gateway_started=$root_started
    save_gateway_pid
    wait_for_gateway
}

stop_gateway() {
    local deadline listeners
    if [[ ! -f "$GATEWAY_PID_FILE" ]]; then
        listeners=$(gateway_listeners) || fail "Cannot check port 18789."
        [[ -z "$listeners" ]] || fail "No managed Gateway PID was found, but port 18789 is in use. Stop that instance where it was started."
        echo "ℹ️ No managed Gateway is running."
        return 0
    fi
    read_gateway_pid
    if gateway_matches "$gateway_pid" "$gateway_started"; then
        echo "🛑 Stopping OpenClaw Gateway (PID $gateway_pid)..."
        kill -TERM "$gateway_pid" || {
            if gateway_matches "$gateway_pid" "$gateway_started"; then
                fail "Could not stop the Gateway."
            fi
        }
    fi
    if [[ "$root_pid" != "$gateway_pid" ]] && gateway_matches "$root_pid" "$root_started"; then
        kill -TERM "$root_pid" || {
            if gateway_matches "$root_pid" "$root_started"; then
                fail "Could not stop the Gateway launcher."
            fi
        }
    fi
    deadline=$((SECONDS + GATEWAY_STOP_WAIT_SECONDS))
    while (( SECONDS < deadline )); do
        if ! gateway_matches "$gateway_pid" "$gateway_started" \
            && ! gateway_matches "$root_pid" "$root_started"; then
            rm -f -- "$GATEWAY_PID_FILE" || fail "Cannot remove Gateway PID file."
            listeners=$(gateway_listeners) || fail "Cannot check port 18789."
            [[ -z "$listeners" ]] || fail "The managed Gateway stopped, but another process uses port 18789."
            echo "✅ OpenClaw Gateway stopped."
            return 0
        fi
        sleep 1
    done
    fail "Gateway has not stopped after $GATEWAY_STOP_WAIT_SECONDS seconds. Its PID file was kept; check the log."
}

open_dashboard() {
    local connection browser_url
    echo "🌐 Opening Dashboard..."
    connection=$(timeout --kill-after=2s 15s openclaw dashboard --json < /dev/null 8>&-) \
        || fail "Could not get a Dashboard pairing link. Check the Gateway log."
    browser_url=$(printf '%s' "$connection" | node -e '
        try {
            const data = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
            const url = new URL(data.browserUrl);
            if (data.ok === false || url.protocol !== "http:" ||
                !["127.0.0.1", "localhost", "[::1]"].includes(url.hostname) ||
                url.port !== "18789" || !url.hash) process.exit(1);
            process.stdout.write(url.href);
        } catch { process.exit(1); }
    ') || fail "The Gateway did not return a valid local Dashboard pairing link."
    # Use the system URL handler instead of OpenClaw's temporary HTML handoff.
    # Never print or log the single-use pairing URL.
    timeout --kill-after=2s 15s xdg-open "$browser_url" > /dev/null 2>&1 < /dev/null \
        || fail "Could not open the browser. Check the desktop default browser."
}

# Built-in OVMS lifecycle; no separate OVMS helper downloads are required.
ovms_api() (
    trap - EXIT
    exec 8>&-
    # ---------- Environment setup ----------
    unset LD_LIBRARY_PATH
    export OVMS_HOME="$HOME/Downloads/ovms"
    export PATH="$OVMS_HOME/bin:$PATH"
    export LD_LIBRARY_PATH="$OVMS_HOME/lib"

    MODEL_PATH="$HOME/models/OpenVINO/Qwen3.6-35B-A3B-int4-ov"
    API_URL="http://localhost:8080/v3"
    LOG_FILE="$HOME/ovms.log"
    PID_FILE="$HOME/.ovms-api.pid"
    LOCK_FILE="$HOME/.ovms-api.lock"
    WAIT_SECONDS=60

    # ---------- Helper functions ----------
    fail() {
        echo "❌ $*"
        echo "Log: $LOG_FILE"
        exit 1
    }

    process_start() {
        local stat
        local -a fields
        [[ "$1" =~ ^[0-9]+$ && "$1" -gt 1 ]] || return 1
        [[ -O "/proc/$1" ]] || return 1
        IFS= read -r stat 2>/dev/null < "/proc/$1/stat" || return 1
        read -r -a fields <<< "${stat##*) }"
        [[ "${fields[0]:-Z}" != Z && -n "${fields[19]:-}" ]] || return 1
        printf '%s\n' "${fields[19]}"
    }

    # Check both executable and start time so a reused PID is never trusted alone.
    matches_process() {
        [[ "$pid" =~ ^[0-9]+$ && "$pid" -gt 1 && "$started" =~ ^[0-9]+$ ]] || return 1
        [[ "$(process_start "$pid")" == "$started" ]] || return 1
        [[ "$(readlink -f "/proc/$pid/exe" 2>/dev/null)" == "$OVMS_HOME/bin/ovms" ]]
    }

    api_ready() {
        curl --noproxy '*' -fsS --connect-timeout 1 --max-time 2 \
            "$API_URL/models" > /dev/null 2>&1
    }

    wait_for_api() {
        local deadline=$((SECONDS + WAIT_SECONDS))
        echo "⏳ Waiting for qwen to load (up to $WAIT_SECONDS seconds)..."
        while (( SECONDS < deadline )); do
            if ! matches_process; then
                rm -f -- "$PID_FILE"
                fail "OVMS exited before the API was ready. Check the log."
            fi
            if api_ready && matches_process; then
                echo
                echo "============================================"
                echo "✅ OVMS is ready"
                echo "API: $API_URL"
                echo "Log: $LOG_FILE"
                echo "PID: $pid"
                echo "============================================"
                return 0
            fi
            sleep 2
            printf '.'
        done
        echo
        fail "The API is not ready yet. OVMS may still be loading; check the log, then retry or use Stop AI Assistant."
    }

    start_ovms() {
        local command listeners extra
        echo "🔍 Checking OVMS service status..."
        for command in curl ss flock readlink grep nohup; do
            command -v "$command" >/dev/null 2>&1 || fail "Required command not found: $command"
        done

        # Serialize starts/stops, including simultaneous desktop launches.
        exec 9>"$LOCK_FILE" || fail "Cannot open $LOCK_FILE"
        flock -n 9 || fail "Another OVMS start/stop operation is in progress."

        if [[ -f "$PID_FILE" ]]; then
            read -r pid started extra < "$PID_FILE" || fail "Cannot read $PID_FILE"
            [[ "$pid" =~ ^[0-9]+$ && "$pid" -gt 1 && "$started" =~ ^[0-9]+$ && -z "$extra" ]] \
                || fail "Invalid PID file: $PID_FILE"
            if matches_process; then
                echo "ℹ️ OVMS is already running (PID $pid); checking its API."
                wait_for_api
                return
            fi
            if process_start "$pid" >/dev/null; then
                fail "The PID file no longer matches this OVMS instance. No new process was started."
            fi
            rm -f -- "$PID_FILE" || fail "Cannot remove stale PID file."
        fi

        listeners=$(ss -H -ltn 'sport = :8080') || fail "Cannot check port 8080."
        if [[ -n "$listeners" ]]; then
            if api_ready; then
                echo "ℹ️ An API serving qwen is already available at $API_URL."
                echo "No new process was started. This service is not managed by these scripts; stop it where it was started."
                return 0
            fi
            fail "Port 8080 is in use, but the qwen API is not ready. Check the existing service before retrying."
        fi

        [[ -x "$OVMS_HOME/bin/ovms" ]] || fail "OVMS executable not found: $OVMS_HOME/bin/ovms"
        [[ -d "$MODEL_PATH" ]] || fail "Local model not found: $MODEL_PATH. Complete the model download first."
        : > "$LOG_FILE" || fail "Cannot write $LOG_FILE"
        : > "$PID_FILE" || fail "Cannot write $PID_FILE"

        echo "🚀 Starting OVMS with the local model..."
        nohup "$OVMS_HOME/bin/ovms" --rest_port 8080 \
            --model_repository_path "$HOME/models" \
            --model_path "$MODEL_PATH" \
            --model_name qwen \
            --reasoning_parser qwen3 \
            --tool_parser qwen3coder \
            --target_device GPU \
            --task text_generation > "$LOG_FILE" 2>&1 < /dev/null 9>&- &
        pid=$!
        started=$(process_start "$pid") || {
            rm -f -- "$PID_FILE"
            fail "OVMS could not be started. Check the log."
        }
        printf '%s %s\n' "$pid" "$started" > "$PID_FILE" || fail "Cannot save the OVMS PID."

        # Allow nohup to replace itself with the OVMS executable.
        sleep 1
        wait_for_api
    }

    stop_ovms() {
        local command extra deadline listeners
        echo "🔍 Checking OVMS service status..."
        for command in flock readlink ss; do
            command -v "$command" >/dev/null 2>&1 || fail "Required command not found: $command"
        done
        exec 9>"$LOCK_FILE" || fail "Cannot open $LOCK_FILE"
        flock -n 9 || fail "Another OVMS start/stop operation is in progress."

        if [[ ! -f "$PID_FILE" ]]; then
            listeners=$(ss -H -ltn 'sport = :8080') || fail "Cannot check port 8080."
            [[ -z "$listeners" ]] || fail "Port 8080 is in use by an untracked service. Stop it where it was started."
            echo "ℹ️ No managed OVMS PID file found. No process was stopped."
            echo "If you started OVMS in a terminal, stop it there."
            return 0
        fi
        read -r pid started extra < "$PID_FILE" || fail "Cannot read $PID_FILE"
        [[ "$pid" =~ ^[0-9]+$ && "$pid" -gt 1 && "$started" =~ ^[0-9]+$ && -z "$extra" ]] \
            || fail "Invalid PID file; no process was stopped: $PID_FILE"
        if ! process_start "$pid" >/dev/null; then
            rm -f -- "$PID_FILE" || fail "Cannot remove stale PID file."
            echo "ℹ️ The recorded OVMS process is no longer running. Removed its stale PID file."
            return 0
        fi
        matches_process || fail "PID $pid does not match the recorded OVMS instance. No process was stopped."

        echo "🛑 Stopping OVMS (PID $pid)..."
        kill -TERM "$pid" || fail "Could not stop OVMS (PID $pid)."
        deadline=$((SECONDS + WAIT_SECONDS))
        while (( SECONDS < deadline )); do
            if ! matches_process; then
                rm -f -- "$PID_FILE" || fail "OVMS stopped, but its PID file could not be removed."
                echo "✅ OVMS stopped."
                echo "To start again, double-click Start AI Assistant."
                return 0
            fi
            sleep 1
        done
        fail "OVMS has not stopped after $WAIT_SECONDS seconds. The PID file was kept; check the log before retrying."
    }
    case "$1" in
        start) start_ovms ;;
        stop) WAIT_SECONDS=30; stop_ovms ;;
        *) fail "Unknown OVMS action." ;;
    esac
)

main() {
    local command
    for command in openclaw nohup timeout; do
        command -v "$command" >/dev/null 2>&1 || fail "Required command not found: $command"
    done
    if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
        for command in node xdg-open; do
            command -v "$command" >/dev/null 2>&1 || fail "Required command not found: $command"
        done
    fi
    lock_ai
    ovms_api start || fail "OVMS is not ready. Check $HOME/ovms.log."
    echo "🔍 Checking OpenClaw Gateway status..."
    start_gateway
    exec 8>&-

    if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
        open_dashboard
    else
        echo "Run openclaw dashboard in your desktop session to open the authenticated Dashboard."
    fi

    echo
    echo "============================================"
    echo "✅ AI services are ready"
    echo "============================================"
    echo "📡 API: http://localhost:8080/v3"
    echo "📊 Dashboard: http://127.0.0.1:18789/"
    echo "📋 Log files: $HOME/ovms.log | $GATEWAY_LOG"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    trap finish EXIT
    main
fi
