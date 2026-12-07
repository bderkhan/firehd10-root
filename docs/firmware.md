# Firmware provenance

All addresses in this repo were derived from the official Amazon full update
image for the exact build. Do not trust rehosted or incremental images.

| Field | Value |
| --- | --- |
| Device | Fire HD 10 2021 (KFTRWI / trona) |
| Build | PS7331.4494N |
| Incremental | 0031575871108 |
| File | `update-kindle-trona-PS7331_user_4494_0031575871108.bin` |
| Size | 1,313,104,373 bytes |
| MD5 | `cb11831cbc637ea722c4d6f8f0543e0f` |
| SHA-256 | `3962e239b10ecbcf9287f71ce0158f78d7440e9bc7863e3c0c89fcf66b6cf405` |

The canonical way to find the URL for your build: look the build code up in
[FTVDB](https://ftvdb.com/firetablet/firmware/com.amazon.trona.android.os/)'s
trona catalog (it records the Amazon CDN URL and MD5). 4494N's image was
served from Amazon CloudFront. After downloading:

1. Verify the MD5/size against the catalog record.
2. Extract `boot.img` and check the kernel build string matches the device's
   `/proc/version` **exactly** (`Linux version 4.4.146+ (build@…)
   … #1 SMP PREEMPT Thu Nov 5 02:15:44 UTC 2026` for 4494N).
3. Check `ro.build.fingerprint` / incremental inside the image match
   `getprop` on the device.

The OTA kernel build string on our device was byte-identical to the image's —
that is the proof the image is the same kernel running on the target.
