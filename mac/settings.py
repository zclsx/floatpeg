import struct
import sys
from pathlib import Path

from ds_store import DSStore
from mac_alias import Alias, Bookmark
from mac_alias.bookmark import (
    Data,
    URL,
    kBookmarkVolumeProperties,
    kBookmarkVolumeURL,
    kCFURLVolumeIsDiskImage,
    kCFURLVolumeIsInternal,
    kCFURLVolumeIsRemovable,
    kCFURLVolumeIsEjectable,
)


def disk_image_bookmark(background):
    bookmark = Bookmark.for_file(str(background))
    properties = bookmark[kBookmarkVolumeProperties].bytes
    flags, mask, extra = struct.unpack("<QQQ", properties)
    flags &= ~kCFURLVolumeIsInternal
    flags |= kCFURLVolumeIsDiskImage | kCFURLVolumeIsRemovable | kCFURLVolumeIsEjectable
    bookmark[kBookmarkVolumeProperties] = Data(struct.pack("<QQQ", flags, mask, extra))
    bookmark[kBookmarkVolumeURL] = URL(background.parent.as_uri() + "/")
    return bookmark


def layout(volume):
    background = volume / ".background.tiff"
    with DSStore.open(str(volume / ".DS_Store"), "w+") as store:
        view = store["."]
        view["vSrn"] = ("long", 1)
        view["icvl"] = ("type", b"icnv")
        view["bwsp"] = {
            "WindowBounds": "{{200, 150}, {620, 358}}",
            "ContainerShowSidebar": False,
            "PreviewPaneVisibility": False,
            "ShowSidebar": False,
            "SidebarWidth": 180,
            "ShowToolbar": False,
            "ShowTabView": False,
            "ShowStatusBar": False,
            "ShowPathbar": False,
        }
        view["icvp"] = {
            "viewOptionsVersion": 1,
            "backgroundType": 2,
            "backgroundColorRed": 1.0,
            "backgroundColorGreen": 1.0,
            "backgroundColorBlue": 1.0,
            "backgroundImageAlias": Alias.for_file(str(background)).to_bytes(),
            "arrangeBy": "none",
            "gridOffsetX": 0.0,
            "gridOffsetY": 0.0,
            "gridSpacing": 100.0,
            "iconSize": 128.0,
            "textSize": 13.0,
            "labelOnBottom": True,
            "showIconPreview": False,
            "showItemInfo": False,
            "scrollPositionX": 0.0,
            "scrollPositionY": 0.0,
        }
        view["pBBk"] = disk_image_bookmark(background)
        store["FloatPeg.app"]["Iloc"] = (145, 172)
        store["Applications"]["Iloc"] = (475, 172)


if __name__ == "__main__":
    layout(Path(sys.argv[1]).resolve())
