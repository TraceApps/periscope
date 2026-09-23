#!/bin/sh
set -e
# -noreset matters: by default Xvfb resets the whole server, root background
# included, when its last client disconnects. xsetroot is that last client, so
# without this the red is wiped the moment it is set.
Xvfb :0 -screen 0 640x480x24 -noreset &
for _ in $(seq 1 50); do
  DISPLAY=:0 xsetroot -solid '#ff0000' 2>/dev/null && break
  sleep 0.1
done
exec x11vnc -display :0 -forever -shared -rfbport 5900 -passwd periscope -noxdamage
