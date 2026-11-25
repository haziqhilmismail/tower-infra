#!/bin/sh
# Stop the browser after 30 minutes with no playwright-mcp client (host or claude-box).
if pgrep -f 'cdp-endpoint http://browser:9223' >/dev/null; then
  touch /tmp/claude-browser-used
elif [ -z "$(find /tmp/claude-browser-used -mmin -30 2>/dev/null)" ]; then
  docker stop claude-browser-cdp claude-browser >/dev/null 2>&1
fi
