# 4494N behavior notes (vs 4460N/4463N)

Three differences we hit on PS7331.4494N that the original flow did not expect,
plus the reliability measures that follow.

## 1. The armed trigger is consumed ~30 s into boot

`persist.sys.saved_time` is periodically rewritten by the time service with a
numeric timestamp. On 4460N this happened late enough that the Phase B
precondition (`saved_time` still equals the armed trigger at
`sys.boot_completed=1`) held. On 4494N the consumption happens **early in
boot, before `boot_completed`** — and crucially it *executes* the embedded
boot entry first, leaving the uid-0 `time_update` waiter alive and waiting for
Permissive.

So "numeric `saved_time` after boot" no longer means "waiter unarmed". The
shipped `root_poc.sh` dies with *"Phase B cannot start: time_update waiter is
unarmed"* on 4494N even when the chain is perfectly armed. Fix
([patches/0003-phase-b-live-waiter-evidence.patch](../patches/0003-phase-b-live-waiter-evidence.patch)):
when the property is numeric, require **live process evidence** instead —

```sh
adb shell 'grep -l securedStorageLocation/w/b /proc/[0-9]*/cmdline 2>/dev/null'
```

and proceed only if the boot entry process actually exists.

## 2. The stateful leak is probabilistic (~50%/boot)

The leak can return `0x5000003d00000000` (ENODATA grooming miss). This is
per-boot: that boot's binder-node state is spent and only a reboot clears it.
The persistence app fails **open** (stays booted and usable, keeps the trigger
armed) and succeeds on a later boot — we observed roughly one miss per hit over
many boots.

Consequences:

- **Never treat a missed boot as broken** — just reboot and try again.
- The actor deliberately never auto-reboots (kernel-watchdog/bootloop
  avoidance). A boot where the one-shot missed simply needs another reboot,
  user- or host-initiated, to try again.

## 3. The autonomous chain did not run `service.d`

The persistence app restores uid-0 + Magisk, but only the *host-driven*
manager flow ran `magisk --service` / `magisk --boot-complete`. On unattended
or kiosk boots, `/data/adb/service.d/*` scripts never started. Fix
([patches/0004-waiter-magisk-boot-stages.patch](../patches/0004-waiter-magisk-boot-stages.patch)):
after a successful Magisk restore, the waiter runs both boot stages through the
uid-0 channel, mirroring the proven manager flow:

```sh
/sbin/magisk --service; s=$?
/sbin/magisk --boot-complete; b=$?
```

## Other operational notes

- **Block automatic OTA** — on the tablet, as root:

  ```sh
  pm disable-user --user 0 com.amazon.device.software.ota
  pm disable-user --user 0 com.amazon.device.software.ota.override
  pm disable-user --user 0 com.amazon.kindle.otter.oobe.forced.ota
  ```

  A silent update is what moves the kernel variables each time. Re-enable
  deliberately (`pm enable <package>`), re-derive the address for the new
  build, then let it update.
- `w/b` (the boot entry) is re-emitted by `runme.sh arm` only when files are
  missing; if you patch `snusnu_waiter.sh` while armed, push it to
  `/data/securedStorageLocation/snusnu/waiter.sh` yourself (hash-verified)
  via the uid-0 listener on `127.0.0.1:4325`.
