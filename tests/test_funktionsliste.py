#!/usr/bin/env python3
"""Pruefung der Funktionsliste docs/funktionen/funktionsliste.tsv (stdlib, ohne Godot und Engine).

Geprueft wird: Kopf und Feldzahl, eindeutige IDs, Wertebereiche, Belege (Test muss im genannten
Stand existieren, Nutzerbestaetigung nur bei weggelassen), Vollstaendigkeit (91 Zero-K-Befehle
der Inventur G0 Teil A, 10 Engine-Zustaende, jede Quelldatei aus docs/funktionen/quelle-dateien.tsv
mindestens einmal, die Nutzer-Widgets ZKG-121/122).

Aufruf: python3 tests/test_funktionsliste.py
Umgebungsvariable FUNKTIONSLISTE_TSV: andere Liste pruefen (fuer Mutationskontrollen).
"""
import csv
import os
import re
import subprocess
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TSV = os.environ.get("FUNKTIONSLISTE_TSV", os.path.join(ROOT, "docs", "funktionen", "funktionsliste.tsv"))
QUELLE = os.path.join(ROOT, "docs", "funktionen", "quelle-dateien.tsv")

KOPF = ["ID", "Widget/Gadget", "Funktion", "Weg", "Status", "Ticket", "Beleg", "Quelle", "Hinweis"]
WEGE = {"laeuft selbst", "ueber Brueckenweg", "Nachbau", "Widget-Knopf", "ungeklaert"}
STATUS = {"fertig", "teilweise", "offen", "weggelassen"}
ZK_BEFEHLE = 91      # Inventur G0 Teil A: Befehle aus customcmds.lua (Zaehlnachweis, MORPH-Bereiche als je 1 Zeile)
ZK_ZUSTAENDE = 10    # Inventur G0 Teil A: Engine-Standardzustaende
NUTZER_TICKETS = {"ZKG-121", "ZKG-122"}
TEST_BELEG = re.compile(r"^Test: (?P<pfad>[^\s:@]+)(::(?P<name>\w+))?(@(?P<sha>[0-9a-f]{7,40}))?$")


def lies(pfad):
    with open(pfad, encoding="utf-8", newline="") as f:
        return list(csv.reader(f, delimiter="\t", quoting=csv.QUOTE_NONE))


def inhalt(pfad, sha):
    """Dateiinhalt im Arbeitsbaum oder, mit @sha, im genannten Commit."""
    if sha:
        r = subprocess.run(["git", "-C", ROOT, "show", f"{sha}:{pfad}"], capture_output=True, text=True)
        return r.stdout if r.returncode == 0 else None
    p = os.path.join(ROOT, pfad)
    if not os.path.isfile(p):
        return None
    with open(p, encoding="utf-8", errors="replace") as f:
        return f.read()


class Funktionsliste(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.zeilen = lies(TSV)
        cls.kopf, cls.daten = cls.zeilen[0], cls.zeilen[1:]

    def test_kopf_und_feldzahl(self):
        self.assertEqual(self.kopf, KOPF)
        for z in self.daten:
            self.assertEqual(len(z), len(KOPF), f"Feldzahl falsch: {z[:2]}")

    def test_ids_eindeutig_und_werte(self):
        ids = [z[0] for z in self.daten]
        self.assertEqual(len(ids), len(set(ids)), "doppelte ID")
        for z in self.daten:
            self.assertIn(z[3], WEGE, f"Weg unbekannt: {z[0]}")
            self.assertIn(z[4], STATUS, f"Status unbekannt: {z[0]}")
            self.assertTrue(all(z[i] for i in range(len(KOPF)) if KOPF[i] != "Hinweis"),
                            f"leeres Pflichtfeld: {z[0]}")

    def test_belege(self):
        for z in self.daten:
            id_, status, beleg = z[0], z[4], z[6]
            m = TEST_BELEG.match(beleg)
            if status == "fertig":
                self.assertTrue(m, f"fertig ohne gueltigen Test-Beleg: {id_}")
            if status == "weggelassen":
                self.assertTrue(beleg.startswith("Nutzerbestaetigung: "),
                                f"weggelassen ohne Nutzerzustimmung: {id_}")
            if status == "offen":
                self.assertFalse(beleg.startswith("Nutzerbestaetigung"), f"offen mit Nutzerbestaetigung: {id_}")
            if m:
                pfad, name, sha = m.group("pfad"), m.group("name"), m.group("sha")
                text = inhalt(pfad, sha)
                self.assertIsNotNone(text, f"Beleg-Datei fehlt im Stand: {id_} {beleg}")
                if name:
                    self.assertRegex(text, rf"def {name}\(", f"Test {name} fehlt in {pfad}: {id_}")

    def test_weg_fuer_ueberbrueckung_nicht_fertig(self):
        # ueber Brueckenweg allein ist keine Pruefung: nur mit Beleg fertig
        for z in self.daten:
            if z[3] == "ueber Brueckenweg" and z[4] == "fertig":
                self.assertTrue(TEST_BELEG.match(z[6]), f"Brueckenweg fertig ohne Beleg: {z[0]}")

    def test_vollstaendigkeit_zero_k_befehle(self):
        n = sum(1 for z in self.daten if z[0].startswith("G0-A-"))
        self.assertEqual(n, ZK_BEFEHLE, "Zaehlnachweis Befehle (Inventur G0 Teil A) stimmt nicht")
        m = sum(1 for z in self.daten if z[0].startswith("G0-Z-"))
        self.assertEqual(m, ZK_ZUSTAENDE, "Zaehlnachweis Engine-Zustaende stimmt nicht")

    def test_vollstaendigkeit_quelldateien(self):
        quelle = lies(QUELLE)[1:]
        self.assertGreater(len(quelle), 200)
        heu = "\n".join("\t".join([z[1], z[7]]) for z in self.daten)
        fehlend = [f"{g} {d}" for g, d in quelle if d not in heu]
        self.assertEqual(fehlend, [], "Quelldateien ohne Zeile")

    def test_nutzer_widgets_enthalten(self):
        tickets = {z[5] for z in self.daten if z[7].startswith("ablage/nutzer-widgets")}
        self.assertTrue(NUTZER_TICKETS <= tickets, "Nutzer-Widgets ZKG-121/122 fehlen")

    def test_g0_g1_keine_weglassung_ohne_rueckfrage(self):
        for z in self.daten:
            if z[0].startswith(("G0", "G1")):
                self.assertNotEqual(z[4], "weggelassen", f"Einheitenverhalten weggelassen: {z[0]}")


if __name__ == "__main__":
    unittest.main()
