The tray icons as ARGB32 pixels (network byte order), for panels that don't
find the named icons. Made from ../*.svg with the text colour set to teal
(#2fbfb0), at 22, 44 and 64 pixels:

    sed 's/color: #232629;/color: #2fbfb0;/' ../NAME.svg > /tmp/NAME.svg
    rsvg-convert -w SIZE -h SIZE /tmp/NAME.svg -o /tmp/NAME-SIZE.png
    magick /tmp/NAME-SIZE.png -depth 8 RGBA:/tmp/NAME-SIZE.rgba
    # then each pixel's bytes from R,G,B,A to A,R,G,B
