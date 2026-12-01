# VansonLoader

**VansonLoader là phiên bản dylib của VansonMod. Đây là gói runtime phái sinh đưa một số workflow VM vào bảng nổi được inject trong tiến trình mục tiêu.**

[English](../README.md) | [简体中文](./README_CN.md) | [繁體中文](./README_TW.md) | [العربية](./README_AR.md) | [Deutsch](./README_DE.md) | [Español](./README_ES.md) | [Français](./README_FR.md) | [日本語](./README_JA.md) | [한국어](./README_KO.md) | [Português](./README_PT.md) | [Русский](./README_RU.md) | [ไทย](./README_TH.md) | **Tiếng Việt**

![Platform](https://img.shields.io/badge/Platform-iOS%2014.0%2B-black)
![Package](https://img.shields.io/badge/Package-Theos%20dylib-blue)
![License](https://img.shields.io/badge/License-GPL--3.0-green)

---

## Giới Thiệu

**VansonMod** là ứng dụng chính cho TrollStore. Nó cung cấp workflow độc lập đầy đủ: chọn tiến trình, tìm kiếm bộ nhớ, workflow pointer nâng cao, patch RVA, công cụ script, quản lý archive và cài đặt.

**VansonLoader** là sản phẩm phái sinh cho môi trường runtime được inject. Nó đóng gói một số tính năng VM thành dylib và hiển thị qua bảng overlay trong tiến trình mục tiêu.

## Quan Hệ Với VansonMod

- **VansonMod** là ứng dụng chính và điểm phát hành chính: [vaenshine/VansonMod](https://github.com/vaenshine/VansonMod).
- **VansonLoader** là bản phái sinh dạng dylib của cùng hướng dự án.
- Dữ liệu mod và script xuất từ VM có thể dùng trong các workflow runtime được Loader hỗ trợ.
- VansonMod vẫn là trình chỉnh sửa đầy đủ cho workflow pointer nâng cao, chọn app, quản lý archive và cài đặt toàn cục.

## Phạm Vi Hiện Tại

- Bảng nổi và nút mở nhanh trong tiến trình được inject.
- Bảng tìm kiếm bộ nhớ, kết quả, duyệt bộ nhớ, chỉnh sửa giá trị, khôi phục từ timeline tìm kiếm và hoàn tác lần ghi thủ công gần nhất.
- Import và lưu dữ liệu VM/VL `.vm` và `.vmsc`.
- Mục pointer đã import để hiển thị giá trị, ghi giá trị, điều khiển kiểu lock và chế độ UI theo kết quả.
- Mục RVA đã import để patch và restore trong runtime.
- Mục signature đã import để scan, hiển thị kết quả và patch runtime tùy chọn.
- Chạy JavaScript với alias kiểu H5GG và API bộ nhớ VM/VL.
- Watch overlay, instruction inspector và đường dẫn chuyển sang RVA khi môi trường runtime hỗ trợ.

## Build

```sh
make clean package FINALPACKAGE=1 DEBUG=0
```

## Release

VansonLoader có script release riêng:

```sh
./scripts/release.sh
```

## Tuyên Bố Miễn Trừ

Dự án này dành cho nghiên cứu bảo mật, học reverse engineering và kiểm thử kỹ thuật tuân thủ.

Hãy sử dụng trong môi trường hợp pháp và tôn trọng quy tắc áp dụng của app và hệ thống mục tiêu. Rủi ro vận hành và trách nhiệm pháp lý từ việc sử dụng thuộc về người dùng.

## Giấy Phép

GPL-3.0. Xem [LICENSE](./LICENSE).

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

## Phân phối và nhận diện dự án

Các bản phát hành VansonLoader chính thức được cung cấp miễn phí trên trang [Releases](https://github.com/2942490390/vansonloader/releases) của kho mã này.

Dự án khuyến khích truy cập miễn phí và chia sẻ miễn phí qua các nguồn chính thức. Người duy trì không chứng thực hoặc khuyến nghị việc bên thứ ba bán lại có thu phí các gói chính thức chưa sửa đổi. Hoạt động bán lại đó không có tư cách kênh chính thức hoặc đối tác dự án. Các quyền phân phối lại do GPL-3.0 cấp vẫn giữ nguyên.

GPL-3.0 cho phép bên thứ ba phân phối bản gốc hoặc bản sửa đổi có thu phí. Bên phân phối phải thực hiện đầy đủ các nghĩa vụ GPL-3.0 áp dụng, bao gồm giữ nguyên các thông báo bắt buộc, cung cấp giấy phép, cung cấp quyền truy cập vào toàn bộ mã nguồn tương ứng và ghi rõ các phiên bản đã sửa đổi.

Tên VansonLoader, logo, nhận diện gói và nhận diện dự án chính thức là các dấu hiệu nhận diện dự án được bảo vệ. Bên phân phối thứ ba phải nêu rõ trạng thái độc lập, không chính thức và tránh mọi cách trình bày gợi ý sự ủy quyền, tài trợ, chứng thực hoặc liên kết với dự án hay người duy trì.

Xem [Chính sách nhãn hiệu và phân phối](../TRADEMARKS.md) để biết chi tiết.
