#!/bin/sh
# attach to (or create) the tmux session inside claude-box
exec docker exec -it claude-box tmux new -As main
