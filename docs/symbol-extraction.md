# Recovering `selinux_enforcing` from a Fire OS update image

The carrier needs the exact kernel address of `selinux_enforcing`. On a locked
device `kptr_restrict` blocks `/proc/kallsyms`, so derive it offline from the
official update image. Total time: ~30 minutes.

## 1. Obtain the firmware

Get the **full** update image for your exact build —
[FTVDB](https://ftvdb.com/firetablet/firmware/com.amazon.trona.android.os/)
catalogs Fire tablet builds with MD5s and Amazon CDN URLs. For 4494N:

```text
update-kindle-trona-PS7331_user_4494_0031575871108.bin
```

Verify the MD5 against FTVDB's record, then confirm the image matches your
device: the kernel build string inside the image must be byte-identical to the
device's `cat /proc/version`, and the fingerprint/incremental must match
`getprop`.

## 2. Extract the boot image and kernel

The update `.bin` is a standard ZIP container; `boot.img` (Android bootimg,
page size 2048, MT boot header) is one of its members. Pull it, then unpack
the kernel:

```sh
unzip update-kindle-trona-PS7331_user_4494_0031575871108.bin boot.img
unpackbootimg -i boot.img    # writes boot.img-kernel (the ARM64 Image)
```

## 3. Rebuild an ELF with symbols

Use [vmlinux-to-elf](https://github.com/marin-m/vmlinux-to-elf) (two
positional arguments: input kernel, output ELF):

```sh
vmlinux-to-elf boot.img-kernel vmlinux.elf
```

The recovered ELF contains the kallsyms symbol table.

## 4. Resolve the address — anchor 1: `enforcing_setup`

`selinux_enforcing` is a data/BSS variable and is omitted from kallsyms on
kernels built with `CONFIG_KALLSYMS_ALL` disabled (only text symbols are
recorded), but its boot-parameter handler *is* present:

```sh
$ nm vmlinux.elf | grep -w enforcing_setup
ffffff80091b4e78 t enforcing_setup
```

Disassemble it. `vmlinux-to-elf` output puts everything in `.kernel`/`.kernel2`
sections, so plain `objdump -d --start-address/--stop-address` works directly
with virtual addresses (or use any AArch64 disassembler with `capstone`):

```sh
objdump -d --start-address=0xffffff80091b4e78 \
       --stop-address=0xffffff80091b4ef0 vmlinux.elf
```

Look for the store after the `kstrtoul` call:

```asm
0xffffff80091b4ea4  adrp  x9, #0xffffff8009969000
0xffffff80091b4eb0  str   w8, [x9, #0x668]     <- selinux_enforcing
```

So `selinux_enforcing = 0xffffff8009969000 + 0x668 = 0xffffff8009969668`.

## 5. Cross-check — anchor 2: `sel_write_enforce`

`sel_write_enforce` (also in kallsyms) loads the same variable:

```asm
0xffffff80083401d8  adrp  x23, #0xffffff8009969000
0xffffff80083401e0  ldr   w9, [x23, #0x668]
```

Two independent code paths must agree. If they don't, you disassembled the
wrong build — do not guess.

## 6. Patch the carrier

`poc/hwbinder-secctx-exploit/controlled_target.c`:

```c
#define SELINUX_ENFORCING_ADDRESS UINT64_C(0xffffff8009969668)
```

Rebuild (see
[patches/0001-carrier-selinux-enforcing-address-PS7331.4494N.patch](../patches/0001-carrier-selinux-enforcing-address-PS7331.4494N.patch)
for the full diff, including the `sys/types.h` include the newer musl
cross-toolchains need) and verify the constant landed in the artifacts:

```sh
# standalone carrier: the constant is built from a mov/movk sequence —
# mov x27,#-0x6998; movk x27,#0x996,lsl#16; movk x27,#0xff80,lsl#32
# computes x27 = 0xffffff8009969668:
llvm-objdump -d build/controlled_target | grep -E "movk.*x27.*(0x996|0xff80)"
# JNI shared object: the 8-byte little-endian constant appears exactly once:
python3 -c "d=open('build/arm64-v8a/libhwbinder_target.so','rb').read(); \
import struct; print(d.count(struct.pack('<Q',0xffffff8009969668)))"
```

## Known addresses (no KASLR; trona Fire OS 7)

| Build | `selinux_enforcing` | Source |
| --- | --- | --- |
| PS7319 (7.3.1.9) | `0xffffff8009965628` | wjdob ground truth |
| PS7321 / PS7326 | `0xffffff8009969668` | wjdob ground truth |
| PS7331.4460N / 4463N | `0xffffff8009971668` | SnuSnuRoot carrier |
| PS7331.4494N | `0xffffff8009969668` | this work (two anchors) |

**Never assume two builds share an address because the version string looks
similar** — 4494N, which is *newer* than 4460N/4463N, returned to the
PS7321/PS7326-era value even though the two earlier PS7331 builds used a
different one. The persistence app's exact-build gate
([patches/0002-persistence-app-exact-build-gate.patch](../patches/0002-persistence-app-exact-build-gate.patch))
is what keeps a stale address from being written blindly.
