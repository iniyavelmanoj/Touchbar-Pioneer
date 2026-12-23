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

### Make room on the Touch Bar

The default width (985) assumes the Control Strip is cut down to just the volume button. To hide the brightness and other controls on the right side:

1. Open System Settings, go to **Keyboard**, and click **Touch Bar Settings…**.
2. Click **Customize Control Strip…**.
3. Drag every button off the Touch Bar except Volume, then click **Done**.
4. If **Touch Bar shows** is set to **Expanded Control Strip**, change it to **App Controls**.

**Want to keep those controls?** Skip these steps and make the display narrower instead. Press **SIZE-** in DeckControl, or run:

```bash
./start.sh --width 750
```

Raise or lower the number until nothing is cut off.

## Notes

- macOS asks for permission to control Music or Spotify on first use.
- To give the display more room, set the Control Strip to show only the volume button (see [Make room on the Touch Bar](#make-room-on-the-touch-bar)).
- The width can be customized if you would rather keep the brightness and other controls. Use `--width`, or the SIZE keys in DeckControl.
- The display uses private macOS Touch Bar APIs, so a macOS update could break it.
- The spectrum and wave are animations and do not react to the audio.
- Not affiliated with or endorsed by Pioneer.

## License

[MIT](LICENSE)
