# Guide: Synk fra NAS til 12 TB WD-drevet

Sådan opdaterer du backuppen af de tre NAS-shares (`NetBackup`, `Dragic`, `DashCam`) på det krypterede 12 TB WD Elements-drev med [WD_Backup.sh](WD_Backup.md).

Rækkefølgen er altid: **NAS → 12 TB → 10 TB**. Den anden kopi (10 TB VeraCrypt) opdateres bagefter fra 12 TB-drevet, se [WD_Sync_12TB_til_10TB_Guide.md](WD_Sync_12TB_til_10TB_Guide.md).

---

## Kort udgave

```bash
tmux new -s backup
cd ~/git/Linux-Scripts/Backup
sudo ./WD_Backup.sh --mangler        # hvor meget mangler?
sudo ./WD_Backup.sh                  # kopiér (kun tilføj og opdatér)
sudo ./WD-Drive.sh umount --sluk     # afmontér, lås og sluk drevet
```

---

## 1. Forbered

1. **Sæt 12 TB-drevet til** laptoppen (USB).
2. **Kør i `tmux`.** En fuld kopiering kan tage mange timer, og i `tmux` overlever den, at terminalvinduet bliver lukket:
   ```bash
   tmux new -s backup
   ```
   Kommer du tilbage senere, så skriv `tmux attach -t backup`.
3. **Gå til mappen:**
   ```bash
   cd ~/git/Linux-Scripts/Backup
   ```
4. **Undgå NAS-vedligehold samtidig.** Antivirus-fuldscanningen og den udvidede SMART-test (søndag) starter kl. 03:00 og gør NAS'en meget langsom. Kopierer du om natten, så sæt dem på pause eller flyt dem i DSM.

Du behøver ikke selv montere noget. `WD_Backup.sh` låser drevet op (med `/root/wd-backup.key` eller ved at spørge om koden), monterer det på `/mnt/backup` og monterer NAS-shares via `File_Handle/SMB.sh`, hvis de ikke allerede er monteret.

## 2. Se hvad der mangler (valgfrit)

```bash
sudo ./WD_Backup.sh --mangler
```

Viser pr. job (NetBackup, Dragic, DashCam), hvor mange filer og hvor meget data der mangler på drevet. Der bliver ikke kopieret noget. Vil du også se, hvad en spejling ville slette:

```bash
sudo ./WD_Backup.sh --mangler --spejl
```

## 3. Kopiér

**Normal kørsel:** tilføjer nye og opdaterer ændrede filer. Intet bliver slettet på drevet.

```bash
sudo ./WD_Backup.sh
```

Nyttige varianter:

| Kommando | Hvornår |
| --- | --- |
| `sudo ./WD_Backup.sh --tael-foerst` | Tæl først, og spring job over, hvor intet mangler |
| `sudo ./WD_Backup.sh --kun Dragic` | Kun ét job |
| `sudo ./WD_Backup.sh --torloeb` | Prøvekørsel: vis hvad der ville ske, skriv intet |
| `sudo ./WD_Backup.sh --plads` | Tjek først at der er plads nok |
| `sudo ./WD_Backup.sh --luk` | Afmontér og lås drevet, når den er færdig |

**Spejling:** sletter også filer på drevet, som ikke længere findes på NAS'en. Kør altid en prøvekørsel først, og læs listen over, hvad der bliver slettet:

```bash
sudo ./WD_Backup.sh --torloeb --spejl
sudo ./WD_Backup.sh --spejl
```

Når kopieringen er færdig, kører `WD_Backup.sh` automatisk [WD_Kontrolsum.sh](WD_Kontrolsum.md), som opdaterer MD5-listerne i `/mnt/backup/Kontrolsummer/` for nye og ændrede filer.

## 4. Tjek resultatet

Til sidst viser scriptet en tabel med job, status og tid, og stien til loggen (`~/wd-backup-logs/wd-backup-<tid>.log`).

| Status | Betydning |
| --- | --- |
| `OK` | Alt kopieret |
| `INTET NYT` | Intet manglede (med `--tael-foerst`) |
| `DELVIS` | rsync-kode 23: nogle filer kunne ikke læses. Se loggen |
| `AFBRUDT` / `FEJL <kode>` | Kør igen, så fortsætter den, hvor den slap |

Vil du kontrollere drevets indhold mod MD5-listerne:

```bash
./WD_Kontrolsum.sh --tjek --maal /mnt/backup
```

## 5. Afslut

```bash
sudo ./WD-Drive.sh umount --sluk
```

Afmonterer drevet, låser det og slukker USB-drevet, så det kan tages ud med det samme. Skal du videre med 10 TB-drevet, så lad 12 TB-drevet være monteret, og fortsæt med [WD_Sync_12TB_til_10TB_Guide.md](WD_Sync_12TB_til_10TB_Guide.md).

---

## Fuld kontrol af alle kopier (valgfrit)

[WD_Sammenlign.sh](WD_Sammenlign.md) hasher NAS'en, 12 TB og 10 TB og sammenligner fil for fil. Det tager cirka to døgn, fordi NAS'en kun leverer omkring 30 MB/s. Det er derfor kun nødvendigt en gang imellem, f.eks. efter en større oprydning:

```bash
./WD_Sammenlign.sh nas=/mnt 12tb=/mnt/backup 10tb=/media/veracrypt1
```

## Fejlfinding

| Problem | Løsning |
| --- | --- |
| "drevet er ikke tilsluttet" | Tjek USB-kablet; `./WD-Drive.sh status` |
| Et NAS-share kan ikke monteres | Tjek at NAS'en svarer (`ping 192.168.1.50`), og prøv `sudo ../File_Handle/SMB.sh Dragic mount` |
| Meget lav hastighed | Se om antivirus-scanning eller SMART-test kører på NAS'en (DSM → Ressourceovervågning) |
| Drevet er stadig låst op efter en fejl | `sudo ./WD-Drive.sh umount` |
