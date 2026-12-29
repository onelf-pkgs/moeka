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

- **One file, two commands.** `moeka` is the editor; `moeka-x11` is
  upstream's "Open with X11 system decorations" launcher, which the
  desktop entry offers as an action. A symlink named for the command, or `ONELF_ENTRYPOINT`, picks one.
- **The binary is rebuilt with one patch.** In upstream's build, PDF
  and PNG export time out because the export never notices that its
  page loaded. `patches/` fixes that on the commit upstream's binary
  was built from. Everything else, including the servers for SSH
  workspaces, comes from upstream's Linux archives, checked against
  the SHA-256 in `package.toml`.
- **The XCB/XKB libraries stay bundled.** The binary links only
  `libxcb`, `libxkbcommon` and `libxkbcommon-x11`, which upstream
  ships in `lib/` with an `$ORIGIN/lib` RUNPATH; the archive's layout
  carries over unchanged.
- **Wayland, Vulkan and fontconfig stay the host's.** The binary
  reaches them through dlopen: Wayland and Vulkan for rendering,
  fontconfig for text.
- **PDF and PNG export work without WebKitGTK on the host.** The first
  launch fetches the shared
  [webkit](https://github.com/onelf-pkgs/webkit) set, about 80 MB,
  verified against the pinned BLAKE3, and needs a network connection
  unless a package manager installed the set already.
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
