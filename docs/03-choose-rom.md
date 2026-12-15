---
step_id: '03'
requires: ["00","downloads","02"]
preflight:
  step_id: "03.preflight"
  requires: ["00","downloads"]
destructive: false
manual_gate: true
verify: ["current dated review","fixed source version bytes SHA-256","operator selection"]
on_unknown: stop
---

# 03 • Recheck releases before every install

**[Rollback limits](rollback.md)** — No device writes. Retain prior manifests and release notes privately. No device restore applies.

## Preconditions

Use the release review to collect evidence. Use the exact source, version, byte count and full SHA-256 pinned in [downloads](downloads.md) for every selected ROM and recovery asset. Verify the current source and check publisher-provided digests or signatures where available. For a historical PC digest, compare against the recorded value and check any published digest separately. A missing required pin, replacement, dead link or mismatch stops the route before any device change. Near-match approval covers only the recorded combination differences. New releases and alternate assets require reviewed pins before use.

A networked host must be able to inspect current forum posts and distribution metadata. Keep the tablet offline. For locked stock, begin `03.preflight` after `00` and `downloads` are verified. Recheck the pinned stock identity, then complete the reviews and file checks below before stage 01. For every installation, begin `03` after `02` is verified and repeat the reviews and file checks. In recovery:

```bash
source scripts/recovery.sh
recovery
r 'getprop ro.twrp.version; cat /sys/block/mmcblk0/size'
part 22 2555904 3710976
```

Expect stock geometry and the version for the chosen route. If p22 was already resized, stop and reconcile the previous run with [rollback](rollback.md).

## Commands

### Review the current evidence

1. Inspect the [HDX category](https://xdaforums.com/c/amazon-kindle-fire-hdx-7-8-9.2540/), including recent General and Q&A posts. Open **both** [Original Android Development](https://xdaforums.com/f/kindle-fire-hdx-7-8-9-original-android-develop.2545/?order=post_date&direction=desc) and [Android Development](https://xdaforums.com/f/kindle-fire-hdx-7-8-9-android-development.2544/?order=post_date&direction=desc). Confirm newest **thread creation** first. Review every sticky title. On first review read all pages. Later, scan past the last saved creation date and include ties.
2. Read each first post and **all** intervening replies since the last checkpoint. For a first review read the full threads. Prior markers below are leads, never proof of freshness. Search outside XDA by device name without a version. Distinguish Amazon thor from other devices. Check build tags and actual changed source files for claimed fixes.
3. Open each candidate's current distribution page. Compare device, release notes, asset names, replacement timestamps, byte counts, SHA-256 and developer instructions. Save the date, last post identifiers, review coverage, rejected builds and any unreadable URL with a reason privately. Revisit unresolved URLs separately. Use a browser for HTTP 403. An archive can establish history only. Stop if the current review or integrity checks cannot be completed.

| Thread | Last reply seen in the 2026-12-13 review |
| --- | --- |
| [LineageOS 14.1](https://xdaforums.com/t/rom-apollo-thor-lineage-14-1-17-mar-2022.4398657/) | 2026-10-22 |
| [16.0 testing](https://xdaforums.com/t/rom-testing-apollo-thor-lineage-16-0-08-feb-2021.4164161/) | 2026-06-10 |
| [Mjölnir](https://xdaforums.com/t/rom-unofficial-thor-16-mjoelnir-lineageos-23-2-for-kindle-fire-hdx-7-2013.4812055/) | 2026-12-10 |
| [TWRP](https://xdaforums.com/t/3322547/) | 2025-07-15 |
| [DivestOS](https://xdaforums.com/t/4249511/) | 2024-12-25, closed |

Previous newest creations were Mjölnir (2026-12-09, board 2545) and DivestOS (2021-03-19, board 2544). A search limited to one board previously missed Mjölnir.

### Verify only the selected route

**14.1** retains the original geometry. Android 7.1.2, no GApps, working Wi-Fi and a demonstrated SSH/Debian environment. Confirm the exact ZIP and author MD5 file in the [author's folder](https://drive.google.com/drive/folders/1AxKevi_QpkT8032ZkZIaeEfRWLRsJcfI). The SHA-256 pin was computed on the PC from the ZIP that was installed and booted. Compare both digests to the fixed values below. The reinstall reference started already unlocked and used 3.2.3-1. A path from locked stock or a 14.1 install using 3.5.0_9-0 requires explicit near-match approval under [00](00-identify.md).

```bash
(
  cd "$HDX_WORK"
  rom=lineage-14.1-20220317-UNOFFICIAL-thor.zip
  test "$(wc -c < "$rom")" -eq 329003687
  echo "929b6ac24dc99c0dfe1d4e97b32e98565d26604bebb97ba95f86acaf3ba2b3ed *$rom" | sha256sum -c -
  echo "e815dcb068365c59af98120a2e8ef25d *$rom" | md5sum -c -
)
```

Check the selected recovery against [downloads](downloads.md). If the 14.1 route uses the public 3.5.0_9-0, check the recovery asset's GitHub metadata and run its byte-count and SHA-256 checks below as well.

**Mjölnir 1.0** brings LineageOS 23.2 / Android 16. It requires destructive repartitioning on the exact recorded layout. Compare the [release](https://github.com/KickinthenuT/Mjolnir-thor/releases/tag/v1.0), API digests and [downloads](downloads.md). The ZIP was replaced on 2026-12-10 at 22:08 UTC. The first post still listed `704c189c24e93d791ff501acb0eee360826914c94c11e6f4f8b15ef4c0011360`. Reject that older ZIP. The replacement matched both GitHub's digest and release text. Any further change stops installation. Before repartitioning, [04b](04b-mjolnir.md) independently checks the complete expanded system image against the pinned ZIP and the historical raw MD5.

Run this metadata check for Mjölnir or the public recovery:

```bash
curl -fsSL https://api.github.com/repos/KickinthenuT/Mjolnir-thor/releases/tags/v1.0 |
  python -c 'import json,sys; r=json.load(sys.stdin); print(r["body"]); [print(a["name"],a["updated_at"],a["size"],a.get("digest")) for a in r["assets"]]'
(
  cd "$HDX_WORK"
  test "$(wc -c < bin/thor-twrp-3.5.0_9-0.img)" -eq 9748480
  echo '39271cac231ee0fc9396f1a0d62f4f1211bb9faf27f7af25a82ce6de9bf8ad92 *bin/thor-twrp-3.5.0_9-0.img' | sha256sum -c -
)
```

Run the remaining file checks for Mjölnir only:

```bash
(
  cd "$HDX_WORK"
  test "$(wc -c < Mjolnir-1.0-thor.zip)" -eq 1619807555
  test "$(wc -c < boot_mjolnir.img)" -eq 7573504
  sha256sum -c - <<'SUMS'
5c208516a82aece24e0fb84ce0e0db67480fb04b95ab7815470d7b6e49e8d6c3 *Mjolnir-1.0-thor.zip
f9725cae2db1cc00cd39336b9b35cd80abea5ed4e74811a1d2030c3900f69665 *boot_mjolnir.img
SUMS
  unzip -l Mjolnir-1.0-thor.zip
)
```

> HUMAN ACTION REQUIRED: Confirm the chosen ROM and acceptable data loss. For a newer or different release, stop for a new procedure and review before using any historical commands.

## Expected output

A dated review with matching SHA-256, expected bytes and a selected route. Verify `03.preflight` for locked stock and continue to [01](01-unlock.md). Verify `03` after the final recovery review. Proceed to [04a](04a-lineage-14.1.md) or [04b](04b-mjolnir.md) only after [backups](rollback.md). Do not rank stability from build numbers.

## If it fails

See [source failures](known-failures.md#sources) and [ROM failures](known-failures.md#roms). Avoid 16.0-20210208 for this workflow. Its claimed Wi-Fi fix failed on the test tablet.

## Verified status

2026-12-13 to 14 • Both development boards were reviewed through their last pages. The replacement Mjölnir ZIP, boot and recovery SHA-256 matched. The 14.1 ZIP matched the author MD5 and its SHA-256 was computed on the PC from the installed ZIP. **Unverified:** current availability, any newer releases and long-term Android 16 stability.
