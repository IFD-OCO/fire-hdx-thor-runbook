# Fire HDX 7 • thor runbook

By **IFD-OCO**. Not affiliated with Amazon or with the authors of the ROMs, recovery and unlock tools it references.

Give your AI agent [AGENTS.md](AGENTS.md) first. This is an English, checkpoint-based guide for an owner-operated 2013 Kindle Fire HDX 7. It includes original scripts and [download references](docs/downloads.md). No firmware or third-party tools are included.

You need a Windows PC with administrator access, Git Bash, Python 3, USB ADB, a data cable, private backup space and an operator at the tablet. Start with [identification](docs/00-identify.md).

The [combination table](AGENTS.md#verified-combinations) covers two **verified** hardware routes. A **near-match** needs explicit approval as Unverified and a private result record. **Unsupported** devices stop at 00. Every write still needs separate approval. SSH and network ADB default to off.

On 2026-12-13 one locked Fire OS 4.5.5.3 tablet reached Mjölnir 1.0 (Android 16). A different, already unlocked tablet ran LineageOS 14.1 with root, SSH and Debian. The exact initial recovery dump has no recorded public download. Direct bulk use of the public recovery, other stock builds, clean 14.1 automation, full rollback and these adapted scripts are **Unverified**. Android 16 SSH failed and Debian there is unverified.

**Risk:** Flashing or repartitioning can erase data or permanently disable the tablet or a wrongly selected disk. Proceed at your own risk.

**Companion add-on:** after Mjölnir boots, [HDX Pack v6](https://github.com/IFD-OCO/mjolnir-thor-addon/releases/tag/v6) adds faster boot and screen-off Wi-Fi reconnection as a TWRP ZIP. See [06](docs/06-mjolnir-tuning.md).

**Updates:** new results and releases are posted on X: [@IFD_OCO](https://x.com/IFD_OCO). Questions go to [Issues](https://github.com/IFD-OCO/fire-hdx-thor-runbook/issues).
