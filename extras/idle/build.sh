#!/bin/sh
set -eu
cd "$(dirname "$0")"
xml="$(pkg-config --variable=pkgdatadir wayland-protocols)/staging/ext-idle-notify/ext-idle-notify-v1.xml"
wayland-scanner client-header "$xml" idle.h
wayland-scanner private-code "$xml" idle.c
cc -Wall -O2 idle-events.c idle.c -o idle-events $(pkg-config --libs --cflags wayland-client)
