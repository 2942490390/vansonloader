# VansonLoader

**VansonLoader é a edição dylib do VansonMod. É um pacote runtime derivado que leva fluxos selecionados da VM para um painel flutuante injetado no processo alvo.**

[English](../README.md) | [简体中文](./README_CN.md) | [繁體中文](./README_TW.md) | [العربية](./README_AR.md) | [Deutsch](./README_DE.md) | [Español](./README_ES.md) | [Français](./README_FR.md) | [日本語](./README_JA.md) | [한국어](./README_KO.md) | **Português** | [Русский](./README_RU.md) | [ไทย](./README_TH.md) | [Tiếng Việt](./README_VI.md)

![Platform](https://img.shields.io/badge/Platform-iOS%2014.0%2B-black)
![Package](https://img.shields.io/badge/Package-Theos%20dylib-blue)
![License](https://img.shields.io/badge/License-GPL--3.0-green)

---

## Introdução

**VansonMod** é o aplicativo principal para TrollStore. Ele oferece o fluxo autônomo completo: seleção de processo, busca de memória, fluxos avançados de ponteiros, patch RVA, ferramentas de script, gerenciamento de arquivos e configurações.

**VansonLoader** é um produto derivado para ambientes runtime injetados. Ele empacota recursos selecionados da VM como dylib e os expõe por um painel sobreposto dentro do processo alvo.

## Relação Com VansonMod

- **VansonMod** é o aplicativo principal e o ponto principal de release: [vaenshine/VansonMod](https://github.com/vaenshine/VansonMod).
- **VansonLoader** é a derivação dylib da mesma direção de projeto.
- Dados mod e script exportados pela VM podem ser usados em fluxos runtime compatíveis com o Loader.
- VansonMod permanece como editor completo para fluxos avançados de ponteiros, seleção de apps, gerenciamento de arquivos e configurações globais.

## Escopo Atual

- Painel flutuante e botão de abertura rápida dentro do processo injetado.
- Busca de memória, resultados, navegação de memória, edição de valores, restauração pela linha do tempo e desfazer a última escrita manual.
- Importação e armazenamento de dados VM/VL `.vm` e `.vmsc`.
- Itens pointer importados para exibição de valor, escrita de valor, controles tipo lock e modos de UI por resultado.
- Itens RVA importados para patch e restore em runtime.
- Itens signature importados para scan, exibição de resultados e patch runtime opcional.
- Execução JavaScript com aliases estilo H5GG e APIs de memória VM/VL.
- Watch overlay, inspetor de instruções e caminhos para RVA quando o ambiente runtime oferecer suporte.

## Build

```sh
make clean package FINALPACKAGE=1 DEBUG=0
```

## Release

VansonLoader tem seu próprio script de release:

```sh
./scripts/release.sh
```

## Aviso

Este projeto é destinado a pesquisa de segurança, aprendizado de engenharia reversa e testes técnicos compatíveis.

Use em ambientes legais e respeite as regras aplicáveis dos apps e sistemas alvo. Riscos operacionais e responsabilidades legais decorrentes do uso pertencem ao usuário.

## Licença

GPL-3.0. Veja [LICENSE](./LICENSE).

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

## Distribuição e identidade do projeto

As versões oficiais do VansonLoader são publicadas gratuitamente na página de [Releases](https://github.com/2942490390/vansonloader/releases) deste repositório.

O projeto promove o acesso gratuito e a partilha gratuita através das fontes oficiais. O mantenedor não apoia nem recomenda a revenda paga de pacotes oficiais sem modificações. Essa revenda não possui estatuto de canal oficial ou parceiro do projeto. Os direitos de redistribuição concedidos pela GPL-3.0 permanecem inalterados.

A GPL-3.0 permite que terceiros redistribuam cópias originais ou modificadas mediante pagamento. Os distribuidores devem cumprir todas as obrigações aplicáveis da GPL-3.0, incluindo a preservação dos avisos exigidos, o fornecimento da licença, o acesso ao código-fonte correspondente completo e a identificação clara das versões modificadas.

O nome VansonLoader, o logótipo, a identidade do pacote e a identidade oficial do projeto são identificadores protegidos. Os distribuidores terceiros devem declarar claramente o seu estatuto independente e não oficial e evitar qualquer apresentação que sugira autorização, patrocínio, aprovação ou afiliação com o projeto ou o seu mantenedor.

Consulte a [Política de marcas e distribuição](../TRADEMARKS.md) para mais detalhes.
