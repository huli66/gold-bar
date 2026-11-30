# Finder layout for the read-only release image (dmgbuild settings).
files = [defines["app"]]
symlinks = {"Applications": "/Applications"}
icon_locations = {"GoldBar.app": (110, 95), "Applications": (350, 95)}
window_rect = ((200, 160), (460, 205))
icon_size = 80
default_view = "icon-view"
show_toolbar = False
show_status_bar = False
show_sidebar = False
format = "UDZO"
