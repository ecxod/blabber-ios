Blabber artwork from the blabber.im project
==========================================

Source: https://github.com/ecxod/blabber/tree/2365679c380a795fddfce46e43859d05fe48bfbd/art
Original authors: the blabber.im artwork contributors.
License: Creative Commons Attribution-ShareAlike 4.0 International.
The original license is included in LICENSE; original files are kept unchanged.

Adaptations in this fork, under the same artwork license:
- logo_android.png: reference for refined/icon.png, used for the main and
  share app icons and in-app logo.
  App icons are flattened onto the orange background, removing alpha
  so iOS can apply its own icon mask. In-app logos keep transparency.
- logo_android_2.png: resized onto opaque white for the alternate Simple icon.
- header.png: reference for refined/header.png on the About screen, preserving
  the refined aspect ratio. Visible text is exactly Blabber, with the subtitle
  XMPP.de Messenger for iOS; the old .im suffix is removed.
- flip_camera_android-black-24dp.svg: rasterized at 1x, 2x and 3x for the
  camera-switch template icon; iOS applies the button tint.

The QR background uses the Blabber logo instead of Tigase's logo.
Reproduce generated resources from the repository root with:
  python -m pip install -r Tools/artwork-requirements.txt
  python Tools/render_blabber_art.py

See sources.json for the pinned upstream commit and original file checksums.

The refined banner and main icon use built-in image_gen.imagegen to simplify
the original long shadow and refine the orange chat motif. Original input art
is preserved, and all adaptations retain CC BY-SA 4.0. Exact prompts are saved
in refined/prompts.json; original and adaptation hashes are in sources.json.
The alternate Simple icon and camera-switch SVG retain their original designs.

Later UI unification: tappable call/camera/participant controls now use semibold
SF Symbols to match the other action icons. The imported camera artwork remains
available as a source/fallback asset; the branding logos and app icons still use
the original/refined Blabber artwork described above.
