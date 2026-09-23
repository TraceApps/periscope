# Throwaway VNC server with a solid red desktop, for the colour-order test.
FROM alpine:3.21
RUN apk add --no-cache x11vnc xvfb xsetroot
COPY start.sh /start.sh
RUN chmod +x /start.sh
EXPOSE 5900
CMD ["/start.sh"]
