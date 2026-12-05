Synthetic regression fixtures, created for this project; no private/user media.
rotated-photo.jpg: 1600x800 green/orange rectangles, EXIF orientation 6.
quiet-loud.wav: mono PCM16, 16 kHz, one second 440 Hz, amplitude 0.08 then 0.8.
quiet-loud.m4a: AAC encoding of that signal at 32 kbit/s.
test-video.mp4: 160x90 orange frames, H.264, 2 fps, duration 1.5 seconds.
Generated locally using Pillow and FFmpeg (imageio-ffmpeg); tests use Apple ImageIO
and AVFoundation to decode these files, rather than validating FFmpeg's output.
