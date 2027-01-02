/Applications/Blender.app/Contents/MacOS/Blender -b -P $1 -- "$(pwd)" ${@:2} 2>&1 | grep -iE "error|Traceback|line [0-9]|Saved|^\{" | tail -8
