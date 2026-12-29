# Guide: Synk fra 12 TB WD-drevet til 10 TB VeraCrypt-drevet

Sådan opdaterer du den anden kopi på 10 TB-drevet (VeraCrypt) fra 12 TB WD Elements-drevet. De to drev indeholder det samme: `NetBackup/`, `Dragic/`, `DashCam/` og `Kontrolsummer/`. Ved kontrollen den 26.12.2026 var de ens (429.993 filer, 6,73 TB).

Opdatér altid 12 TB-drevet fra NAS'en først, se [WD_Sync_NAS_til_12TB_Guide.md](WD_Sync_NAS_til_12TB_Guide.md). 10 TB-drevet kopieres fra 12 TB-drevet, ikke direkte fra NAS'en. Så får det præcis samme indhold, og kopieringen er meget hurtigere (USB til USB i stedet for over netværket).

---

## Kort udgave

```bash
tmux new -s sync10
cd ~/git/Linux-Scripts/Backup
sudo ./WD-Drive.sh mount                                   # 12 TB -> /mnt/backup
sudo veracrypt --text --mount /dev/sdX1 /media/veracrypt1  # 10 TB
sudo rsync -aH --info=progress2 --dry-run \
     /mnt/backup/{NetBackup,Dragic,DashCam,Kontrolsummer} /media/veracrypt1/
sudo rsync -aH --info=progress2 \
     /mnt/backup/{NetBackup,Dragic,DashCam,Kontrolsummer} /media/veracrypt1/
./WD_Kontrolsum.sh --tjek --maal /media/veracrypt1
sudo veracrypt --text --dismount /media/veracrypt1
sudo ./WD-Drive.sh umount --sluk
```

---

## 1. Montér 12 TB-drevet

```bash
tmux new -s sync10
cd ~/git/Linux-Scripts/Backup
sudo ./WD-Drive.sh mount
```

Drevet monteres på `/mnt/backup`. Er det allerede monteret af skrivebordet (f.eks. under `/media/nenad/wd-backup-data`), så fortæller scriptet det. Brug i så fald den sti i stedet for `/mnt/backup` i resten af guiden.

## 2. Montér 10 TB-drevet (VeraCrypt)

1. **Sæt 10 TB-drevet til**, og find partitionen. Det er den på ca. 9,1 TiB uden filsystem (VeraCrypt-containeren ser tom ud for Linux):
   ```bash
   lsblk -o NAME,SIZE,MODEL,FSTYPE,MOUNTPOINT
   ```
2. **Montér den** på `/media/veracrypt1`, og skriv VeraCrypt-koden, når du bliver spurgt. Erstat `sdX1` med partitionen fra trin 1:
   ```bash
   sudo veracrypt --text --mount /dev/sdX1 /media/veracrypt1
   ```
   Spørger VeraCrypt om PIM, keyfile eller "protect hidden volume", så tryk Enter for at bruge standarden (ingen).
3. **Tjek** at mappen viser de fire mapper:
   ```bash
   ls /media/veracrypt1
   ```

Du kan også montere drevet fra VeraCrypts grafiske program i slot 1. Det giver samme sti.

## 3. Se hvad der bliver kopieret (prøvekørsel)

```bash
sudo rsync -aH --info=progress2 --dry-run --itemize-changes \
     /mnt/backup/{NetBackup,Dragic,DashCam,Kontrolsummer} /media/veracrypt1/ | less
```

Linjer, der starter med `>f`, er filer, der bliver kopieret eller opdateret. Der bliver ikke skrevet noget.

## 4. Kopiér

**Kun tilføj og opdatér.** Det er det sikre valg, og intet bliver slettet på 10 TB-drevet:

```bash
sudo rsync -aH --partial --info=progress2 \
     /mnt/backup/{NetBackup,Dragic,DashCam,Kontrolsummer} /media/veracrypt1/
```

**Spejling.** Sletter også filer på 10 TB-drevet, som ikke længere findes på 12 TB-drevet. Brug den, når 12 TB-drevet selv er blevet spejlet (`WD_Backup.sh --spejl`). Kør altid en prøvekørsel først, og læs, hvad der bliver slettet (`*deleting`):

```bash
sudo rsync -aH --delete --dry-run --itemize-changes \
     /mnt/backup/{NetBackup,Dragic,DashCam,Kontrolsummer} /media/veracrypt1/ | grep deleting
sudo rsync -aH --partial --delete --info=progress2 \
     /mnt/backup/{NetBackup,Dragic,DashCam,Kontrolsummer} /media/veracrypt1/
```

Hvad tilvalgene gør:

- **Kilderne skrives uden `/` til sidst**, så hver mappe kopieres *som* mappe ind i `/media/veracrypt1/`. Det er vigtigt: med `/` til sidst lander indholdet direkte i roden af drevet.
- **`--delete`** fjerner kun filer i de fire mapper. Andet i roden af 10 TB-drevet bliver ikke rørt.
- **Formatet på VeraCrypt-volumet:** er det formateret som exFAT eller NTFS og ikke ext4, giver `-a` advarsler om ejer og rettigheder. Brug så `-rt` i stedet for `-aH`. Det kopierer filer og ændringstider, og det er det, der betyder noget her. Formatet ser du med `df -T /media/veracrypt1`.

## 5. Kontrollér 10 TB-drevet

MD5-listerne i `Kontrolsummer/` blev lavet på 12 TB-drevet og kopieret med i trin 4. Kontrollér 10 TB-drevet mod dem:

```bash
./WD_Kontrolsum.sh --tjek --maal /media/veracrypt1
```

Det læser alle filer på drevet (USB, typisk 150–200 MB/s, altså omkring 10–12 timer for 6,7 TB). Vil du kun tjekke én enhed, så tilføj `--kun Dragic`.

Vil du sammenligne de to drev direkte, fil for fil:

```bash
./WD_Sammenlign.sh 12tb=/mnt/backup 10tb=/media/veracrypt1
```

## 6. Afslut

```bash
sync
sudo veracrypt --text --dismount /media/veracrypt1
sudo ./WD-Drive.sh umount --sluk
```

Tag først drevene ud, når begge kommandoer er færdige uden fejl.

---

## Fejlfinding

| Problem | Løsning |
| --- | --- |
| `veracrypt: command not found` | Installér VeraCrypt fra veracrypt.fr (`.deb`-pakken til Debian) |
| "Incorrect password or not a VeraCrypt volume" | Forkert partition (tjek `lsblk` igen) eller forkert kode |
| `/media/veracrypt1` er optaget | `veracrypt --text --list` viser, hvad der er monteret; montér på `/media/veracrypt2` i stedet |
| rsync klager over ejer/rettigheder | Volumet er exFAT/NTFS; brug `-rt` i stedet for `-aH` (se trin 4) |
| Kan ikke afmontere ("busy") | Luk terminaler og filhåndtering, der står i mappen; `sudo fuser -vm /media/veracrypt1` viser hvem |
