# Sprite pipeline

1. `python3 export_assets.py` writes every character and vehicle frame as SVG into `assets.json`
   (definitions live in `build4.py`, which reuses the car builders in `build.py`).
2. `python3 build_atlas.py assets.json ../../assets/sprites` renders each frame at 2x with
   rsvg-convert, trims it, and packs the frames into `characters.png` / `vehicles.png` with JSON indexes.

Needs Python 3, Pillow and rsvg-convert (librsvg). On Windows, run it in WSL.
Frame names match the web game (`police/carbine_aimwalk_3`, `car_police`).
