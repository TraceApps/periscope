# Throwaway TigerVNC server for the live tests: the most complete open
# source RFB server (Tight, ZRLE, Hextile, Zlib, ExtendedDesktopSize with a
# screen per monitor, continuous updates, fences, the extended clipboard,
# QEMU key events, VeNCrypt). Its desktop is a colorful image, so every
# decoder has real work, and it keeps changing so updates keep coming.
# Password: periscope.
FROM alpine:3.21
RUN apk add --no-cache tigervnc imagemagick xterm xclip xrandr font-dejavu openssl
COPY start.sh /start.sh
RUN chmod +x /start.sh
EXPOSE 5900
CMD ["/start.sh"]
