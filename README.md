# Fire HD 10 (trona) — persistent root across Fire OS updates

Keeping [SnuSnuRoot](https://github.com/voidnullvalue/SnuSnuRoot) persistent
root working on the Amazon Fire HD 10 2021 (KFTRWI / trona) as Amazon ships
new Fire OS builds.

## Coverage

Every Fire OS build can move `selinux_enforcing` in the kernel, so each build
needs its own carrier address (see the table in
[docs/symbol-extraction.md](docs/symbol-extraction.md)) and an exact-build
gate. This repo collects the per-build work:

| Build | Status |
| --- | --- |
| PS7331.4494N (incremental `0031575871108`, kernel 4.4.146+ built 2026-11-05) | **covered** — everything below documents this build |

The current patches and docs are written against 4494N; the same procedure
(firmware image → symbol recovery → carrier rebuild → gate update) adds each
new build as it arrives.

## The problem

SnuSnuRoot's hwbinder carrier writes NULL to `selinux_enforcing` at a
**hardcoded kernel address**. The 4494N update rebuilt the kernel and moved
the variable, so the shipped carrier (address `0xffffff8009971668`, correct
for PS7331.4460N/4463N) silently wrote to a stale location: the write primitive
returned success but SELinux stayed Enforcing, and unattended root restoration
never completed. A bootloader-locked, non-debuggable device gives you no
`/proc/kallsyms` access, so the new address has to be recovered offline — see
[docs/symbol-extraction.md](docs/symbol-extraction.md).

> **Safety warning:** the carrier writes to one fixed kernel address. If that
> address is wrong for *your* build, the write lands somewhere else in kernel
> memory — with effects ranging from nothing to instability or a panic. Verify
> your exact build (`Build.DISPLAY` + `Build.VERSION.INCREMENTAL`) and derive
> the address from your own firmware image before running anything. The
> persistence-app gate in
> [patches/0002](patches/0002-persistence-app-exact-build-gate.patch) exists
> to make the exploit refuse to run on any other build.

## What is in this repo

| Path | Contents |
| --- | --- |
| [docs/symbol-extraction.md](docs/symbol-extraction.md) | Recover `selinux_enforcing` from the official firmware image, offline, with two independent anchors |
| [docs/4494N-behavior-notes.md](docs/4494N-behavior-notes.md) | Boot-timing differences vs 4460N/4463N and the reliability measures that follow |
| [docs/firmware.md](docs/firmware.md) | Official firmware image provenance + hashes |
| [patches/0001-carrier-selinux-enforcing-address-PS7331.4494N.patch](patches/0001-carrier-selinux-enforcing-address-PS7331.4494N.patch) | Carrier: `SELINUX_ENFORCING_ADDRESS` for 4494N (+ musl `sys/types.h` build fix) |
| [patches/0002-persistence-app-exact-build-gate.patch](patches/0002-persistence-app-exact-build-gate.patch) | Persistence app: gate the native write to the exact `Build.DISPLAY` + `INCREMENTAL`; also delays the post-boot native attempt from 5 s to 45 s (see notes below) |
| [patches/0003-phase-b-live-waiter-evidence.patch](patches/0003-phase-b-live-waiter-evidence.patch) | root_poc/reroot: accept a consumed-but-live `time_update` waiter with `/proc/*/cmdline` evidence |
| [patches/0004-waiter-magisk-boot-stages.patch](patches/0004-waiter-magisk-boot-stages.patch) | waiter: run `magisk --service` / `--boot-complete` after restore so `service.d` scripts start unattended |
| [tools/d8-wrapper.sh](tools/d8-wrapper.sh) | Thin wrapper to run Google's `r8.jar` as the `d8` dexer needed by the persistence-app build |

## Usage / reproduction

### 0. Terminology (from SnuSnuRoot)

- **carrier**: the uid-10100 `amazon_app` process that performs the hwbinder
  stateful leak (`HWBINDER_STATEFUL`, result `0x5000000000000000` on success)
  and the NULL write (`HWBINDER_STATEFUL_WRITE`, result `0x51...`).
- **Phase B**: SnuSnuRoot's host-driven post-reboot stage
  (`scripts/reroot_after_boot.sh`), which starts the carrier and verifies
  Permissive.
- **`w/b` / time_update waiter**: the uid-0 shell SnuSnuRoot arms through the
  `persist.sys.saved_time` boot parser; it waits for Permissive, starts the
  loopback root shell on `127.0.0.1:4325`, and restores Magisk.
- **`runme.sh arm` / `VERIFY_OK`**: arm the unattended re-root chain, and the
  post-reboot verification that must print `VERIFY_OK`.

### 1. Prerequisites

- The tablet: Fire HD 10 2021, **PS7331.4494N**, incremental `0031575871108`
  (check with `adb shell getprop ro.build.display.id` /
  `ro.build.version.incremental`).
- ADB access (USB debugging).
- Host toolchains: `aarch64-linux-musl-gcc` (standalone carrier), Android
  NDK r26+ with API-28 clang (JNI `.so`), JDK with `javac`/`keytool`,
  `aapt2`, `d8` (or [tools/d8-wrapper.sh](tools/d8-wrapper.sh) plus
  Google's `r8.jar`), `apksigner`, and `android.jar` for API 28.
- Python with `capstone` (address verification) and
  [vmlinux-to-elf](https://github.com/marin-m/vmlinux-to-elf) (symbol
  extraction).

### 2. Apply the patches

The patches were generated against SnuSnuRoot at commit `9a9f5bf`
("Revert 'Add modular root flow and firmware safety gates'"):

```sh
git clone https://github.com/voidnullvalue/SnuSnuRoot.git
cd SnuSnuRoot
git checkout 9a9f5bf
git am /path/to/firehd10-4494N-root/patches/*.patch
# or: for p in /path/to/firehd10-4494N-root/patches/*.patch; do git apply "$p"; done
```

### 3. Derive the kernel address and rebuild

Follow [docs/symbol-extraction.md](docs/symbol-extraction.md) to confirm
`selinux_enforcing = 0xffffff8009969668` for your own image, then rebuild the
three carrier artifacts and the persistence APK:

```sh
CC_AARCH64=<aarch64-musl-gcc> ANDROID_NDK_HOME=<ndk> \
  ./poc/hwbinder-secctx-exploit/build.sh
cp poc/hwbinder-secctx-exploit/build/controlled_target \
   prebuilt/device/arm64-v8a/snusnu_hwbinder_root
cp poc/hwbinder-secctx-exploit/build/arm64-v8a/libhwbinder_target.so \
   prebuilt/device/arm64-v8a/libhwbinder_target.so
cp poc/hwbinder-secctx-exploit/build/armeabi-v7a/libhwbinder_target.so \
   prebuilt/device/armeabi-v7a/libhwbinder_target.so
# refresh the three prebuilt/SHA256SUMS entries
ANDROID_JAR=<android-28.jar> D8=<d8 or d8-wrapper.sh> \
  ./poc/snusnu-persist-app/build.sh
cp poc/snusnu-persist-app/build/snusnu-persistence.apk prebuilt/
```

### 4. Run the chain

```sh
ANDROID_SERIAL=<serial> ./runme.sh doctor
ANDROID_SERIAL=<serial> ./runme.sh root      # stages, reboots, runs Phase B
ANDROID_SERIAL=<serial> ./runme.sh bootstrap # Magisk runtime on /sbin
ANDROID_SERIAL=<serial> ./runme.sh manager   # Magisk Manager + su policy
ANDROID_SERIAL=<serial> ./runme.sh arm       # unattended persistence
adb reboot && ANDROID_SERIAL=<serial> ./runme.sh verify
```

Expect `VERIFY_OK`. An ENODATA leak miss (`0x5000003d...`) means that boot's
one-shot is consumed and cannot be reused until the next reboot — reboot the
tablet and run the flow again; see
[docs/4494N-behavior-notes.md](docs/4494N-behavior-notes.md).

### 5. Optional: OTA blocking

On the tablet, as root, to stop silent updates from undoing root:

```sh
pm disable-user --user 0 com.amazon.device.software.ota
pm disable-user --user 0 com.amazon.device.software.ota.override
pm disable-user --user 0 com.amazon.kindle.otter.oobe.forced.ota
```

### Timing change inside patch 0002

The persistence app's post-`boot_completed` delay before launching the native
carrier was raised from 5 s to 45 s: on 4494N the framework is still settling
at +5 s, which correlated with early ENODATA misses. 45 s gives a stable
window. If you re-derive an address for a different build, re-test this value.

## Result on the target device

- Leak `0x5000000000000000`, write `0x5100000000000000`, `getenforce=Permissive`
- Full Magisk userspace + `su` from adb shell
- `runme.sh arm` → unattended re-root across reboots (`VERIFY_OK`, reproduced
  repeatedly)
- User `/data/adb/service.d/` scripts now started on every autonomous boot we
  observed, surviving reboots

## Credits

- [SnuSnuRoot](https://github.com/voidnullvalue/SnuSnuRoot) — the underlying
  exploit chain (CVE-2024-31317 zygote injection → hwbinder stateful
  leak/write → userspace Magisk).
- [wjdob/firehd11g-unlock-public](https://github.com/wjdob/firehd11g-unlock-public) —
  documented the `enforcing_setup` anchor method and the per-firmware
  `selinux_enforcing` table that predicted the 4494N address.
- [marin-m/vmlinux-to-elf](https://github.com/marin-m/vmlinux-to-elf) —
  kernel Image → ELF/symbols recovery.
- [FTVDB](https://ftvdb.com/firetablet/firmware/com.amazon.trona.android.os/) —
  Fire tablet firmware build catalog (URLs + MD5s).

## License

[GPL-3.0-or-later](LICENSE) — the patches derive from SnuSnuRoot, which is
GPL-3.0.
