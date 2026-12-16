The picture in the frame on the wall of the desktop-vinyl scenes is `frame-lyt.png` here.

To render the scenes with a picture of your own, without committing it:

    LYT_FRAME_ART=/path/to/picture.png /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
      -P Scenes/build.py -- afternoon mid "$HOME/Library/Application Support/io.github.tsk78.lyt/Scenes/afternoon-mid" 128 2560

Lyt uses scenes in that Application Support folder before the ones it ships with.
