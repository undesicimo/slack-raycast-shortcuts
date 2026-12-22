#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
/usr/bin/swiftc Sources/main.swift -o .build/SlackLink.new
for mode in copy codex claude; do
  .build/SlackLink.new "$mode" --test
done
mv .build/SlackLink.new .build/SlackLink
printf '\nReady. Add this Script Directory in Raycast:\n%s/commands\n' "$PWD"
