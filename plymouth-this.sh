#!/usr/bin/env bash
# plymouth-this.sh — Convert an image, GIF or video into a Plymouth animation theme.
#
# Usage:
#   sudo ./plymouth-this.sh [OPTIONS] <file.png|file.gif|file.mp4>
#
# Options:
#   -n, --name    <name>       Theme display name (default: derived from input filename)
#   -d, --desc    <text>       Theme description (default: same as name)
#   -t, --ticks   <int>        Screen ticks per frame (default: 2)
#   -s, --scale   <WxH>        Scale frames to this resolution (default: input size)
#   --bg-color    <RRGGBB>     Background hex color (default: 000000)
#   --no-install               Build theme files locally only, do not install
#                              to /usr/share/plymouth/themes/ and skip rebuilding initramfs.
#   --no-rebuild               Skip 'plymouth-set-default-theme -R' (initramfs rebuild).
#   -h, --help                 Show this help and exit
#
# Requirements: ffmpeg

set -euo pipefail

# -- defaults -------------------------------------------------------
INPUT=""
THEME_NAME_INPUT=""
THEME_NAME=""
THEME_TITLE=""
THEME_DESC=""
TICKS_PER_FRAME=2
SCALE=""
BG_COLOR="000000"
DO_INSTALL=true
DO_REBUILD=true
WORK_DIR=""          # set after arguments are parsed

# -- helpers --------------------------------------------------------
die()  { echo "ERROR: $*" >&2; exit 1; }
info() { echo "==> $*"; }

sanitize_theme_id() {
    local raw="$1"
    local id
    id="$(printf '%s' "$raw" \
        | tr '[:upper:]' '[:lower:]' \
        | sed -E 's/[^a-z0-9_-]+/-/g; s/^-+//; s/-+$//')"
    [[ -n "$id" ]] || id="theme"
    printf '%s' "$id"
}

usage() {
    sed -n '2,/^# Requirements/p' "$0" | sed 's/^# \?//'
    exit 0
}

# -- argument parsing -----------------------------------------------
while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--name)
            [[ $# -ge 2 ]] || die "Missing value for $1"
            THEME_NAME_INPUT="$2"
            shift 2
            ;;
        -d|--desc)
            [[ $# -ge 2 ]] || die "Missing value for $1"
            THEME_DESC="$2"
            shift 2
            ;;
        -t|--ticks)
            [[ $# -ge 2 ]] || die "Missing value for $1"
            TICKS_PER_FRAME="$2"
            shift 2
            ;;
        -s|--scale)
            [[ $# -ge 2 ]] || die "Missing value for $1"
            SCALE="$2"
            shift 2
            ;;
        --bg-color)
            [[ $# -ge 2 ]] || die "Missing value for $1"
            BG_COLOR="$2"
            shift 2
            ;;
        --no-install)      DO_INSTALL=false;    shift   ;;
        --no-rebuild)      DO_REBUILD=false;    shift   ;;
        -h|--help)         usage ;;
        --)
            shift
            while [[ $# -gt 0 ]]; do
                if [[ -z "$INPUT" ]]; then
                    INPUT="$1"
                else
                    die "Unexpected extra argument: $1"
                fi
                shift
            done
            ;;
        -*) die "Unknown argument: $1. Use -h for help." ;;
        *)
            if [[ -z "$INPUT" ]]; then
                INPUT="$1"
            else
                die "Unexpected extra argument: $1"
            fi
            shift
            ;;
    esac
done

# -- validation ----------------------------------------------------
[[ -n "$INPUT" ]]      || die "No input file specified. Provide it as a positional argument."
[[ -f "$INPUT" ]]      || die "Input file not found: $INPUT"
[[ "$TICKS_PER_FRAME" =~ ^[0-9]+$ && "$TICKS_PER_FRAME" -ge 1 ]] \
    || die "--ticks must be a positive integer."
command -v ffmpeg  &>/dev/null || die "ffmpeg is required but not found. Install it via your system package manager."

if $DO_INSTALL; then
    [[ "$(id -u)" -eq 0 ]] \
        || die "Must run as root when installing (use --no-install to skip)."
fi

if [[ -n "$THEME_NAME_INPUT" ]]; then
    THEME_TITLE="$THEME_NAME_INPUT"
else
    file_base="$(basename -- "$INPUT")"
    file_stem="${file_base%.*}"
    if [[ "$file_stem" == "$file_base" ]]; then
        THEME_TITLE="$file_base"
    else
        THEME_TITLE="$file_stem"
    fi
    [[ -n "$THEME_TITLE" ]] || THEME_TITLE="theme"
fi

THEME_NAME="$(sanitize_theme_id "$THEME_TITLE")"

if [[ -z "$THEME_DESC" ]]; then
    THEME_DESC="$THEME_TITLE"
fi

if [[ "$THEME_NAME" != "$THEME_TITLE" ]]; then
    info "Using theme id '$THEME_NAME' (derived from name '$THEME_TITLE')."
fi

# -- extract hex color components ---------------------------------
BG_COLOR="${BG_COLOR#\#}"   # strip leading # if present
hex_to_float() {
    local dec=$(( 16#$1 ))
    # 4 decimal places: integer part and fractional part computed separately
    local int=$(( dec / 255 ))
    local frac=$(( (dec * 10000 / 255) % 10000 ))
    printf '%d.%04d' "$int" "$frac"
}
BG_R=$(hex_to_float "${BG_COLOR:0:2}")
BG_G=$(hex_to_float "${BG_COLOR:2:2}")
BG_B=$(hex_to_float "${BG_COLOR:4:2}")

# -- working directory -------------------------------------------
WORK_DIR="$(mktemp -d "/tmp/plymouth-${THEME_NAME}-XXXXXX")"
FRAMES_DIR="$WORK_DIR/frames"
mkdir -p "$FRAMES_DIR"

info "Working directory: $WORK_DIR"

# -- extract frames with ffmpeg ----------------------------------
info "Extracting frames from: $INPUT"

INPUT_EXT_LOWER="$(printf '%s' "${INPUT##*.}" | tr '[:upper:]' '[:lower:]')"
IS_STILL_IMAGE=false
case "$INPUT_EXT_LOWER" in
    png|jpg|jpeg|bmp|webp|tiff|tif)
        IS_STILL_IMAGE=true
        ;;
esac

VFILTER="fps=30"
if [[ -n "$SCALE" ]]; then
    W="${SCALE%%x*}"
    H="${SCALE##*x}"
    if $IS_STILL_IMAGE; then
        VFILTER="scale=${W}:${H}:flags=lanczos"
    else
        VFILTER="${VFILTER},scale=${W}:${H}:flags=lanczos"
    fi
fi

if $IS_STILL_IMAGE; then
    # For a single image input, create exactly one frame.
    ffmpeg -hide_banner -loglevel warning \
        -i "$INPUT" \
        -vf "$VFILTER" \
        -frames:v 1 \
        -q:v 1 \
        "${FRAMES_DIR}/frame-%04d.png"
else
    ffmpeg -hide_banner -loglevel warning \
        -i "$INPUT" \
        -vf "$VFILTER" \
        -q:v 1 \
        "${FRAMES_DIR}/frame-%04d.png"
fi

NUM_FRAMES=$(ls -1 "${FRAMES_DIR}"/frame-*.png 2>/dev/null | wc -l)
[[ "$NUM_FRAMES" -gt 0 ]] || die "ffmpeg produced no frames. Check the input file."
info "Extracted $NUM_FRAMES frames."

# -- generate .plymouth descriptor ------------------------------
PLYMOUTH_FILE="$WORK_DIR/${THEME_NAME}.plymouth"
cat > "$PLYMOUTH_FILE" <<EOF
[Plymouth Theme]
Name=${THEME_TITLE}
Description=${THEME_DESC}
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/${THEME_NAME}
ScriptFile=/usr/share/plymouth/themes/${THEME_NAME}/${THEME_NAME}.script
EOF

# -- generate .script -------------------------------------------
SCRIPT_FILE="$WORK_DIR/${THEME_NAME}.script"
cat > "$SCRIPT_FILE" <<EOF
// Auto-generated by plymouth-this.sh
// Theme: ${THEME_TITLE}  |  Frames: ${NUM_FRAMES}  |  Ticks/frame: ${TICKS_PER_FRAME}

Window.SetBackgroundTopColor(${BG_R}, ${BG_G}, ${BG_B});
Window.SetBackgroundBottomColor(${BG_R}, ${BG_G}, ${BG_B});

num_frames = ${NUM_FRAMES};

for (i = 0; i < num_frames; i++) {
    n = i + 1;
    // Build zero-padded 4-digit frame filename
    pad = "";
    if (n < 1000) pad = "0";
    if (n < 100)  pad = "00";
    if (n < 10)   pad = "000";
    frames[i] = Image("frame-" + pad + n + ".png");
}

anim_w = frames[0].GetWidth();
anim_h = frames[0].GetHeight();

sprite = Sprite();
sprite.SetImage(frames[0]);

current_frame = 0;
tick          = 0;
ticks_per_frame = ${TICKS_PER_FRAME};

fun refresh_callback() {
    sprite.SetX(Math.Int(Window.GetX() + (Window.GetWidth()  - anim_w) / 2));
    sprite.SetY(Math.Int(Window.GetY() + (Window.GetHeight() - anim_h) / 2));
    tick++;
    if (tick >= ticks_per_frame) {
        tick = 0;
        current_frame = (current_frame + 1) % num_frames;
        sprite.SetImage(frames[current_frame]);
    }
}

Plymouth.SetRefreshFunction(refresh_callback);
EOF

# -- install --------------------------------------------------
if $DO_INSTALL; then
    THEME_DEST="/usr/share/plymouth/themes/${THEME_NAME}"
    info "Installing theme to: $THEME_DEST"
    install -d "$THEME_DEST"
    cp "$PLYMOUTH_FILE" "$THEME_DEST/"
    cp "$SCRIPT_FILE"   "$THEME_DEST/"
    cp "${FRAMES_DIR}"/frame-*.png "$THEME_DEST/"

    if $DO_REBUILD; then
        info "Setting default theme and rebuilding initramfs (this may take a while)…"
        plymouth-set-default-theme -R "${THEME_NAME}"
        info "Done. Theme '${THEME_NAME}' is now active."
    else
        plymouth-set-default-theme "${THEME_NAME}"
        info "Theme set. Skipped initramfs rebuild (run 'update-initramfs -u' manually)."
    fi
else
    # Copy output files to local directory
    OUT_DIR="./${THEME_NAME}-plymouth-output"
    install -d "$OUT_DIR"
    cp "$PLYMOUTH_FILE" "$OUT_DIR/"
    cp "$SCRIPT_FILE"   "$OUT_DIR/"
    cp "${FRAMES_DIR}"/frame-*.png "$OUT_DIR/"
    info "Theme files saved locally to: $OUT_DIR (not installed)."
fi

# -- cleanup --------------------------------------------------
rm -rf "$WORK_DIR"
info "Finished."
