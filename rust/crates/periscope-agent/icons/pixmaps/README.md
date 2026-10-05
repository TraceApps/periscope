The tray icons as ARGB32 pixels (network byte order), for panels that don't
find the named icons. Made from ../*.svg (their default color teal, #2fbfb0; the dot at the
bottom right: green connected, red recording, amber asking to connect;
faded: no way to the server), at 22, 44 and 64 pixels:

    rsvg-convert -w SIZE -h SIZE ../NAME.svg -o /tmp/NAME-SIZE.png
    magick /tmp/NAME-SIZE.png -depth 8 RGBA:/tmp/NAME-SIZE.rgba
    # then each pixel's bytes from R,G,B,A to A,R,G,B
