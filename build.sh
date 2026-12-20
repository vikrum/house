#!/bin/bash
set -eu
cd "$(dirname "$0")"
swift build -c release
app=House.app/Contents
mkdir -p "$app/MacOS" "$app/Resources" .build/House.iconset
cp -f .build/release/House "$app/MacOS/"
cp -f Packaging/Info.plist "$app/"
cp -f .build/checkouts/swift-markdown/{LICENSE,NOTICE}.txt "$app/Resources/"
cp -f .build/checkouts/swift-cmark/COPYING "$app/Resources/"
swift Packaging/Icon.swift
iconutil -c icns .build/House.iconset -o "$app/Resources/House.icns"
codesign --force --sign - House.app
codesign --verify --strict House.app
