# Pre Upgrade Backup

Saves the things that are hard to recreate before a Debian or Ubuntu machine is upgraded to a new release (for example bookworm → trixie): package lists, apt sources, `/etc`, `/usr/local`, crontabs, enabled services, extra package sources (DKMS, Snap, Flatpak, pip) and the user's GNOME and VS Code settings. Everything goes into one dated folder in the user's home with a checksum file. It is not a full backup: run `Backup/Backup_USB.sh` afterwards for that. The full backup then also contains this folder.

---

## Usage

```console
chmod +x Pre_Upgrade_Backup.sh
sudo ./Pre_Upgrade_Backup.sh
```

Run it with `sudo` from your own user account. The script uses `SUDO_USER` to find the user whose settings and crontab it saves, and refuses to run as plain root.

Prerequisites:

- `tar`, `dpkg`, `apt-mark`, `runuser` (util-linux) and `sha256sum`, checked by the shared `lib/require_tools.sh`, which must exist in a parent folder.
- Optional: `dkms`, `snap`, `flatpak`, `gnome-extensions`, `dconf`, `code`. Missing tools are noted in the output files or skipped.
- For the user parts (`systemctl --user`, `gnome-extensions`), the user should be logged in, so `/run/user/<uid>` and the session bus exist.

---

## What the Script Does

### Step 1 – Checks and output folder

Stops unless it runs as root through `sudo` from a normal user. Reads `VERSION_CODENAME` from `/etc/os-release` and creates `~<user>/upgrade-backup/<codename>-<YYYY-MM-DD>/` with a `bruger/` subfolder. Running it again on the same day overwrites the files in that folder.

### Step 2 – System facts

`system.txt`: date and hostname, `/etc/os-release`, `uname -a`, `lsblk -f`, `df -hT` (without tmpfs), `/etc/fstab` without comments, `ip -br addr` and the kernel command line.

### Step 3 – Package lists

| File | Command | Use |
| --- | --- | --- |
| `pakker.txt` | `dpkg --get-selections` | Can be fed back with `dpkg --set-selections` |
| `manuelle.txt` | `apt-mark showmanual` | Packages installed on purpose |
| `hold.txt` | `apt-mark showhold` | Held packages (they block a release upgrade) |
| `versioner.txt` | `dpkg-query -W` | Package, version, architecture |
| `apt-installed.txt` | `apt list --installed` | Shows which source (suite) each package came from |

### Step 4 – Files

- `etc.tar.gz`: all of `/etc`, with permissions (`tar -czpf`). This includes apt sources and keyrings. tar warnings go to `tar-etc.err`, which is removed if it is empty.
- `usr-local.tar.gz`: all of `/usr/local`.
- `opt.txt`: a listing and the sizes of `/opt`, not the content (those programs come from packages).

### Step 5 – Cron and services

`crontab-<user>.txt` and `crontab-root.txt` (or the "no crontab" message), `services.txt` with enabled system units and `services-bruger.txt` with the user's enabled units. The user commands run through `runuser` with `XDG_RUNTIME_DIR` and `DBUS_SESSION_BUS_ADDRESS` set to the user's session.

### Step 6 – Extra package sources

`ekstra.txt`: `dkms status`, `snap list`, `flatpak list`, the user's `pip list --user`, and the contents of every `~/.local/lib/python*/site-packages`. After a release upgrade the Python minor version changes, so user packages under the old version must be reinstalled; this list shows which.

### Step 7 – User settings

- `bruger/dconf.ini`: `dconf dump /`, all GNOME settings. Restore with `dconf load / < dconf.ini`, preferably a single section at a time.
- `bruger/gnome-extensions.txt`: enabled GNOME Shell extensions.
- `bruger/vscode-extensions.txt`: VS Code extensions with versions.

### Step 8 – Checksums and permissions

Writes `SHA256SUMS` for every file (check with `sha256sum -c SHA256SUMS`), gives the whole `~/upgrade-backup` to the user and sets it to mode 700. Prints the size and exits 0, or 2 if any step failed (each failed step is marked `FEJL`).

---

## Notes

- `etc.tar.gz` contains secrets (`/etc/shadow`, SSH host keys, WireGuard and similar). After the `chown`, the user can read them; the folder is mode 700. Do not copy the folder anywhere public, and delete it once the upgrade has proven stable.
- The output and comments are in Danish (`OK`, `FEJL`, `Færdig`).
- The same idea was used by hand on the Raspberry Pis before their trixie upgrade in December 2026 (`~/upgrade-backup` with `etc-bookworm-*.tar.gz`, package lists and crontab).
- Safe to re-run: it only writes into its own dated folder.
