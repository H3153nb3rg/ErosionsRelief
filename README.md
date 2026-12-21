# ErosionsRelief

Generatives Badlands-Relief in Processing (Java): Ein Höhenfeld wird durch eine
Tropfensimulation erodiert, in Höhenstufen zerlegt und als gestapelte Papierlagen
mit Schattenwurf gerendert. Gedacht für Drucke bis A2 bei 360 dpi und darüber.

## Starten

Den Ordner `ErosionsRelief` in Processing 4 öffnen (der Ordnername muss zur Datei
`ErosionsRelief.pde` passen) und ausführen. Es werden keine Bibliotheken benötigt.

## Pipeline

1. **Ausgangsform**: wahlweise
   - *Noise*: Noise mit Verwirbelung
   - *GPX-Höhen*: Höhenprofil eines GPX-Tracks, per inverser Distanzgewichtung zur Fläche interpoliert
   - *Growth*: Differential Growth, eine wachsende, sich faltende Kurve, als *Tafelberg*
     (Innenfläche hoch, die Falten werden zu Canyons) oder als *Grat* (Linie hoch)

   Jede Quelle lässt sich mit Noise mischen. Danach folgen Plateaus für Tafelberge und
   ein optionaler Randabfall.
2. **Fluss** (optional, zu jeder Quelle): eine offene Growth-Kurve mäandert talwärts
   und wird eingeschnitten. Tropfen, die den Fluss erreichen, werden abtransportiert,
   dadurch bleibt das Flussbett offen und Seitencanyons laufen darauf zu.
3. **Erosion**: hydraulische Tropfensimulation mit harten Gesteinsbändern und harter
   Deckschicht auf Plateauhöhe, was Stufen und Steilwände ergibt
4. **Lagen**: Marching Squares, exakt verkettete und geschlossene Pfade, Chaikin-Glättung,
   Verschachtelung (Flächen/Löcher) mit normierter Wicklung
5. **Rendern**: jede Lage wirft einen weichen Schatten auf die Lagen darunter,
   dazu Kantenlicht und Kantenschatten; berechnet in Streifen, damit auch 50+ MP
   mit wenig Speicher gehen

## Bedienung

| Taste | Funktion |
|---|---|
| Auf / Ab | Parameter wählen |
| Tab | nächste Parametergruppe |
| Links / Rechts | Wert ändern (Shift = x10) |
| R | neuer Seed |
| G | GPX-Datei laden |
| Leertaste | Erosion pausieren / fortsetzen |
| E | Erosion neu starten |
| V | Ansicht: Relief / Höhenkarte / Konturen |
| H | HUD ein/aus |
| T | TIFF exportieren |
| P | PNG exportieren |
| S | SVG exportieren |
| M | Höhenkarte exportieren |
| X | TIFF + SVG + Höhenkarte |

## Parameter

Mit `Tab` springt man zur nächsten Gruppe. Im HUD ist nur die aktive Gruppe aufgeklappt.

**Format**: Format (A4 bis A1), Ausrichtung, Export-dpi, Rasterauflösung (256 bis 1024
Punkte auf der langen Seite). Ein feineres Raster gibt mehr Detail, die Erosion dauert
aber deutlich länger (Raster 512 auf A2: etwa 15 s).

**Ausgangsform**: Quelle (Noise, GPX-Höhen, Growth), Noise-Anteil, GPX-Glättung
(Radius der Interpolation, relativ zur langen Seite), Growth-Form (Tafelberg, Grat),
Growth-Start (Kreis oder GPX-Pfad), Growth-Schritte (wie weit die Kurve wächst,
ab etwa 500 füllt sie das Blatt), Growth-Abstand in mm (Faltenbreite).
Growth-Strukturen vertragen weniger Erosion als Noise: Die Rinnen zwischen den Falten
sind geschlossene Senken und laufen sonst mit Sediment voll. Beim Umschalten auf Growth
werden die Tropfen deshalb auf 60k gesetzt. Parameter, die gerade nichts bewirken,
sind im HUD ausgegraut, mit dem Grund in Klammern.

**Terrain**: Seed, Noise-Skala, Oktaven, Verwirbelung, Plateau-Höhe und -Stärke, Randabfall.

**Fluss**: Tiefe (0 = aus, sichtbar ab etwa 0.3), Breite in mm, Mäander (Wachstumsschritte),
folgt Tal (wie stark der Lauf in Senken gezogen wird), Start (Linie über die lange
Seite oder GPX-Pfad).

**Erosion**: Tropfenanzahl (in Tausend, bezogen auf ein 256er-Raster, die Dichte bleibt
also bei jedem Raster gleich), Erosionsrate, Ablagerung, Trägheit, Schichthärte,
Schichtanzahl.

**Lagen**: Anzahl, Modus (*Passepartout* mit Rand auf voller Höhe oder *frei*),
Randbreite, Höhenstufen (linear oder gleiche Fläche je Lage), Glättung, Entfernen
von Kleinteilen unter x mm².

**Darstellung**: Lichtwinkel, Schattenlänge und -weichheit in mm, Schattenstärke,
Kantenlicht, Palette (Mancos, Papier, Wüste, Gletscher, Grau).

Alle Schatten- und Kantenmaße sind in mm angegeben, Vorschau und Export sehen
daher gleich aus, egal mit welcher dpi-Zahl.

## GPX

Mit `G` eine GPX-Datei wählen. Liegt eine Datei `data/track.gpx` im Sketch-Ordner, wird sie
beim Start automatisch geladen. Gelesen werden Track- und Routenpunkte mit Höhe (`ele`).
Der Track wird abstandstreu genähert projiziert und auf 80 % der Fläche eingepasst.
In der Ansicht *Höhenkarte* (`V`) sind GPX-Pfad (orange), Growth-Kurve (türkis) und
Fluss (blau) eingeblendet. Zum Ausprobieren liegt `examples/beispiel_rundweg.gpx` bei.

## Export

Jeder Export landet in einem eigenen Ordner `export/erosion_<datum>_<zeit>_s<seed>/`:

- `relief_A2_360dpi.tif`: unkomprimiert, RGB 8 bit, dpi im Header (A2 @ 360 dpi: 5953 x 8419 px, ca. 150 MB)
- `relief_A2_360dpi.png`: dasselbe Bild verlustfrei komprimiert, dpi im pHYs-Chunk
- `relief_A2.svg`: alle Lagen als gefüllte Ebenen in mm (Inkscape, Affinity, Illustrator)
- `heightmap.png`: Höhenfeld in Rasterauflösung
- `params.txt`: alle Parameter zum Reproduzieren

TIFF und PNG werden streifenweise direkt in die Datei geschrieben. Das ganze Bild
liegt nie im Speicher, A2 @ 360 dpi läuft mit unter 1 GB Heap in etwa 30 s pro Datei.

## Dateien

| Tab | Inhalt |
|---|---|
| `ErosionsRelief.pde` | Konstanten, Parameter, Setup/Draw, HUD, Eingabe |
| `Terrain.pde` | Höhenfeld: Quelle, Mischung, Plateaus, Fluss; Höhenkarten-Ansicht |
| `Gpx.pde` | GPX lesen, projizieren, Höhenfeld aus dem Höhenprofil |
| `Growth.pde` | Differential Growth, Tafelberg/Grat, Fluss, Kurven-Overlay |
| `Erosion.pde` | Tropfensimulation |
| `Contours.pde` | Marching Squares, Verschachtelung, Glättung, Konturansicht |
| `Render.pde` | Streifen-Renderer mit Schatten und Kantenlicht |
| `Export.pde` | TIFF, PNG, SVG, Höhenkarte, Parameterdatei |
