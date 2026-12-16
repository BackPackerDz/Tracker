"""Finder layout read by dmgbuild. All artwork is generated locally."""
import os

app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
# Setting a custom extension flag adds FinderInfo and breaks strict signature checks.
icon = os.path.join(app, "Contents/Resources/Tracker.icns")
background = defines["background"]
window_rect = ((220, 180), (620, 360))
icon_locations = {"Tracker.app": (153, 176), "Applications": (467, 176)}
icon_size = 108
text_size = 14
format = "UDZO"
filesystem = "HFS+"
default_view = "icon-view"
include_list_view_settings = False
