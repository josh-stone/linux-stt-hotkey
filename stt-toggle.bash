#!/bin/bash
# stt-toggle.bash - speech-to-text using whisper.cpp
# First keypress: start recording with sox
# Second keypress: stop recording, transcribe with whisper-cli, type result

export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
export DISPLAY="${DISPLAY:-:0}"

# Config
WHISPER_CLI="$HOME/dev/whisper.cpp/build/bin/whisper-cli"
MODEL="$HOME/dev/whisper.cpp/models/ggml-base.en.bin"
THREADS=4
# To switch to multilingual: change MODEL to ggml-base.bin and add --language flag
RECORDING_TIMEOUT=600   # auto-stop after 10 minutes
NOTIFY_INTERVAL=30      # reminder every 30 seconds

SESSION_TYPE="${XDG_SESSION_TYPE:-x11}"
PIDFILE="/tmp/stt-recording.pid"
WATCHERPIDFILE="/tmp/stt-watcher.pid"
AUDIOFILE="/tmp/stt-recording.wav"
LOCKFILE="/tmp/stt-toggle.lock"
LOGFILE="/tmp/stt-toggle.log"

# Grab an exclusive lock so rapid double-taps don't spawn two instances.
# fd 200 stays open for the script's lifetime. flock -n bails immediately if held.
exec 200>"$LOCKFILE"
echo "$(date): script invoked" >> "$LOGFILE"
flock -n 200 || exit 1

# notify-send talks to the desktop's notification daemon (e.g. KDE, GNOME)
# over D-Bus. It pops up a small toast that auto-dismisses after -t milliseconds.
# The guard lets this script run even if notify-send isn't installed.
notify() {
    command -v notify-send &>/dev/null && notify-send -t 2000 "STT" "$1"
}

type_text() {
    if [[ "$SESSION_TYPE" == "wayland" ]]; then
        ydotool type -- "$1"
    else
        xdotool type --clearmodifiers --delay 0 -- "$1"
    fi
}

if [[ -f "$PIDFILE" ]]; then
    notify "Processing audio..."
    # STOP: kill recording, transcribe, type
    # Kill watchdog so it stops sending notifications
    kill "$(cat "$WATCHERPIDFILE" 2>/dev/null)" 2>/dev/null
    rm -f "$WATCHERPIDFILE"
    SOX_PID=$(cat "$PIDFILE")
    rm -f "$PIDFILE"
    # Brief pause so PipeWire drains its buffer into sox before we kill it.
    # PULSE_LATENCY_MSEC=100 caps the PipeWire buffer at ~100ms; 0.15s is a safe margin.
    sleep 0.15
    kill "$SOX_PID" 2>/dev/null
    # Wait up to 2s for sox to exit gracefully. It needs to finalize the WAV
    # header (write the frame count) or whisper-cli will reject the file.
    for i in $(seq 1 20); do
        kill -0 "$SOX_PID" 2>/dev/null || break
        sleep 0.1
    done

    if [[ ! -f "$AUDIOFILE" ]] || [[ $(stat -c%s "$AUDIOFILE" 2>/dev/null) -lt 1000 ]]; then
        notify "No audio captured"
        rm -f "$AUDIOFILE"
        exit 1
    fi

    notify "Transcribing..."
    echo "$(date): transcribing" >> "$LOGFILE"

    # Clean up whisper output: strip leading/trailing whitespace per line,
    # drop blank lines, then collapse everything into a single line.
    TEXT=$("$WHISPER_CLI" \
        -m "$MODEL" \
        -t "$THREADS" \
        -f "$AUDIOFILE" \
        --no-timestamps \
        2>/dev/null | sed 's/^[[:space:]]*//; s/[[:space:]]*$//; /^$/d' | tr '\n' ' ' | sed 's/  */ /g; s/^ *//; s/ *$//')

    rm -f "$AUDIOFILE"

    if [[ -n "$TEXT" ]]; then
        echo "$(date): typing: [$TEXT]" >> "$LOGFILE"
        notify "Typing..."
        type_text "$TEXT"
    else
        notify "No speech detected"
    fi
else
    # START: begin recording
    notify "Recording..."
    echo "$(date): recording started" >> "$LOGFILE"
    # Record mono 16kHz 16-bit WAV, the format whisper expects.
    # IMPORTANT!! PULSE_LATENCY_MSEC=100 keeps the PipeWire buffer small so we don't
    # lose trailing audio (lose about 2 seconds) when we kill sox (see the sleep 0.15 above).
    # 200>&- closes the lock fd so sox doesn't inherit it.
    PULSE_LATENCY_MSEC=100 sox -d -r 16000 -c 1 -b 16 "$AUDIOFILE" 200>&- &>/dev/null &
    echo "$!" > "$PIDFILE"
    # Spawn a detached watchdog that reminds the user recording is active
    # and auto-stops after RECORDING_TIMEOUT seconds.
    #
    # setsid creates a new session so the watchdog survives after this script
    # exits. Without it, the watchdog dies with the parent and we lose the
    # timeout safety net and the "still recording" reminders. It also means
    # we can kill the watchdog independently of sox when stopping — important
    # because sox needs to stay alive briefly to finalize the WAV header.
    #
    # Variables are passed via env because the new session can't see our locals.
    _DISP="$DISPLAY" _DBUS="$DBUS_SESSION_BUS_ADDRESS" \
    _SOX_PID="$!" _PIDFILE="$PIDFILE" _WATCHERPIDFILE="$WATCHERPIDFILE" \
    _TIMEOUT="$RECORDING_TIMEOUT" _INTERVAL="$NOTIFY_INTERVAL" \
    setsid bash -c '
        export DISPLAY="$_DISP" DBUS_SESSION_BUS_ADDRESS="$_DBUS"
        start=$SECONDS
        while true; do
            sleep "$_INTERVAL"
            # Exit if sox is gone
            kill -0 "$_SOX_PID" 2>/dev/null || exit 0
            elapsed=$(( SECONDS - start ))
            # Auto-stop on timeout
            if (( elapsed >= _TIMEOUT )); then
                kill "$_SOX_PID" 2>/dev/null
                rm -f "$_PIDFILE" "$_WATCHERPIDFILE"
                notify-send -t 4000 "STT" "Recording auto-stopped after 10 min"
                exit 0
            fi
            mins=$(( elapsed / 60 ))
            secs=$(( elapsed % 60 ))
            notify-send -t 3000 "STT" "Still recording... ${mins}m ${secs}s"
        done
    ' 200>&- &
    echo "$!" > "$WATCHERPIDFILE"
fi

exec 200>&-
