# VansonLoader

**VansonLoader es la edición dylib de VansonMod. Es un paquete derivado de runtime que lleva flujos seleccionados de VM a un panel flotante inyectado dentro del proceso objetivo.**

[English](../README.md) | [简体中文](./README_CN.md) | [繁體中文](./README_TW.md) | [العربية](./README_AR.md) | [Deutsch](./README_DE.md) | **Español** | [Français](./README_FR.md) | [日本語](./README_JA.md) | [한국어](./README_KO.md) | [Português](./README_PT.md) | [Русский](./README_RU.md) | [ไทย](./README_TH.md) | [Tiếng Việt](./README_VI.md)

![Platform](https://img.shields.io/badge/Platform-iOS%2014.0%2B-black)
![Package](https://img.shields.io/badge/Package-Theos%20dylib-blue)
![License](https://img.shields.io/badge/License-GPL--3.0-green)

---

## Introducción

**VansonMod** es la aplicación principal para TrollStore y ofrece el flujo independiente completo: selección de procesos, búsqueda de memoria, flujos avanzados de punteros, parches RVA, herramientas de script, gestión de archivos y ajustes.

**VansonLoader** es un producto derivado para entornos de runtime inyectados. Empaqueta funciones seleccionadas de VM como dylib y las muestra en un panel superpuesto dentro del proceso objetivo.

## Relación Con VansonMod

- **VansonMod** es la aplicación principal y el punto de publicación principal: [vaenshine/VansonMod](https://github.com/vaenshine/VansonMod).
- **VansonLoader** es la derivación dylib de la misma línea de proyecto.
- Los datos mod y script exportados desde VM pueden usarse en flujos de runtime compatibles con Loader.
- VansonMod conserva la edición completa para flujos avanzados de punteros, selección de apps, gestión de archivos y ajustes globales.

## Alcance Actual

- Panel flotante y botón de apertura rápida dentro del proceso inyectado.
- Panel de búsqueda de memoria, resultados, exploración de memoria, edición de valores, restauración desde la línea de tiempo y deshacer la última escritura manual.
- Importación y almacenamiento de datos VM/VL `.vm` y `.vmsc`.
- Elementos pointer importados para mostrar valores, escribir valores, controles tipo lock y modos UI por resultado.
- Elementos RVA importados para patch y restore en runtime.
- Elementos signature importados para scan, visualización de resultados y patch opcional en runtime.
- Ejecución de JavaScript con alias estilo H5GG y APIs de memoria VM/VL.
- Watch overlay, inspector de instrucciones y rutas hacia RVA cuando el entorno de runtime lo soporte.

## Compilación

```sh
make clean package FINALPACKAGE=1 DEBUG=0
```

## Publicación

VansonLoader tiene su propio script de publicación:

```sh
./scripts/release.sh
```

## Aviso Legal

Este proyecto está destinado a investigación de seguridad, aprendizaje de ingeniería inversa y pruebas técnicas compatibles.

Úselo en entornos legales y respete las reglas aplicables de las apps y sistemas objetivo. Los riesgos operativos y responsabilidades legales derivados del uso corresponden al usuario.

## Licencia

GPL-3.0. Consulte [LICENSE](./LICENSE).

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

## Distribución e identidad del proyecto

Las versiones oficiales de VansonLoader se publican gratuitamente en la página de [Releases](https://github.com/2942490390/vansonloader/releases) de este repositorio.

El proyecto promueve el acceso gratuito y el intercambio gratuito mediante fuentes oficiales. El responsable del proyecto no respalda ni recomienda la reventa de pago de paquetes oficiales sin modificar. Esa reventa carece de condición de canal oficial o socio del proyecto. Los derechos de redistribución concedidos por GPL-3.0 permanecen sin cambios.

GPL-3.0 permite a terceros redistribuir copias originales o modificadas por una tarifa. Los distribuidores deben cumplir todas las obligaciones aplicables de GPL-3.0, incluida la conservación de los avisos requeridos, la entrega de la licencia, el acceso al código fuente correspondiente completo y la identificación clara de las versiones modificadas.

El nombre VansonLoader, el logotipo, la identidad del paquete y la identidad oficial del proyecto son identificadores protegidos. Los distribuidores externos deben indicar claramente su condición independiente y no oficial y evitar cualquier presentación que sugiera autorización, patrocinio, respaldo o afiliación con el proyecto o su responsable.

Consulte la [Política de marcas y distribución](../TRADEMARKS.md) para obtener más información.
