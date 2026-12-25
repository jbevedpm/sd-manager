#!/bin/sh
# Makes app/Resources/AppIcon.icns from the mark in app/Sources/PTLMuninn/SDMark.swift.
set -eu
cd "$(dirname "$0")"
W=$(mktemp -d)
swiftc -o "$W/make-icon" ../../app/Sources/PTLMuninn/SDMark.swift make-icon/main.swift
"$W/make-icon" "$W/AppIcon.iconset"
iconutil -c icns -o ../../app/Resources/AppIcon.icns "$W/AppIcon.iconset"
echo "Made app/Resources/AppIcon.icns"
