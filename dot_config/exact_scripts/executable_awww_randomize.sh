#!/bin/sh
# Changes the wallpaper to a randomly chosen image in a given directory
# at a set interval.

DEFAULT_INTERVAL=300 # In seconds
DEFAULT_WALLPAPER_DIR="${HOME}/Pictures/wallpapers"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/awww_randomize"
LAST_IMAGE_FILE="${STATE_DIR}/last-image"
DEFAULT_COLOR="#d5c1cf"

apply_theme() {
	scheme=$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null | tr -d "'")
	[ "$scheme" = "prefer-dark" ] && mode=dark || mode=light
	if [ -n "${1:-}" ]; then
		matugen image "$1" -t scheme-rainbow -m "$mode"
	else
		matugen color hex "$DEFAULT_COLOR" -m "$mode"
		# matugen color hex "$DEFAULT_COLOR" -t scheme-rainbow -m "$mode"
	fi
}

if [ "${1:-}" = "--apply" ]; then
	img=$(awww query 2>/dev/null | sed -n 's/.*currently displaying: image: //p' | head -1)
	[ -n "$img" ] || img=$(cat "$LAST_IMAGE_FILE" 2>/dev/null)
	apply_theme "$img"
	exit 0
fi

WALLPAPER_DIR="${1:-$DEFAULT_WALLPAPER_DIR}"

if [ ! -d "$WALLPAPER_DIR" ]; then
	printf "Usage:\n\t\e[1m%s\e[0m \e[4mDIRECTORY\e[0m [\e[4mINTERVAL\e[0m]\n" "$0"
	printf "\tChanges the wallpaper to a randomly chosen image in DIRECTORY every\n\tINTERVAL seconds (or every %d seconds if unspecified)." "$DEFAULT_INTERVAL"
	exit 1
fi

# See awww-img(1)
RESIZE_TYPE="crop"
export AWWW_TRANSITION_FPS="${AWWW_TRANSITION_FPS:-60}"
export AWWW_TRANSITION_STEP="${AWWW_TRANSITION_STEP:-2}"

while true; do
	find "$WALLPAPER_DIR" -type f \
	| while read -r img; do
		echo "$(</dev/urandom tr -dc a-zA-Z0-9 | head -c 8):$img"
	done \
	| sort -n | cut -d':' -f2- \
	| while read -r img; do
		awww img --resize="$RESIZE_TYPE" "$img"
		mkdir -p "$STATE_DIR"
		printf '%s\n' "$img" > "$LAST_IMAGE_FILE"
		apply_theme "$img"
		sleep "${2:-$DEFAULT_INTERVAL}"
	done
done
