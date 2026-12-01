# dmgbuild settings for OneHertz.dmg. script/make_dmg.sh passes every value with -D, so
# this file holds no paths and the window's layout lives in one place, make_dmg.sh.
#
# dmgbuild writes the window's .DS_Store itself, without Finder or AppleScript, so the
# layout is the same on every Mac that builds it.
import os.path

app = defines["app"]
name = os.path.basename(app)
width, height = int(defines["width"]), int(defines["height"])
icon_y = int(defines["icon_y"])

format = "ULFO"         # lzfse-compressed and read-only, as before
filesystem = "APFS"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = defines["volume_icon"]          # the app icon, in the window's title bar
background = defines["background"]     # background.png; dmgbuild adds background@2x.png

# Finder's window bounds include its title bar, which is 32 points on macOS 27.
window_rect = ((200, 200), (width, height + 32))
default_view = "icon-view"
icon_size = 128
text_size = 13
icon_locations = {
    name: (int(defines["app_x"]), icon_y),
    "Applications": (int(defines["applications_x"]), icon_y),
}
hide_extensions = [name]
show_icon_preview = False
include_icon_view_settings = True
include_list_view_settings = False
