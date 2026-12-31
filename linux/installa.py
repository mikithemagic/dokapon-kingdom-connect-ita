#!/usr/bin/env python3
"""Traduzione italiana di Dokapon Kingdom: Connect (Steam) - SteamOS / Linux.

  installa.py                        installa l'italiano (tiene una copia dei file originali)
  installa.py --ripristina           rimette i file originali
  installa.py --cartella "/percorso" usa la cartella indicata invece di cercarla

Codici di uscita: 0 riuscito, 1 non riuscito (nessun file del gioco modificato).
Stesso formato di patch e stessa cartella delle copie di installa.ps1 (Windows).
"""
import argparse
import gzip
import hashlib
import os
import re
import shutil
import struct
import sys
from pathlib import Path

APPID = "2338140"
NOME = "Dokapon Kingdom Connect"
FILE = [("assets/Data_eng.cpk", "Data_eng.dkp"), ("DkkStm.exe", "DkkStm.dkp")]


class Errore(Exception):
    pass


def impronta(f):
    h = hashlib.sha256()
    with open(f, "rb") as i:
        for blocco in iter(lambda: i.read(1 << 20), b""):
            h.update(blocco)
    return h.hexdigest()


def trova_gioco():
    casa = Path.home()
    basi = [
        casa / ".local/share/Steam",
        casa / ".steam/steam",
        casa / ".steam/root",
        casa / ".var/app/com.valvesoftware.Steam/.local/share/Steam",  # Flatpak
        casa / "snap/steam/common/.local/share/Steam",
    ]
    librerie = list(basi)
    for base in basi:  # le altre librerie (anche la scheda SD dello Steam Deck)
        vdf = base / "steamapps/libraryfolders.vdf"
        if vdf.is_file():
            testo = vdf.read_text(encoding="utf-8", errors="replace")
            librerie += [Path(m.replace("\\\\", "\\")) for m in re.findall(r'"path"\s+"([^"]+)"', testo)]
    for libreria in librerie:
        cartella = NOME
        acf = libreria / "steamapps" / f"appmanifest_{APPID}.acf"
        if acf.is_file():
            m = re.search(r'"installdir"\s+"([^"]+)"', acf.read_text(encoding="utf-8", errors="replace"))
            if m:
                cartella = m.group(1)
        gioco = libreria / "steamapps/common" / cartella
        if (gioco / "DkkStm.exe").is_file():
            return gioco.resolve()
    return None


def gioco_aperto():
    for cmd in Path("/proc").glob("[0-9]*/cmdline"):
        try:
            if b"DkkStm.exe" in cmd.read_bytes():
                return True
        except OSError:
            pass
    return False


# formato delle patch: gzip; 'DKP1', sha256 originale, sha256 italiano, lunghezza (u64), operazioni (u32),
# poi per ogni operazione: posizione, byte da copiare, byte nuovi (u32); in fondo tutti i byte nuovi
def leggi_patch(f):
    z = gzip.decompress(Path(f).read_bytes())
    if z[:4] != b"DKP1":
        raise Errore(f"Patch non valida: {f}")
    return {"z": z, "orig": z[4:36].hex(), "ita": z[36:68].hex(), "n": struct.unpack_from("<I", z, 76)[0]}


def scrivi_italiano(p, da, a):
    x, z = Path(da).read_bytes(), p["z"]
    q, d = 80, 80 + 12 * p["n"]
    with open(a, "wb") as out:
        for _ in range(p["n"]):
            pos, copia, nuovi = struct.unpack_from("<III", z, q)
            q += 12
            out.write(x[pos : pos + copia])
            out.write(z[d : d + nuovi])
            d += nuovi


def esegui(ripristina, cartella):
    if cartella:
        gioco = Path(cartella).expanduser()
    else:
        gioco = trova_gioco()
    while not gioco or not (gioco / "DkkStm.exe").is_file():
        if cartella:
            raise Errore(f"In questa cartella non c'è il gioco: {gioco}")
        print("Non trovo il gioco. In Steam: proprietà del gioco > File installati > Sfoglia.")
        try:
            testo = input("Incolla qui il percorso della cartella (Invio per uscire): ").strip().strip("'\"")
        except EOFError:
            testo = ""
        if not testo:
            raise Errore("Nessuna cartella indicata.")
        gioco = Path(testo).expanduser()
    print(f"Gioco: {gioco}")
    if gioco_aperto():
        raise Errore("Il gioco è aperto: chiudilo e riprova.")

    copie = gioco / "_originali_prima_della_traduzione"
    elenco = copie / "versioni_installate.txt"
    noti = elenco.read_text(encoding="ascii", errors="replace").lower().split() if elenco.is_file() else []
    qui_patch = Path(__file__).resolve().parent

    # 1) tutti i controlli, prima di toccare qualcosa
    voci = []
    for dove, patch in FILE:
        v = {"dove": dove, "p": leggi_patch(qui_patch / patch), "qui": gioco / dove}
        v["copia"] = copie / Path(dove).name
        if not v["qui"].is_file():
            raise Errore(f"Manca un file del gioco: {v['qui']}")
        v["ora"] = impronta(v["qui"])
        v["buona"] = v["copia"].is_file() and impronta(v["copia"]) == v["p"]["orig"]
        if v["ora"] != v["p"]["orig"]:
            if v["ora"] != v["p"]["ita"] and v["ora"] not in noti:
                raise Errore(
                    f"{dove} non è la versione prevista (gioco aggiornato, o un'altra mod).\n"
                    "  In Steam usa Proprietà > File installati > Verifica integrità, poi riprova."
                )
            if not v["buona"] and (ripristina or v["ora"] != v["p"]["ita"]):
                raise Errore(
                    f"Manca la copia originale di {dove}.\n"
                    "  In Steam usa Proprietà > File installati > Verifica integrità: rimette i file originali."
                )
        v["meta"] = v["p"]["orig"] if ripristina else v["p"]["ita"]
        voci.append(v)

    voci_da_fare = [v for v in voci if v["ora"] != v["meta"]]
    if not voci_da_fare:
        print("I file sono già quelli originali." if ripristina else "La traduzione è già installata.")
        return

    temp, fatti = [], []
    try:
        # 2) copia degli originali, poi i file nuovi accanto a quelli del gioco
        if not ripristina:
            copie.mkdir(exist_ok=True)
        for v in voci_da_fare:
            if not ripristina and not v["buona"]:
                shutil.copy2(v["qui"], v["copia"])
                if impronta(v["copia"]) != v["p"]["orig"]:
                    raise Errore(f"Copia di sicurezza non riuscita: {v['copia']}")
            v["nuovo"] = v["qui"].with_name(v["qui"].name + ".nuovo")
            temp.append(v["nuovo"])
            print(f"Preparo {v['dove']}...")
            if ripristina:
                shutil.copyfile(v["copia"], v["nuovo"])
            else:
                scrivi_italiano(v["p"], v["copia"], v["nuovo"])
            if impronta(v["nuovo"]) != v["meta"]:
                raise Errore(f"File preparato non corretto: {v['dove']}")
            shutil.copymode(v["qui"], v["nuovo"])  # DkkStm.exe deve restare eseguibile

        # 3) scambio: se qualcosa va storto si torna com'era
        if not ripristina:
            with open(elenco, "a", encoding="ascii") as o:
                o.writelines(v["p"]["ita"] + "\n" for v in voci)
        for v in voci_da_fare:
            v["vecchio"] = v["qui"].with_name(v["qui"].name + ".vecchio")
            os.replace(v["qui"], v["vecchio"])
            fatti.append(v)
            os.replace(v["nuovo"], v["qui"])
        # da qui il lavoro è fatto: un errore nella pulizia non deve far tornare indietro
        scambiati, fatti = fatti, []
        for v in scambiati:
            try:
                v["vecchio"].unlink()
            except OSError:
                print(f"Avviso: puoi cancellare a mano {v['vecchio']}")
    finally:
        for v in fatti:
            if v["vecchio"].is_file():
                os.replace(v["vecchio"], v["qui"])
        for t in temp:
            t.unlink(missing_ok=True)
    print("Fatto: file originali ripristinati." if ripristina else "Fatto: traduzione italiana installata. Buon divertimento!")


def main():
    a = argparse.ArgumentParser(description="Traduzione italiana di Dokapon Kingdom: Connect")
    a.add_argument("--ripristina", action="store_true", help="rimette i file originali")
    a.add_argument("--cartella", help="cartella del gioco")
    o = a.parse_args()
    try:
        esegui(o.ripristina, o.cartella)
    except (Errore, OSError, KeyboardInterrupt) as e:
        print(f"\nNON RIUSCITO: {e}\nI file del gioco sono rimasti come prima.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
