#!/bin/sh
# SECURITY picks the sign-in (VncAuth, None, TLSVnc, X509Vnc, X509Plain...).
# SCREENS=2 splits the desktop into two monitors side by side.
set -e
mkdir -p /root/.vnc
echo periscope | vncpasswd -f > /root/.vnc/passwd
chmod 600 /root/.vnc/passwd
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj /CN=periscope-test \
  -keyout /root/key.pem -out /root/cert.pem 2>/dev/null
echo 'periscope:periscope' > /root/plain
GEOMETRY=${GEOMETRY:-1280x800}
Xvnc :1 -geometry "$GEOMETRY" -depth 24 -rfbport 5900 -rfbauth /root/.vnc/passwd \
  -SecurityTypes "${SECURITY:-VncAuth}" -X509Cert /root/cert.pem -X509Key /root/key.pem \
  -PlainUsers periscope -pam_service login \
  -AlwaysShared -AcceptSetDesktopSize -SendCutText -AcceptCutText &
sleep 2
export DISPLAY=:1
if [ "${SCREENS:-1}" = 2 ]; then
  W=${GEOMETRY%x*}; H=${GEOMETRY#*x}; HALF=$((W / 2))
  xrandr --setmonitor left "${HALF}/300x${H}/200+0+0" VNC-0 || true
  xrandr --setmonitor right "${HALF}/300x${H}/200+${HALF}+0" none || true
fi
set +e
magick -size "$GEOMETRY" plasma:fractal /tmp/bg.png
magick display -window root /tmp/bg.png
# Something always changing, so there is always an update to send.
exec xterm -geometry 30x3+20+20 -e sh -c 'i=0; while :; do echo "frame $i"; i=$((i + 1)); sleep 0.5; done'
