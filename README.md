# Linux Tools

A collection of practical Linux utilities and scripts by **GoatTheGamer** — built for fast setup, system maintenance, and everyday server/desktop workflows.

## What's Inside

- **System optimization & cleanup** — remove junk files, clear caches, and tune common Debian/Ubuntu settings
- **Setup helpers** — quick scripts for installing and configuring common tools
- **Admin utilities** — small commands for routine Linux management tasks

> This repo is a growing toolbox. Scripts are kept simple, readable, and easy to modify.

## Featured: GoatX Optimizer

`goatx-optimize.sh` is a Debian/Ubuntu system optimizer with an animated ASCII GUI.

**Features:**
- Auto-detects Debian/Ubuntu (including compatible derivatives)
- Animated ASCII loading/banner interface
- Cleans APT cache, unused packages, journals, temp files, thumbnails, and crash reports
- Drops RAM caches safely (`sync` + `drop_caches`)
- Applies safe sysctl performance tuning
- Runs SSD TRIM and enables `fstrim.timer` when available
- Logs actions and shows before/after disk/RAM summary

### Run

```bash
git clone https://github.com/GoatTheGamer/linux-tools.git
cd linux-tools
chmod +x goatx-optimize.sh
sudo bash goatx-optimize.sh
