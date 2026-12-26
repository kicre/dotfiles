#!/usr/bin/env bash
set -euo pipefail

scheme=$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null | tr -d "'")
if [[ "$scheme" == "prefer-dark" ]]; then
    printf '{"text":"󰖔","tooltip":"当前：暗色主题 · 点击切换","class":"dark"}\n'
else
    printf '{"text":"󰖙","tooltip":"当前：亮色主题 · 点击切换","class":"light"}\n'
fi
