#!/bin/bash
# @raycast.schemaVersion 1
# @raycast.title Slack Thread to Claude Code
# @raycast.mode silent
# @raycast.icon 🟠
# @raycast.packageName Slack
# @raycast.description Open the hovered Slack message in a new, unsent Claude Code session.

set -eu
cd "$(dirname "$0")/.."
exec .build/SlackLink claude
