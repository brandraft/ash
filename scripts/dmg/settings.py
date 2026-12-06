# dmgbuild settings for Ash.dmg (see scripts/make-dmg.sh).
# The window is 600 x 400 points, matching Resources/dmg-background.tiff.
app = defines["app"]
format = "ULFO"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = defines["icon"]
background = defines["background"]
window_rect = ((660, 340), (600, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False
arrange_by = None
icon_size = 128
text_size = 13
# Centers of the icons, over the arrow in the background.
icon_locations = {"Ash.app": (150, 190), "Applications": (450, 190)}
