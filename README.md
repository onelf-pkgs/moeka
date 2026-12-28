# moeka

[Moeka](https://moeka.app) packed for [onelf](https://github.com/QaidVoid/onelf)
packages: the local-first Markdown editor as one file per architecture,
instead of a zip archive to extract and `cd` into. The application is
upstream's and its [README](https://github.com/MoekaProject/moeka)
describes it; this repository only repacks it.

| | |
|---|---|
| Description | A local-first Markdown editor with live rendering, workspaces, and native desktop tools |
| Upstream | <https://github.com/MoekaProject/moeka> |
| License | GPL-3.0-or-later |

## What is different from upstream's archive

- **One file, four commands.** `moeka` is the editor; `moeka-x11` is
  upstream's "Open with X11 system decorations" launcher, which the
  desktop entry offers as an action. `moeka-webkit` and
  `moeka-webkit-x11` are the same two with WebKitGTK for export. A
  symlink named for the command, or `ONELF_ENTRYPOINT`, picks one.
- **No compilation.** Upstream ships the built binary in its Linux
  archives; what upstream releases is what this carries, checked
  against the SHA-256 in `package.toml`.
- **The XCB/XKB libraries stay bundled.** The binary links only
  `libxcb`, `libxkbcommon` and `libxkbcommon-x11`, which upstream
  ships in `lib/` with an `$ORIGIN/lib` RUNPATH; the archive's layout
  carries over unchanged.
- **Wayland, Vulkan and fontconfig stay the host's.** The binary
  reaches them through dlopen: Wayland and Vulkan for rendering,
  fontconfig for text.
- **WebKitGTK for PDF/PNG export is opt-in.** `moeka-webkit` and
  `moeka-webkit-x11` fetch the shared
  [webkit](https://github.com/onelf-pkgs/webkit) set at launch, about
  100 MB, verified against the pinned BLAKE3. `moeka` and `moeka-x11`
  use the host's `libwebkit2gtk-4.1` (or 4.0), and export reports an
  error when it is missing.
  The two `-webkit` commands need the host's own Vulkan for now: the
  set carries `libEGL`, which keeps the launch from fetching the
  gl-vulkan build below.
- **GL and Vulkan drivers come from the [mesa](https://github.com/onelf-pkgs/mesa)
  gl-vulkan build** on hosts without a usable stack, fetched at launch
  and verified against the pinned BLAKE3.
- **A software Vulkan fallback is bundled.** Mesa's lavapipe with the
  org's minimal LLVM joins `lib/`, and its ICD manifest is named
  through `VK_ADD_DRIVER_FILES`, so the loader appends it after the
  host's drivers: a real GPU still wins, and a GPU-less VM gets a
  device anyway.
- **A menu entry with upstream's icon**, opening `moeka` and offering
  the X11 action.
- **It updates itself.** The bundle fetches the latest release's asset
  for its architecture, downloading only what changed, and accepts only
  updates signed with the key in `update.pub`.

## Troubleshooting

Moeka is a GPUI application: Vulkan is the only renderer. The bundle
carries lavapipe as a fallback, so even a GPU-less host gets a device;
a host with its own drivers — including a software ICD it installed —
keeps them, since the bundled one enumerates last. When several Vulkan
devices are
visible and the wrong one is picked, `ZED_DEVICE_ID=0x<device id>`
forces GPUI's device selection; upstream's `ZED_HEADLESS=1` selects the
headless platform, which cannot open windows.

## Building

```sh
podman run --rm -v "$PWD:/src" -v "$(command -v onelf):/usr/local/bin/onelf:ro" -w /src \
  ghcr.io/void-linux/void-glibc:latest sh build.sh
```

`test.sh` verifies the packed file, its contents and its desktop
entry in the same container.
