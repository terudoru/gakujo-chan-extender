"""Crop the design preview into the app screens used by the GitHub wiki.

  flutter test --dart-define=GAKUJO_IMAGE_SCALE=2 tool/design_preview/design_preview_test.dart
  flutter test --dart-define=GAKUJO_IMAGE_SCALE=2 --dart-define=GAKUJO_KAWAII=true tool/design_preview/design_preview_test.dart
  uv run --no-project --with pillow python tool/wiki_screenshots/app_screens.py <wiki>/images
"""

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "build"
FONT = ROOT / "assets/fonts/LINESeedJP-Bold.ttf"
SCALE = 2

# name: (capture, left, top, right, bottom) in logical pixels of the 1280 x 800 window.
CROPS = {
    "login": ("07-settings-login", 384, 112, 1128, 712),
    "setup": ("58-initial-setup", 360, 24, 920, 776),
    "menu": ("53-toolbar-menu-clean", 760, 0, 1280, 652),
    "toolbar-editor": ("13-toolbar-layout-editor", 360, 77, 920, 722),
    "theme-color": ("54-theme-color", 456, 164, 824, 636),
    "external-service": ("05-external-service-notice", 420, 278, 860, 522),
    "save-mode": ("14-settings-downloads", 384, 248, 1128, 520),
    "history": ("25-download-history", 360, 174, 920, 626),
    "course-materials": ("57-course-materials", 360, 190, 920, 610),
    "failed-downloads": ("26-failed-downloads", 360, 276, 920, 526),
    "drive-folder": ("22-drive-save-folder", 376, 178, 904, 622),
    "saved-assignments": ("56-saved-assignments", 360, 200, 920, 598),
    "starred": ("04-starred-notices", 360, 44, 920, 450),
    "excluded-keywords": ("19-settings-excluded-keywords", 396, 272, 884, 526),
    "deadline": ("09-settings-notifications", 384, 200, 1128, 698),
    "notification-history": ("34-notification-history-list", 360, 218, 920, 582),
    "calendar": ("27-calendar-export", 416, 140, 864, 660),
    "sync": ("52-drive-sync", 360, 24, 920, 698),
    "backup": ("16-settings-sync", 384, 228, 1128, 690),
    "data-management": ("55-data-management", 360, 204, 920, 596),
    "settings-search": ("39-settings-search-results", 0, 0, 1128, 460),
    "registration-assist": ("21-registration-assist", 0, 680, 640, 800),
}

# Centres of the default toolbar buttons, numbered in the order the wiki lists them.
TOOLBAR = [811, 876, 916, 1008, 1100, 1140, 1180, 1220, 1260]


def crop(folder, capture, box):
    image = Image.open(BUILD / folder / f"{capture}.png").convert("RGB")
    return image.crop([value * SCALE for value in box])


def save(image, path):
    # The colour picker needs every colour; the other screens are flat.
    if path.stem != "theme-color":
        image = image.quantize(256, dither=Image.Dither.NONE)
    image.save(path, optimize=True)
    print(f"{path.name}: {image.width}x{image.height}, {path.stat().st_size // 1024} KB")


def main():
    output = Path(sys.argv[1])
    for name, (capture, *box) in CROPS.items():
        save(crop("design_preview", capture, box), output / f"{name}.png")

    left, right, bar, height = 760, 1280, 40, 68
    toolbar = Image.new("RGB", ((right - left) * SCALE, height * SCALE), "white")
    toolbar.paste(crop("design_preview", "01-main", (left, 0, right, bar)), (0, 0))
    draw = ImageDraw.Draw(toolbar)
    font = ImageFont.truetype(str(FONT), 13 * SCALE)
    for number, center in enumerate(TOOLBAR, 1):
        x, y, r = (center - left) * SCALE, 54 * SCALE, 10 * SCALE
        draw.ellipse((x - r, y - r, x + r, y + r), fill="#276749")
        draw.text((x, y), str(number), font=font, fill="white", anchor="mm")
    save(toolbar, output / "toolbar.png")

    box = (0, 0, 1128, 460)
    themes = [crop(f, "08-settings-appearance", box) for f in ("design_preview", "design_preview_kawaii")]
    both = Image.new("RGB", (themes[0].width, themes[0].height * 2 + 24), "white")
    both.paste(themes[0], (0, 0))
    both.paste(themes[1], (0, themes[0].height + 24))
    save(both.resize((both.width * 3 // 4, both.height * 3 // 4), Image.Resampling.LANCZOS), output / "theme.png")


main()
