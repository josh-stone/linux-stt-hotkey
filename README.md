# Linux Speech-to-Text Hotkey

Turn any keyboard key into a push-to-talk dictation button. Press once to start recording, press again to transcribe and type the result into whatever window has focus.

Runs entirely locally, no cloud APIs, no data leaves your machine. Uses [whisper.cpp](https://github.com/ggerganov/whisper.cpp) for fast offline transcription.

**Linux only.** Works on both X11 and Wayland.

With GPU acceleration (CUDA), this is extremely fast, on my system I can dictate entire paragraphs and get accurate transcriptions back in about two seconds. CPU-only mode works too, but if you have an Nvidia/AMD GPU available, I highly recommend building whisper.cpp with CUDA support.

## How It Works

```
Key press (any key you choose)
  → Your DE or xbindkeys catches the keypress and runs stt-toggle.bash
  → 1st press: sox starts recording from your microphone
  → 2nd press: sox stops, whisper.cpp transcribes, xdotool types the text
```

The script records audio to a temp WAV file, runs whisper.cpp on it, cleans up the output, and simulates keyboard input to type the transcription into whatever window is focused. Desktop notifications let you know when it starts, still running, and what it's doing.

## Dependencies

Install these first (for Ubuntu, maybe adjust for your distro):

```bash
sudo apt install sox libsox-fmt-pulse xdotool xbindkeys
```

| Package | What it does |
|---------|-------------|
| `sox` + `libsox-fmt-pulse` | Records audio from your mic via PipeWire/PulseAudio |
| `xdotool` | Types the transcribed text into the focused window (X11) |
| `ydotool` | Same as xdotool but for Wayland (install this instead if you're on Wayland) |
| `xbindkeys` | Listens for a key and runs the script |
| `notify-send` | Desktop notifications (usually pre-installed) |

## Building whisper.cpp

You need to compile whisper.cpp from source. It's straightforward.

### CPU only

```bash
git clone https://github.com/ggerganov/whisper.cpp.git
cd whisper.cpp
cmake -B build
cmake --build build --config Release
```

### With CUDA (Nvidia GPU — much faster)

```bash
cmake -B build -DGGML_CUDA=ON
cmake --build build --config Release
```

If you have an Nvidia GPU, the CUDA build is worth it. Transcription goes from a couple seconds to nearly instant.

### Download a model

```bash
cd whisper.cpp
./models/download-ggml-model.sh base.en
```

This downloads `ggml-base.en.bin` (~148 MB), which is a good balance of speed and accuracy for English. If you need other languages, use `base` instead of `base.en` and pass `--language auto` or a specific language code to the script.

**Other model sizes:** `tiny.en` is faster but less accurate, `small.en` and `medium.en` are more accurate but slower. For dictation on a decent machine, `base.en` hits the sweet spot.

## Installation

### 1. Clone and set up the script

```bash
git clone https://github.com/josh-stone/linux-stt-hotkey.git
cd linux-stt-hotkey
chmod +x stt-toggle.bash
```

### 2. Edit the config

Open `stt-toggle.bash` and update the paths at the top to match where you built whisper.cpp:

```bash
WHISPER_CLI="$HOME/dev/whisper.cpp/build/bin/whisper-cli"
MODEL="$HOME/dev/whisper.cpp/models/ggml-base.en.bin"
```

### 3. Symlink into your PATH

```bash
ln -sf "$(pwd)/stt-toggle.bash" ~/.local/bin/stt-toggle.bash
```

### 4. Bind a key to the script

**Option A: Use your desktop environment's built-in shortcut settings (easier)**

Most distros (KDE, GNOME, etc.) let you add custom keyboard shortcuts. Just create a new shortcut, press your chosen key, and point it at `~/.local/bin/stt-toggle.bash`. On KDE, go to System Settings → Shortcuts → Custom Shortcuts and add a new entry.

**Option B: Use xbindkeys**

Add to `~/.xbindkeysrc`:

```
"~/.local/bin/stt-toggle.bash"
    XF86Launch1
```

Start xbindkeys:

```bash
xbindkeys
```

To autostart xbindkeys on login, create `~/.config/autostart/xbindkeys.desktop`:

```ini
[Desktop Entry]
Type=Application
Name=xbindkeys
Exec=xbindkeys
```

## Configuration

All config lives at the top of `stt-toggle.bash`:

| Variable | Default | Description |
|----------|---------|-------------|
| `WHISPER_CLI` | `$HOME/dev/whisper.cpp/build/bin/whisper-cli` | Path to the whisper.cpp binary |
| `MODEL` | `$HOME/dev/whisper.cpp/models/ggml-base.en.bin` | Path to the whisper model file |
| `THREADS` | `4` | CPU threads for transcription |
| `RECORDING_TIMEOUT` | `600` | Auto-stop recording after this many seconds (default: 10 min) |
| `NOTIFY_INTERVAL` | `30` | Show "still recording" reminder every N seconds |

## Usage

1. Press your trigger key — you'll see a "Recording..." notification
2. Speak
3. Press the key again — you'll see "Processing audio..." then "Transcribing..."
4. The transcribed text gets typed into whatever window has focus

A background watchdog sends reminder notifications while recording is active, and auto-stops after 10 minutes in case you forget.

## Debugging

```bash
# Watch X11 key events to see what your key sends:
xev -event keyboard

# Check the script's log:
cat /tmp/stt-toggle.log
```

## License

MIT
