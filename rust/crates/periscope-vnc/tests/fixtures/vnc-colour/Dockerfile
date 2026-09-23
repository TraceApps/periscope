# Throwaway VNC server with a solid red desktop, for the colour-order and
# clipboard tests. xclip and xprop let the clipboard test set the X selection
# and read the cut buffer.
FROM alpine:3.21
RUN apk add --no-cache x11vnc xvfb xsetroot xclip xprop
COPY start.sh /start.sh
RUN chmod +x /start.sh
EXPOSE 5900
CMD ["/start.sh"]
