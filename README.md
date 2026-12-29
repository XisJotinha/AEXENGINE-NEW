<h1 align="center">
  <img src="art/aex_logo.png" alt="Logo da AEX Engine" width="220">
  <br>
  AEX Engine
</h1>

<p align="center">
  <b>A H-Slice, mas com a melhor otimização. Otimização mesmo.</b><br>
  Feita no Brasil 🇧🇷
</p>

<p align="center">
  <img alt="Tamanho do repositório" src="https://img.shields.io/github/repo-size/XisJotinha/AEXENGINE-NEW">
  <img alt="Último commit" src="https://img.shields.io/github/last-commit/XisJotinha/AEXENGINE-NEW">
  <img alt="Haxe" src="https://img.shields.io/badge/-HAXE-262626.svg?logo=haxe&style=for-the-badge">
  <img alt="Lua" src="https://img.shields.io/badge/LUA-262626?style=for-the-badge&logo=lua">
</p>

## Sobre

A **AEX Engine** é uma fork da H-Slice para Friday Night Funkin', focada em aguentar **charts gigantes** no celular.

Ela foi feita para jogar charts pesados com **BOTPLAY**, não para jogo comum. Desenvolvida com ajuda de IA e compilada pelo GitHub Actions.

## O que tem

- **Rendering Mode (Android):** gera o vídeo em MP4 direto pela engine, sem gravar a tela. *Ainda experimental, principalmente o áudio.*
  - Qualidade de 144p a 2160p (limitada à resolução da tela)
  - 15, 30, 45 ou 60 FPS
  - Bitrate do áudio de 8 a 192 kbps
- **MemoryGuard:** acompanha o uso de RAM para tentar evitar fechamentos.
- **ChartGuard:** cuidado extra com charts grandes.

## Download

Disponível para **Android, Windows e Linux** nos [Releases](https://github.com/XisJotinha/AEXENGINE-NEW/releases).

> ⚠️ Só baixe pelos canais oficiais da AEX Engine. APKs de outros lugares podem ter vírus.

## Compilar

Pelo GitHub: **Actions → Build the game → Run workflow**.

No computador, instale o Haxe 4.3.6 ou mais novo, rode o script da pasta `setup` e depois `lime test <plataforma>`.

## Créditos

A AEX Engine só existe por causa destes projetos:

- [H-Slice](https://github.com/HRK-EXEX/H-Slice), de HRK-EXEX: a base da engine
- [AZ-Slice](https://github.com/azalea68k/AZ-Slice), de azalea68k: o repositório de onde esta fork saiu
- [P-Slice](https://github.com/Psych-Slice/P-Slice)
- Psych Engine
- Friday Night Funkin', da The Funkin' Crew

**Vai usar algo da AEX Engine na sua engine?** Fale antes com o [XisJotinha](https://github.com/XisJotinha) e dê os créditos.

Para as funções que vêm da H-Slice, fale com o HRK.

## Contato

- **Discord:** `@mrblue_offcial`

## Licença

Veja o arquivo [LICENSE](LICENSE).
