![swizzin](http://i.imgur.com/JZlDKP1.png)

[![CI](https://github.com/Haulien/swizzin-upd/actions/workflows/ci.yml/badge.svg)](https://github.com/Haulien/swizzin-upd/actions/workflows/ci.yml) ![GitHub](https://img.shields.io/github/license/Haulien/swizzin-upd) ![GitHub last commit](https://img.shields.io/github/last-commit/Haulien/swizzin-upd)

# 3.16.0 Stable

> **This is a personal fork of [swizzin](https://github.com/swizzin/swizzin)**, maintained for my own seedbox since upstream went quiet. It adds rTorrent 0.16 support (versions read from GitHub, with `.rtorrent.rc` conversion) and ruTorrent updates; see the [changelog](CHANGELOG.md). It isn't affiliated with the swizzin team, so please don't take issues with it to their Discord or GitHub: [open an issue here](https://github.com/Haulien/swizzin-upd/issues/new/choose) instead.

## What is swizzin?
Swizzin is a light, modular seedbox solution that can be installed on Debian 11/12 or Ubuntu 20.04/22.04/24.04. The QuickBox package repo has been ported over for your installing pleasure, including the panel -- if you so choose!

Box has been revamped to reduce and consolidate the amount of commands you need to remember to manage your seedbox. More on this below. In addition to that, additional add-on packages can be installed during installation. No need to wait until the installer finishes! Now with unattended installs!

## Installation
You can either use the quick installation method (recommended) or you can wile out with installations options using the advanced setup.
### Quick Start
Just paste this in your terminal as root and go! This will ask you all the necessary questions to get you set up. Use your arrow keys, tab (to go to next field), space (to select) and enter (to confirm) to navigate the interactive boxes.

You can see what that looks like here:

<!-- [![asciicast](https://asciinema.org/a/iz7DBvcNXcgbYWddIJmzoWMCv.svg)](https://asciinema.org/a/iz7DBvcNXcgbYWddIJmzoWMCv) -->

Using `wget`:
```shell
bash <(wget -qO - https://raw.githubusercontent.com/Haulien/swizzin-upd/master/setup.sh) && . ~/.bashrc
```

Using `curl`:
```shell
bash <(curl -sL https://raw.githubusercontent.com/Haulien/swizzin-upd/master/setup.sh) && . ~/.bashrc
```

### Moving an existing swizzin install to this fork
Already running swizzin? You don't need to reinstall. As root, point your install at this fork and update:

```shell
cd /etc/swizzin
git remote set-url origin https://github.com/Haulien/swizzin-upd.git
rm -f .dev.lock
box update
```

From then on `box update` pulls from this fork. To get the newer rTorrent and ruTorrent, run `box upgrade rtorrent` (pick a version from the menu, or **Other** to type one) and `box upgrade rutorrent`. Each user's `.rtorrent.rc` is converted for the new version, and the old one is kept as `.rtorrent.rc.bak-<date>-<time>`.

To go back to upstream swizzin, first run `box upgrade rtorrent` here and pick a version upstream offers (0.15.5 or older), so your `.rtorrent.rc` files are converted back. Then set the remote to `https://github.com/swizzin/swizzin.git` and run `box update`.

### Make sure you are root

Either login directly as root or elevate to root with proper login settings with either `su -` or `sudo -i`.

Don't use `su` or something like `sudo -s` (which is the default under Ubuntu when using sudo). You won't be fully logged in as root and certain environment variables not having the full perspective of root will cause failures.

#### You can't tell me how to `su`! (`su` vs `su -`)
Since the inclusion of mandatory cracklib checks, we've seen an uptick in users having an issue passing the cracklib check as the installer can't seem to find the `cracklib-check` binary despite it being installed. This is because `/sbin` and derivative paths have not been properly set due to your chosen method of escalation. If you have troubles passing cracklib, then there's a very good chance you escalated to root with `su` instead of `su -`. `su` simply changes you to root user while `su -` goes through the entire login process and correctly resets all environmental variables as if you had logged in directly as root. Please always use `su -` when interacting with swizzin if this is your chosen method of privilege escalation.

More info [here](https://unix.stackexchange.com/questions/7013/why-do-we-use-su-and-not-just-su)


### Advanced setup

There's a whole bunch of options for the setup.sh to achieve custom/unattended setups, which you can read all about [in this article](https://swizzin.ltd/guides/advanced-setup). Here are a couple of examples what you can do with it.

Want to use your local swizzin clone instead of cloning upstream? Use the `--local` flag!
```bash
git clone https://github.com/<your-fork>/swizzin.git
sudo bash swizzin/setup.sh --local
```

Want to specify the user and their password? And the packages to have installed? Use the `--user` and `--pass` flags, and add packages as arguments!
```bash
bash <(curl -sL https://raw.githubusercontent.com/Haulien/swizzin-upd/master/setup.sh) --unattend qbittorrent nginx panel --user tester --pass test1234
```

Want something a bit more complex, specify package install variables, don't want a super long command to type, and store the configuration? Use the `--env` flag with your custom `env` file! (see the [unattended.example.env](unattended.example.env) file for an example)
```bash
bash <(curl -sL https://raw.githubusercontent.com/Haulien/swizzin-upd/master/setup.sh) --env /path/to/your/env/file/here.env
```

### Supported Operating Systems

Long-term support branches only:

-   Debian 11/12
-   Ubuntu 20.04/22.04/24.04

## Support and Help

swizzin's [documentation](https://swizzin.ltd/getting-started) still covers most of how this fork works, so it's worth a look first.

For anything else, whether it's a bug, a question or an idea, [open an issue](https://github.com/Haulien/swizzin-upd/issues/new/choose) on this fork. It helps to include:
- the commit you're on (`box update` prints it: "HEAD is now set to ...")
- your OS (`lsb_release -ds`)
- what you ran, and the relevant part of `/root/logs/swizzin.log`

## This is my box. There are many like it, but this one is mine
Box is a great tool, but it didn't quite do everything I wanted it to. That's why I've upgraded it and added a few commands intended to make your life a bit easier.

Box functions:

-   list - list all available packages in the repo and a description, if available.
    -   Usage: `box list`
-   install - installs a package from the script repository. Accepts one or more package.
    -   Usage: `box install sickrage couchpotato plex`
-   remove - removes an installed package. Accepts one or more package
    -   Usage: `box remove sonarr radarr`
-   adduser - adds a new user. Define a single user with the command.
    -   Usage: `box adduser freeloadingfriend`
-   deluser - deletes the specified user. Define a single user with the command.
    -   Usage: `box deluser exgirlfriend`
-   chpasswd - changes the password for a user. Define a single user with the command.
    -   Usage: `box chpasswd forgetfulfriend`
-   update - use this command to update your box with the newest changes from github
    -   Usage: `box update`
-   upgrade - upgrade the given package (available scripts are in scripts/upgrade)
    -   Usage: `box upgrade nginx`
-   rmgrsec - removes grsec kernels installed by ovh
    -   Usage: `box rmgrsec`
-   rtx - starts the r(u)Torrent extras management interface (`rtx` alone will also do)
    -   Usage: `box rtx` or `rtx`


## Contributing
We welcome any bug fixes, improvements or new applications submitted through Pull Requests. We have a short [Contributing guideline](CONTRIBUTING.md) that we'd like you to consult before so that we can keep our code clean and organized and keep your submissions supported properly.

To talk about a change before making it, [open an issue](https://github.com/Haulien/swizzin-upd/issues/new/choose).

## Donations

This fork doesn't take donations. If you'd like to support the original swizzin authors, you can donate to them as described in the [Donations section of the original README](https://github.com/swizzin/swizzin#donations).
