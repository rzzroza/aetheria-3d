# visual_check

Vision-free visual regression harness for the Godot 4.7 project: it renders the
main scene on this GPU-less machine (software Vulkan "lavapipe" under xvfb, ~1.2 s/frame),
saves PNG shots at chosen frames, then checks them *numerically* - no one looks at
the images. `analyze.gd` downsamples each shot to 64x36 and computes mean luminance,
luminance variance, unique color count and the pairwise mean-abs-diff between
consecutive shots; it exits non-zero if any shot is near-black (mean < 0.03) or flat
(variance < 1.0), or if two consecutive shots that come from different frame numbers
are identical (diff < 0.01) - i.e. a frozen screen. `run.sh` copies the project to a
temp dir (never runs Godot inside the repo, so other agents' import cache stays
untouched), runs capture under xvfb, runs the analysis and prints PASS/FAIL; the temp
dir with logs and shots is kept on failure and deleted on success. Run it with
`./tools/visual_check/run.sh` (options: `--frames 10,60,120,240`, `--godot BIN`,
`--project DIR`; env `GODOT_BIN`, `XVFB_RUN`). PASS means: every shot rendered, none is
black or flat, and the sequence actually changes over time - it catches broken,
blank or frozen rendering only; aesthetic judgment still needs a human.
