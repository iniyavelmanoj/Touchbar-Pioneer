# Touchbar Pioneer

A 2000s car-stereo look for the MacBook Touch Bar, with a faceplate app to control it.

- **Touch Bar display** (`DeckBar/main.swift`): dot-matrix LCD showing the Music or Spotify track, an animated spectrum analyzer, CPU and network activity.
- **DeckControl app** (`DeckBar/Control/main.swift`): faceplate window with power, track, size and position keys, a volume knob and a wave display.

## Requirements

A Mac with a Touch Bar and the Swift command line tools. The build script targets Apple silicon.

## Build and install

```bash
cd DeckBar
./build.sh --install
```

This installs `DeckControl.app` into Applications. Press POWER to start the Touch Bar display.

To run only the Touch Bar display, use `./start.sh` and `./stop.sh`. Adjust the fit with `--width`, `--pad` and `--rpad`.

## Notes

- macOS asks for permission to control Music or Spotify on first use.
- Set the Control Strip to show only the volume button to give the display more room.
- The display uses private macOS Touch Bar APIs, so a macOS update could break it.
- The spectrum and wave are animations and do not react to the audio.
- Not affiliated with or endorsed by Pioneer.

## License

[MIT](LICENSE)
