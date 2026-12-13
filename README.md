# cmdlets

[![Build](https://gitea.mtdcy.top:8443/mtdcy/cmdlets/actions/workflows/build-latest.yml/badge.svg)](https://gitea.mtdcy.top:8443/mtdcy/cmdlets/actions?workflow=build-latest.yml)
[![License](https://img.shields.io/badge/license-BSD%202--Clause-blue.svg)](LICENSE)

Prebuilt single-file, static or pseudo-static binaries and libraries for Linux and macOS.

## Features

- 📦 **Single-file binaries** - Easy to deploy, no dependency hell
- 🚀 **Cross-platform** - Linux (x86_64, aarch64) and macOS (Intel, Apple Silicon)
- 🔧 **Build system** - Bash script functions for creating static libraries and binaries
- 📚 **Rich library collection** - Common utilities and development libraries

## Quick Start

### Install cmdlets

```shell
bash -c "$(curl -fsSL https://cmdlets.mtdcy.top/latest/cmdlets.sh)" install
```

### Install packages

```shell
# Install bash 3.2 as default bash
cmdlets.sh install bash@3.2:bash

# Install other packages
cmdlets.sh install zlib curl wget
```

## Qucik Start (Windows)

Download bootstrap files from release page, and extract it to where you want.

Click shell.bat to start a login shell. (First run update ca certificates)

### Git For Windows 

Call env.bat to setup PATH in your session and then you can use `git' command anywhere.

## Supported Architectures

| Platform | Architecture | Status |
|----------|--------------|--------|
| Linux | x86_64 (amd64) | ✅ |
| Linux | aarch64 (ARM64) | ✅ |
| macOS | x86_64 (Intel) | ✅ |
| macOS | arm64 (Apple Silicon) | ✅ |
| Windows | x86_64 (amd64) | ✅ |

## Build

### Build on Host

```shell
# Prepare host environment (run once)
make prepare-host

# Build a library
make zlib
```

### Build with Docker

```shell
# Enable ARM emulation on x86 (optional)
sudo apt install binfmt-support qemu-user-static

# Setup environment
make cmdlets.env
source cmdlets.env

# Or manually configure
export DOCKER_IMAGE=ghcr.io/mtdcy/builder:ubuntu-22.04
export DOCKER_PLATFORM=linux/amd64  # linux/amd64 or linux/arm64

# Build
make zlib

# Build with zig cc (experimental)
export CMDLET_TARGET=$(uname -m)-linux-gnu
export CMDLET_ZIG=y
```

### Build on Remote Machine

```shell
export REMOTE_HOST=10.10.10.123
make prepare-remote-homebrew    # run once

make zlib
```

### Build Options

```shell
# Use local package cache mirror
export CMDLET_MIRRORS=http://pub.mtdcy.top

# Logging style: tty, plain, or silent
export CMDLET_LOGGING=tty

# Parallel build jobs
export CMDLET_BUILD_NJOBS=2
```

## Downloads

- 🌐 **Releases**: https://cmdlets.mtdcy.top/latest/

## Contributing

Contributions are welcome! Please read our [Commit Convention](.github/COMMIT_CONVENTION.md) before submitting PRs.

## License

- **This project**: BSD 2-Clause License
- **Built libraries**: Respective licenses (LGPL/GPL/BSD/etc. depending on source)

---

Made with 🌹 by [Chen Fang](https://github.com/mtdcy)
