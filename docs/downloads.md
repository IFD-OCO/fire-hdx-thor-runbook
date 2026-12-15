---
step_id: 'downloads'
requires: ["00"]
destructive: false
manual_gate: false
verify: ["exact required sources and hashes","recorded sizes and tool provenance"]
on_unknown: stop
---

# Downloads and integrity

**[Rollback limits](rollback.md)** — Host staging only. Keep original files and manifests in separate directories. No device restore applies.

## Preconditions

Run [00](00-identify.md) first. Keep every download in the private workspace. Use the originating post and release page, check their current instructions, and record URLs, dates, byte counts, signatures and full SHA-256 values privately. Review [03](03-choose-rom.md) again immediately before installation.

```bash
test -d "$HDX_WORK/bin"
command -v python sha256sum md5sum unzip
```

Expect a private bin directory and all four utilities. The references below include the 2026-12-14 PC checks. **Unknown** means absent from the record. Use a full digest to check the exact file it identifies.

For distributed ROMs, recovery and partition images, require the listed origin, version, length and full SHA-256. Compare each file against the recorded value before use. A historical SHA-256 computed on the PC identifies the exact bytes used in the recorded run. Check provenance separately using the originating distribution and any publisher checksum or signature available there. A hash first computed from the current download serves as a transfer check only. For the locally derived Mjölnir system image, use the independent comparison in [04b](04b-mjolnir.md). Stop on changed or unavailable required evidence. An approved near-match leaves all artifact checks in force.

## Commands

### Unlock and recovery

For the historical ADB and modern fastboot, check [Google platform-tools](https://developer.android.com/tools/releases/platform-tools). The PC reported ADB 1.0.41 and platform-tools `37.0.3-16887417` on 2026-12-14. The modern Windows package length and SHA-256 are unknown in the record. Verify its Google provenance and record the installed versions. Keep that installation separate from r29.0.6.

If starting already unlocked, skip the unlock utilities and r29.0.6. Obtain only the artifacts required by the selected recovery and ROM route. Otherwise review [XDA post 1006](https://xdaforums.com/t/thor-apollo-unlocking-bootloader-with-any-firmware.3463982/page-51#post-75284993) and its [archived thread](https://web.archive.org/web/20201224082823/https://forum.xda-developers.com/t/thor-apollo-unlocking-bootloader-with-any-firmware.3463982/page-51). The archive links below preserve the originating attachment URLs. Verify the origin and the exact used members by their pins. Check that responses are archives before extracting. Do not run the included batch or shell scripts.

| Source or member | Bytes | SHA-256 or evidence |
| --- | ---: | --- |
| [unlock.zip • archive](https://web.archive.org/web/2020/https://forum.xda-developers.com/attachments/unlock-zip.4395981/) | 289090 | Unknown |
| `bin/cuber` from unlock.zip | Unknown | `3f4f5a530cd4a4600f32dbe1ef70d6a7864bd4370cdf34db0c92d47422406204` |
| `get_code.sh` from unlock.zip, reference only | Unknown | `bd66a84c6ea51bfe0b5190b556234412511190e2ebba8e395a2a4798e26b77e4` |
| `unlock.sh` from unlock.zip, reference only | Unknown | `75985f6125077b61dcc01e730984074e9f9aa6b9ca768f655fe1dab77fac083b` |
| [aboot-13-thor.zip • archive](https://web.archive.org/web/2020/https://forum.xda-developers.com/attachments/aboot-13-thor-zip.4395974/) | 177590 | Unknown |
| `bin/emmc_appsboot-13.3.2.3.2_user_323001720.mbn` from that archive | 347456 | `12e536cd88887012b60ae20478c005b79538908b9dfd591fa5748038a4eecc61` |
| `bin/aboot_vuln_padded512.mbn` generated below | 347648 | `bfd297f03cae74f0e249b15eb9c086d4dd9cd6ea6514324188d43c7b54926125` |
| [dd-0.5.zip • archive](https://web.archive.org/web/2020/https://forum.xda-developers.com/attachments/dd-0-5-zip.4395978/) / [publisher](https://www.chrysocome.net/dd) | 190960 | Unknown |
| `bin/dd.exe` from dd-0.5.zip | Unknown | `2f3d16ef80d336ff1d270af9c101443a6426600b6d7c6506d984cdbdc7c6e8f9` |
| [Amazon driver](https://amzndevresources.com/firetablets/kindle_fire_usb_driver.zip) / [archive](https://web.archive.org/web/2020/https://forum.xda-developers.com/attachments/kindle_fire_usb_driver-zip.4395973/) | Unknown | Unknown. Verify Amazon Services LLC signing information. |
| [Google platform-tools r29.0.6 Windows](https://dl.google.com/android/repository/platform-tools_r29.0.6-windows.zip) | Unknown | `247210e3c12453545f8e1f76e55de3559c03f2d785487b2e4ac00fe9698a039c`, computed on the PC from the archive downloaded 2026-12-13. The current Google listing omits this older release. |
| `bin/recovery-3.2.3-1.img` • full recovery dump, no recorded public URL | 10485760 | `62653cafc031a49eb6fe60e6f08bc75133990e10e87db82821b04cb53b7a4707` |
| [thor-twrp-3.5.0_9-0.img](https://github.com/KickinthenuT/Mjolnir-thor/releases/download/v1.0/thor-twrp-3.5.0_9-0.img) → `bin/` | 9748480 | `39271cac231ee0fc9396f1a0d62f4f1211bb9faf27f7af25a82ce6de9bf8ad92`. Used after the initial recovery in the Mjölnir reference run. Initial bulk use is an untested near-match. |

For unlock only, verify the legacy Google archive before extracting. Use a fresh directory and retain the full platform-tools folder, including its support files. If it already exists, verify that the selected executable and support files match the checked archive before use. The unlock command requires `29.0.6-6198805`. Modern `37.0.3` hung on that command and rejects `-i 0x1949`.

```bash
(
  cd "$HDX_WORK"
  echo '247210e3c12453545f8e1f76e55de3559c03f2d785487b2e4ac00fe9698a039c *platform-tools_r29.0.6-windows.zip' | sha256sum -c -
  unzip -l platform-tools_r29.0.6-windows.zip
  test ! -e platform-tools
  test ! -L platform-tools
  unzip -n platform-tools_r29.0.6-windows.zip
  ./platform-tools/fastboot.exe --version
)
```

Inspect the remaining archives with `unzip -l`. Extract the named members into `$HDX_WORK/bin` without nested paths. Place the verified driver installer in `bin`. Check the original aboot before creating the aligned copy. The raw write would otherwise omit the final 320 bytes.

```bash
(
  cd "$HDX_WORK/bin"
  echo '12e536cd88887012b60ae20478c005b79538908b9dfd591fa5748038a4eecc61 *emmc_appsboot-13.3.2.3.2_user_323001720.mbn' | sha256sum -c -
  python - <<'PY'
from pathlib import Path
data = Path("emmc_appsboot-13.3.2.3.2_user_323001720.mbn").read_bytes()
assert len(data) == 347456
with Path("aboot_vuln_padded512.mbn").open("xb") as out:
    out.write(data + bytes(-len(data) % 512))
PY
  sha256sum -c - <<'SUMS'
bfd297f03cae74f0e249b15eb9c086d4dd9cd6ea6514324188d43c7b54926125 *aboot_vuln_padded512.mbn
2f3d16ef80d336ff1d270af9c101443a6426600b6d7c6506d984cdbdc7c6e8f9 *dd.exe
3f4f5a530cd4a4600f32dbe1ef70d6a7864bd4370cdf34db0c92d47422406204 *cuber
SUMS
  wc -c ./*
  sha256sum ./*
)
```

For the chosen initial recovery, verify the exact SHA-256 and byte count from the table. The historical route requires a copy of the dump with matching bytes. The public 3.5.0_9-0 image is an untested initial bulk option. Its use for a 14.1 install is also untested. Record the differences, obtain explicit near-match approval, and complete the [stage 01](01-unlock.md) checks before erase.

### ROM and optional software

Keep ROM assets in `$HDX_WORK`. Obtain a trusted `simg2img` on the host for 04b. The original converter distribution and hash are **Unverified**. [AOSP libsparse](https://android.googlesource.com/platform/system/core/+/refs/heads/main/libsparse/) is a source reference.

| Source or file | Bytes | SHA-256 or evidence |
| --- | ---: | --- |
| [14.1 folder](https://drive.google.com/drive/folders/1AxKevi_QpkT8032ZkZIaeEfRWLRsJcfI) • [thor ZIP](https://drive.google.com/file/d/1YnjBhLxNRIy_XFyAFfYnH2aO-0JS90BJ/view) • [author MD5](https://drive.google.com/file/d/1Eaaz1i6nuIjSYbLIZKJa2qppxlcTtUA0/view) | 329003687 | `929b6ac24dc99c0dfe1d4e97b32e98565d26604bebb97ba95f86acaf3ba2b3ed`, computed on the PC from the ZIP that was installed and booted. Author MD5 `e815dcb068365c59af98120a2e8ef25d`. |
| [Mjolnir-1.0-thor.zip](https://github.com/KickinthenuT/Mjolnir-thor/releases/download/v1.0/Mjolnir-1.0-thor.zip) | 1619807555 | `5c208516a82aece24e0fb84ce0e0db67480fb04b95ab7815470d7b6e49e8d6c3` |
| [boot_mjolnir.img](https://github.com/KickinthenuT/Mjolnir-thor/releases/download/v1.0/boot_mjolnir.img) | 7573504 (derived from readback) | `f9725cae2db1cc00cd39336b9b35cd80abea5ed4e74811a1d2030c3900f69665` |
| `system_raw.img` from the pinned Mjölnir ZIP | 3758096384 | Historical raw MD5 `d57925a0acebc804c06174bf33a5f8ae`. Independently compare all bytes to the expanded `system.img` member of the pinned ZIP with [verify_raw.py](../scripts/verify_raw.py). |
| [Debian trixie armhf](https://images.linuxcontainers.org/images/debian/trixie/armhf/default/) | Varies | Check the dated rootfs against signed SHA256SUMS in [05](05-postinstall-14.1.md) |
| [WiFiAnalyzer 3.3.1](https://github.com/VREMSoftwareDevelopment/WiFiAnalyzer/releases/download/V3.3.1-F-DROID/WiFiAnalyzer-3.3.1.apk) | Unknown | `b3917f510a8658e0279efdde33adc22bc14bd40a6c068e74ea187dc385370739` |
| [F-Droid](https://f-droid.org/F-Droid.apk) • 2.0.3 observed | Varies | Unknown. Historical signing fingerprint `37D2C98789D8311948394E3E41E7044E1DBA2E89` |
| [Sumire Lite • repository index](https://f-droid.org/repo/index-v2.json) • 1.7.175 observed | Varies | Read the exact APK digest from the authenticated index. Only a fragment was recorded. |

For 14.1, an optional retrieval method with gdown installed is:

```bash
(cd "$HDX_WORK" && python -c "import gdown; gdown.download(id='1YnjBhLxNRIy_XFyAFfYnH2aO-0JS90BJ', output='lineage-14.1-20220317-UNOFFICIAL-thor.zip')")
```

## Expected output

Every pinned hash produces `OK` or matches in full, with exact recorded lengths for all required images. Record independent trust evidence for unpinned tools before execution. See [03](03-choose-rom.md) for the mandatory ROM decision.

## If it fails

Stop on HTML substituted for a ZIP, wrong hash, wrong device, unavailable required evidence or an unexplained asset change. The historical initial bulk route requires the exact 3.2.3-1 dump. Review the explicit near-match option above if it is unavailable. See [source failures](known-failures.md#sources).

## Verified status

2026-12-13 to 14 • Member digests and release digests come from historical checks. The older Google archive and installed 14.1 ZIP SHA-256 values come from PC checks. Current availability, generated direct asset links and alternative distributions are **Unverified**.
