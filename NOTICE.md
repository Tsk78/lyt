# Credits and third-party notices

## backlit (MIT)

Lyt started as a native rewrite of the idea behind **backlit**, a browser app by Vedant Soni
(https://github.com/VedSoni-dev/backlit). Three small pieces of maths were ported from it to Swift:
the LRC lyrics reader (`LytCore/Sources/LytCore/Lyrics.swift`), the album-art colour picker (`ArtPalette.swift`)
and the beat meter's constants (`BeatMeter.swift`). Everything else in this repository was written for Lyt.

    MIT License

    Copyright (c) 2026 backlit contributors

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.

## GeoNames (CC BY 4.0)

`Lyt/Resources/places-geonames.tsv` is trimmed from GeoNames' `cities15000` file (https://www.geonames.org),
licensed under Creative Commons Attribution 4.0 (https://creativecommons.org/licenses/by/4.0/). Trimmed by
`tools/trim-geonames.py`.

## Unsplash photos (Unsplash License)

The Rain style's views through the window, in `Lyt/RainViews/`, are photos from Unsplash used under the
Unsplash License (https://unsplash.com/license). Each photographer is named in `Lyt/RainViews/CREDITS.md`.

## Services used at run time

- Lyrics come from **LRCLIB** (https://lrclib.net). Only a song's title, artist and length are sent.
- Covers for songs whose player doesn't supply one come from Apple's public iTunes Search API.
- Maps in the Map style and Thread location cards are drawn by Apple's MapKit.
- The turntable's Up next shelf, only once you sign in, reads your queue from the **Spotify Web API**
  (https://developer.spotify.com), with your own developer app's client ID.
