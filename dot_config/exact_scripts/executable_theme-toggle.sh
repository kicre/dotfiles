#!/usr/bin/env bash
set -euo pipefail

current_scheme=$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null | tr -d "'")
current_theme=$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null | tr -d "'")
[[ -n "$current_theme" ]] || current_theme=$(sed -n 's/^gtk-theme-name=//p' "$HOME/.config/gtk-3.0/settings.ini" 2>/dev/null | head -1)

case "$current_theme" in
    *-Dark*) light_theme=${current_theme/-Dark/-Light}; dark_theme=$current_theme ;;
    *-Light*) dark_theme=${current_theme/-Light/-Dark}; light_theme=$current_theme ;;
    *) light_theme=$current_theme; dark_theme=$current_theme ;;
 esac

if [[ "$current_scheme" == "prefer-dark" ]]; then
    next=light
    gtk_theme="$light_theme"
    prefer_dark=0
    color_scheme="prefer-light"
else
    next=dark
    gtk_theme="$dark_theme"
    prefer_dark=1
    color_scheme="prefer-dark"
fi

for settings in "$HOME/.config/gtk-3.0/settings.ini" "$HOME/.config/gtk-4.0/settings.ini"; do
    [[ -f "$settings" ]] || continue
    if grep -q '^gtk-theme-name=' "$settings"; then
        sed -i "s/^gtk-theme-name=.*/gtk-theme-name=$gtk_theme/" "$settings"
    else
        printf 'gtk-theme-name=%s\n' "$gtk_theme" >> "$settings"
    fi
    if grep -q '^gtk-application-prefer-dark-theme=' "$settings"; then
        sed -i "s/^gtk-application-prefer-dark-theme=.*/gtk-application-prefer-dark-theme=$prefer_dark/" "$settings"
    else
        printf 'gtk-application-prefer-dark-theme=%s\n' "$prefer_dark" >> "$settings"
    fi
done

theme_dir="/usr/share/themes/$gtk_theme/gtk-4.0"
if [[ -d "$theme_dir" ]]; then
    ln -sfn "$theme_dir/assets" "$HOME/.config/gtk-4.0/assets"
    ln -sfn "$theme_dir/gtk.css" "$HOME/.config/gtk-4.0/gtk.css"
    ln -sfn "$theme_dir/gtk-dark.css" "$HOME/.config/gtk-4.0/gtk-dark.css"
fi

gsettings set org.gnome.desktop.interface gtk-theme "$gtk_theme"
gsettings set org.gnome.desktop.interface color-scheme "$color_scheme"

"$HOME/.config/scripts/awww_randomize.sh" --apply >/dev/null

if pgrep -x waybar >/dev/null; then
    pkill -x waybar
    sleep 0.2
    niri msg action spawn -- waybar >/dev/null 2>&1 || setsid -f waybar >/dev/null 2>&1
fi

notify-send -a theme "主题已切换" "当前：$next" 2>/dev/null || true
