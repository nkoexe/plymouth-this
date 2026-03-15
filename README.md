# plymouth-this.sh

Convert an image, GIF, or video into a Plymouth boot animation theme.

## Usage

All-in-one from file to bootsplash:

```bash
sudo plymouth-this.sh cat.gif  # reboot to watch me go!
```

Build theme files locally only (no initramfs rebuild):

```bash
plymouth-this.sh --no-install dog.mp4  # outputs to ./<theme-name>-plymouth-output/
```

## Options

- `--name <str>`: theme name (default: derived from input filename)
- `--desc <str>`: theme description (default: same as name)
- `--ticks <int>`: ticks per frame (default: `2`)
- `--scale <WxH>`: scale output frames (default: input size)
- `--bg-color <RRGGBB>`: background color (default: `000000`)
- `--no-rebuild`: skip initramfs rebuild but still install theme files
- `--no-install`: build theme files locally only and skip initramfs rebuild

## Notes

- Image or animation will be centered on screen. For fullscreen, choose a scale matching your resolution (e.g. `--scale 1920x1080`).
- When installed, files go to `/usr/share/plymouth/themes/<theme-name>`.
- I personally use Tenor or YouTube as sources, following is a list of stuff that I've found great:
  - BMO doing a little dance
  - Windows XP Gangster Edition
  - Cat with loading circle on forehead
