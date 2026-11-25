#!/bin/sh
# Browser MCP for host Claude sessions: start the browser on demand, then run playwright-mcp.
# stdout is the MCP channel, so all other output goes to /dev/null.
if [ "$(docker inspect -f '{{.State.Running}}' claude-browser 2>/dev/null)" != true ]; then
  docker start claude-browser >/dev/null 2>&1
  # the CDP proxy shares the browser's network namespace, so it must restart with it
  docker restart claude-browser-cdp >/dev/null 2>&1
  for _ in $(seq 20); do
    docker exec claude-browser-cdp wget -qO- http://127.0.0.1:9223/json/version >/dev/null 2>&1 && break
    sleep 1
  done
fi
touch /tmp/claude-browser-used
exec docker run -i --rm --network claude-box_internal mcr.microsoft.com/playwright/mcp --cdp-endpoint http://browser:9223
