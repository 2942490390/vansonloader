# VansonLoader

**VansonLoader is the dylib edition of VansonMod. It is a derived runtime package that brings selected VM workflows into an injected in-process floating panel.**

**English** | [简体中文](./docs/README_CN.md) | [繁體中文](./docs/README_TW.md) | [العربية](./docs/README_AR.md) | [Deutsch](./docs/README_DE.md) | [Español](./docs/README_ES.md) | [Français](./docs/README_FR.md) | [日本語](./docs/README_JA.md) | [한국어](./docs/README_KO.md) | [Português](./docs/README_PT.md) | [Русский](./docs/README_RU.md) | [ไทย](./docs/README_TH.md) | [Tiếng Việt](./docs/README_VI.md)

![Platform](https://img.shields.io/badge/Platform-iOS%2014.0%2B-black)
![Package](https://img.shields.io/badge/Package-Theos%20dylib-blue)
![License](https://img.shields.io/badge/License-GPL--3.0-green)

---

## Introduction

**VansonMod** is the main TrollStore application. It provides the full standalone workflow: process selection, memory search, advanced pointer workflows, RVA patching, script tools, archive management, and settings.

**VansonLoader** is a companion derived product for injected runtime environments. It packages selected VM features as a dylib and exposes them through an overlay panel inside the target process.

## Relationship With VansonMod

- **VansonMod** is the primary app and release entry point: [vaenshine/VansonMod](https://github.com/vaenshine/VansonMod).
- **VansonLoader** is the dylib-style derivative built from the same project direction.
- VM-exported mod and script data can be consumed by Loader in supported runtime workflows.
- VansonMod remains the full editor for advanced pointer workflows, app selection, archive management, and global settings.

## Current Scope

- Floating overlay panel and quick open button inside the injected process.
- Memory search panel, memory results, memory browsing, value editing, search timeline restore, and undo for the last manual write.
- Import and storage for VM/VL `.vm` and `.vmsc` data.
- Imported pointer items for value display, value write, lock-style controls, and per-result UI modes.
- Imported RVA items for runtime patch and restore.
- Imported signature items for scan, result display, and optional runtime patch handling.
- JavaScript script execution with H5GG-style helper aliases and VM/VL memory APIs.
- Watch overlay, instruction inspector, and RVA handoff paths where supported by the runtime environment.

## Build

```sh
make clean package FINALPACKAGE=1 DEBUG=0
```

## Release

VansonLoader has its own release script:

```sh
./scripts/release.sh
```

## Disclaimer

This project is intended for security research, reverse engineering learning, and compliant technical testing scenarios.

Use it in lawful environments and respect applicable rules for target apps and systems. Operational risks and legal responsibilities from use are borne by the user.

## License

GPL-3.0. See [LICENSE](./LICENSE).

## 致谢与开源许可 (Credits & License)

This project is released under the **GPL-3.0** license, following the upstream project's terms.
本项目基于 **GPL-3.0** 开源协议发布，沿用上游项目的授权方式。

With sincere thanks to the upstream author and community researchers:
谨向上游作者与社区研究者致以诚挚感谢：

- **vaenshine** — upstream main repository author / 上游主仓库作者。

This repository is a community mirror after the upstream account became unavailable. All rights to the original code and design remain with the original authors and contributors.
本仓库为上游账号不可用后的社区镜像，原始代码与设计的著作权归原作者及相应贡献者所有。

## Contributors / 贡献者

- **vaenshine** — upstream main repository author / 上游主仓库作者。

## Distribution and Project Identity

Official VansonLoader releases are published free of charge through this repository's [Releases](https://github.com/2942490390/vansonloader/releases) page.

The project promotes free access and free sharing through official sources. The maintainer neither endorses nor recommends third-party paid resale of unchanged official packages. Such resale carries no official-channel or project-partner status. The redistribution rights granted by GPL-3.0 remain unchanged.

GPL-3.0 permits third parties to redistribute modified or unmodified copies for a fee. Distributors must satisfy all applicable GPL-3.0 requirements, including preservation of required notices, delivery of the license, access to the Complete Corresponding Source, and clear identification of modified versions.

The VansonLoader name, logo, package identity, and official project identity remain protected project identifiers. Third-party distributors must clearly identify themselves as independent and unofficial and must avoid any presentation that suggests authorization, sponsorship, endorsement, or affiliation with the VansonLoader project or its maintainer.

See [Trademark and Distribution Policy](./TRADEMARKS.md) for details.
