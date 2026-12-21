/*
 * ErosionsRelief – generatives Badlands-Relief aus gestapelten Lagen
 *
 * Pipeline:
 *   Höhenfeld (Noise + Verwirbelung + Plateaus/Tafelberge)
 *   -> hydraulische Erosion (Tropfensimulation, harte Gesteinsbänder + Deckschicht)
 *   -> Höhenlinien (Marching Squares, geschlossene Pfade)
 *   -> gestapelte Lagen mit Schattenwurf, gerendert in Streifen bis A2 @ 360 dpi und mehr
 *
 * Tabs:
 *   ErosionsRelief  Konstanten, Parameter, Setup/Draw, HUD, Eingabe
 *   Terrain         Höhenfeld (Quelle Noise / GPX / Growth, Mischung, Fluss)
 *   Gpx             GPX einlesen, projizieren, Höhenfeld aus dem Höhenprofil
 *   Growth          Differential Growth (Tafelberg/Grat als Quelle, mäandernder Fluss)
 *   Erosion         Tropfensimulation
 *   Contours        Marching Squares, Verschachtelung, Glättung
 *   Render          Streifen-Renderer mit Schatten und Kantenlicht
 *   Export          TIFF/PNG (gestreamt, mit dpi), SVG, Höhenkarte, Parameter
 *
 * Tasten:
 *   Auf/Ab        Parameter wählen         Tab  nächste Gruppe
 *   Links/Rechts  Wert ändern (Shift = x10)
 *   R             neuer Seed
 *   G             GPX-Datei laden (data/track.gpx wird beim Start automatisch geladen)
 *   Leertaste     Erosion pausieren / fortsetzen
 *   E             Erosion neu starten
 *   V             Ansicht: Relief / Höhenkarte / Konturen
 *   H             HUD ein/aus
 *   T  TIFF   P  PNG   S  SVG   M  Höhenkarte   X  TIFF + SVG + Höhenkarte
 */

import java.util.Locale;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.zip.CRC32;
import java.util.zip.Deflater;
import java.util.zip.DeflaterOutputStream;
import java.io.FileOutputStream;
import java.io.BufferedOutputStream;
import java.io.DataOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;

// ---------------- Konstanten ----------------
final int   DROPS_PER_FRAME   = 4000;   // bei Raster 256, wird mit der Auflösung skaliert
final int   BRUSH_RADIUS      = 3;      // Erosionspinsel bei Raster 256
final float EDGE_MM           = 0.3;    // Breite der Kantenlichter
final float MIN_POINT_DIST_MM = 0.05;   // Punktausdünnung der Pfade
final int   BAND_ROWS         = 256;    // Zeilen pro Render-Streifen

String[] FORMAT_NAMES = { "A4", "A3", "A2", "A1" };
float[][] FORMAT_MM   = { { 210, 297 }, { 297, 420 }, { 420, 594 }, { 594, 841 } };
int[]    GRID_OPTIONS = { 256, 384, 512, 640, 768, 1024 };
String[] GRID_NAMES   = { "256", "384", "512", "640", "768", "1024" };

final int LV_FORMAT = -1, LV_TERRAIN = 0, LV_EROSION = 1, LV_CONTOUR = 2, LV_RENDER = 3, LV_EXPORT = 4;

String[] PAL_NAMES = { "Mancos", "Papier", "Wüste", "Gletscher", "Grau" };
int[][] PALS = {
  { #39444C, #5F6C73, #8C9594, #B3AE9F, #D3C3A2, #EADDC0 },
  { #DEDDD8, #E9E8E3, #F1EFEA, #F7F5F0, #FCFBF7 },
  { #4E2618, #7E3B22, #AA592C, #CC8045, #E2AE73, #F2DAB0 },
  { #17263A, #2B4A63, #577D96, #97B6C7, #D3E2EA, #FFFFFF },
  { #2A2A2A, #8A8A8A, #F0F0F0 }
};
String[] VIEW_NAMES = { "Relief", "Höhenkarte", "Konturen" };

// ---------------- Parameter ----------------
class Param {
  String group, name;
  float v, min, max, step;
  boolean isInt;
  int level;
  String[] labels;

  Param(String group, String name, float v, float min, float max, float step, boolean isInt, int level) {
    this.group = group; this.name = name; this.v = v; this.min = min; this.max = max;
    this.step = step; this.isInt = isInt; this.level = level;
  }
  Param withLabels(String[] l) { labels = l; return this; }
  int i() { return round(v); }
  String show() {
    if (labels != null) return labels[constrain(round(v), 0, labels.length - 1)];
    if (isInt) return str(round(v));
    int dec = step >= 1 ? 0 : (step >= 0.1 ? 1 : (step >= 0.01 ? 2 : 3));
    return String.format(Locale.US, "%." + dec + "f", v);
  }
}

ArrayList<Param> params = new ArrayList<Param>();
Param pFormat, pOrient, pDpi, pGrid;
Param pSource, pMix, pGpxSm, pGrForm, pGrStart, pGrSteps, pGrDist;
Param pRivD, pRivW, pRivSteps, pRivBias, pRivStart;
Param pSeed, pScale, pOct, pWarp, pPlat, pPlatS, pFall;
Param pDrops, pErode, pDepos, pInert, pHard, pFreq;
Param pLayers, pMode, pFrame, pQuant, pSmooth, pMinA;
Param pLight, pShLen, pShSoft, pShStr, pEdge, pPal;

Param addP(Param p) { params.add(p); return p; }

void initParams() {
  String Fm = "Format", A = "Ausgangsform", T = "Terrain", Fl = "Fluss", E = "Erosion", Lg = "Lagen", R = "Darstellung";
  pFormat = addP(new Param(Fm, "Format",           2, 0, FORMAT_NAMES.length - 1, 1, true, LV_FORMAT).withLabels(FORMAT_NAMES));
  pOrient = addP(new Param(Fm, "Ausrichtung",      0, 0, 1, 1, true, LV_FORMAT).withLabels(new String[] { "Hoch", "Quer" }));
  pDpi    = addP(new Param(Fm, "Export dpi",       360, 72, 1200, 10, true, LV_EXPORT));
  pGrid   = addP(new Param(Fm, "Raster",           2, 0, GRID_OPTIONS.length - 1, 1, true, LV_FORMAT).withLabels(GRID_NAMES));

  pSource  = addP(new Param(A, "Quelle",           0, 0, 2, 1, true, LV_TERRAIN).withLabels(new String[] { "Noise", "GPX-Höhen", "Growth" }));
  pMix     = addP(new Param(A, "Noise-Anteil",     0.3, 0, 1, 0.05, false, LV_TERRAIN));
  pGpxSm   = addP(new Param(A, "GPX Glättung",     0.06, 0.01, 0.5, 0.01, false, LV_TERRAIN));
  pGrForm  = addP(new Param(A, "Growth Form",      0, 0, 1, 1, true, LV_TERRAIN).withLabels(new String[] { "Tafelberg", "Grat" }));
  pGrStart = addP(new Param(A, "Growth Start",     0, 0, 1, 1, true, LV_TERRAIN).withLabels(new String[] { "Kreis", "GPX-Pfad" }));
  pGrSteps = addP(new Param(A, "Growth Schritte",  250, 0, 3000, 10, true, LV_TERRAIN));
  pGrDist  = addP(new Param(A, "Growth Abstand mm",12, 2, 60, 0.5, false, LV_TERRAIN));

  pSeed   = addP(new Param(T,  "Seed",             1234, 0, 99999, 1, true, LV_TERRAIN));
  pScale  = addP(new Param(T,  "Noise-Skala",      3.0, 0.5, 12, 0.1, false, LV_TERRAIN));
  pOct    = addP(new Param(T,  "Oktaven",          6, 1, 10, 1, true, LV_TERRAIN));
  pWarp   = addP(new Param(T,  "Verwirbelung",     0.4, 0, 2, 0.05, false, LV_TERRAIN));
  pPlat   = addP(new Param(T,  "Plateau-Höhe",     0.72, 0.3, 1.0, 0.01, false, LV_TERRAIN));
  pPlatS  = addP(new Param(T,  "Plateau-Stärke",   0.8, 0, 1, 0.05, false, LV_TERRAIN));
  pFall   = addP(new Param(T,  "Randabfall",       0.0, 0, 1, 0.05, false, LV_TERRAIN));

  pRivD     = addP(new Param(Fl, "Fluss Tiefe",      0, 0, 0.8, 0.02, false, LV_TERRAIN));
  pRivW     = addP(new Param(Fl, "Fluss Breite mm",  6, 1, 40, 0.5, false, LV_TERRAIN));
  pRivSteps = addP(new Param(Fl, "Fluss Mäander",    120, 0, 1000, 10, true, LV_TERRAIN));
  pRivBias  = addP(new Param(Fl, "Fluss folgt Tal",  0.5, 0, 1, 0.05, false, LV_TERRAIN));
  pRivStart = addP(new Param(Fl, "Fluss Start",      0, 0, 1, 1, true, LV_TERRAIN).withLabels(new String[] { "Linie", "GPX-Pfad" }));

  pDrops  = addP(new Param(E,  "Tropfen (Tsd.)",   200, 0, 2000, 10, true, LV_EROSION));
  pErode  = addP(new Param(E,  "Erosionsrate",     0.3, 0.01, 1, 0.01, false, LV_EROSION));
  pDepos  = addP(new Param(E,  "Ablagerung",       0.3, 0.01, 1, 0.01, false, LV_EROSION));
  pInert  = addP(new Param(E,  "Trägheit",         0.05, 0, 0.95, 0.01, false, LV_EROSION));
  pHard   = addP(new Param(E,  "Schichthärte",     0.6, 0, 0.98, 0.02, false, LV_EROSION));
  pFreq   = addP(new Param(E,  "Schichtanzahl",    9, 1, 40, 1, false, LV_EROSION));

  pLayers = addP(new Param(Lg, "Lagen",            12, 2, 40, 1, true, LV_CONTOUR));
  pMode   = addP(new Param(Lg, "Modus",            0, 0, 1, 1, true, LV_CONTOUR).withLabels(new String[] { "Passepartout", "frei" }));
  pFrame  = addP(new Param(Lg, "Rand (mm)",        15, 2, 80, 1, false, LV_CONTOUR));
  pQuant  = addP(new Param(Lg, "Höhenstufen",      0, 0, 1, 1, true, LV_CONTOUR).withLabels(new String[] { "linear", "gleiche Fläche" }));
  pSmooth = addP(new Param(Lg, "Glättung",         2, 0, 4, 1, true, LV_CONTOUR));
  pMinA   = addP(new Param(Lg, "Kleinteile mm²",   4, 0, 200, 1, false, LV_CONTOUR));

  pLight  = addP(new Param(R,  "Lichtwinkel °",    135, 0, 355, 5, false, LV_RENDER));
  pShLen  = addP(new Param(R,  "Schattenlänge mm", 1.5, 0, 10, 0.1, false, LV_RENDER));
  pShSoft = addP(new Param(R,  "Schattenweich mm", 1.2, 0, 10, 0.1, false, LV_RENDER));
  pShStr  = addP(new Param(R,  "Schattenstärke",   0.45, 0, 1, 0.05, false, LV_RENDER));
  pEdge   = addP(new Param(R,  "Kantenlicht",      0.25, 0, 1, 0.05, false, LV_RENDER));
  pPal    = addP(new Param(R,  "Palette",          0, 0, PAL_NAMES.length - 1, 1, true, LV_RENDER).withLabels(PAL_NAMES));
}

// ---------------- Zustand ----------------
float sheetW, sheetH;       // Blattgröße in mm
int gw, gh;                 // Rastergröße
float[] base, h;            // Ausgangs- und erodiertes Höhenfeld
float capLevel = 1;         // normierte Plateau-Höhe (harte Deckschicht)
int dropsDone = 0;
boolean eroding = false, paused = false;

ArrayList<ArrayList<Loop>> layers = new ArrayList<ArrayList<Loop>>();
float[] levels = new float[0];
int loopCount = 0;
boolean contoursDirty = true, renderDirty = true, heightImgDirty = true;

PImage preview, heightImg;
int pw, ph, px0, py0;       // Vorschau-Rechteck
int view = 0;
boolean showHud = true, shiftDown = false;
int selIdx = 0;
long contourMs = 0, renderMs = 0;
String msg = "";
int msgUntil = 0;
int hudH = 700;
PFont hudFont;

// ---------------- Setup / Draw ----------------
void setup() {
  size(900, 900);
  surface.setTitle("ErosionsRelief");
  hudFont = createFont("Monospaced", 12);
  initParams();
  File def = new File(dataPath("track.gpx"));
  if (def.exists()) loadGpx(def.getAbsolutePath());
  applyFormat();
}

void applyFormat() {
  float[] f = FORMAT_MM[pFormat.i()];
  boolean landscape = pOrient.i() == 1;
  sheetW = landscape ? f[1] : f[0];
  sheetH = landscape ? f[0] : f[1];

  int gl = GRID_OPTIONS[pGrid.i()];
  if (sheetW >= sheetH) { gw = gl; gh = max(8, round(gl * sheetH / sheetW)); }
  else                  { gh = gl; gw = max(8, round(gl * sheetW / sheetH)); }

  float s = min((width - 40) / sheetW, (height - 40) / sheetH);
  pw = round(sheetW * s);
  ph = round(sheetH * s);
  px0 = (width - pw) / 2;
  py0 = (height - ph) / 2;

  preview = null;
  heightImg = null;
  setupErosionScale();
  regenerateTerrain();
}

int exportW() { return round(sheetW / 25.4 * pDpi.i()); }
int exportH() { return round(sheetH / 25.4 * pDpi.i()); }

void draw() {
  background(24);

  if (pendingGpx != null) {
    String p = pendingGpx;
    pendingGpx = null;
    loadGpx(p);
    if (gpxLoaded()) regenerateTerrain();
  }

  if (eroding && !paused) {
    int n = min(dropsPerFrame, targetDrops() - dropsDone);
    for (int i = 0; i < n; i++) droplet();
    dropsDone += n;
    heightImgDirty = true;
    if (dropsDone >= targetDrops()) {
      eroding = false;
      contoursDirty = true;
    } else if (view != 1 && frameCount % 30 == 0) {
      contoursDirty = true;   // Live-Aktualisierung während der Erosion
    }
  }

  if (view != 1 && contoursDirty) ensureContours();

  if (view == 0) {
    if (renderDirty || preview == null) {
      long t = millis();
      preview = renderPreview(pw, ph);
      renderMs = millis() - t;
      renderDirty = false;
    }
    image(preview, px0, py0);
  } else if (view == 1) {
    if (heightImgDirty || heightImg == null) updateHeightImg();
    image(heightImg, px0, py0, pw, ph);
    drawCurveOverlay();
  } else {
    drawContourView();
  }

  if (showHud) drawHud();
}

// ---------------- Farben ----------------
int palColor(int p, float t) {
  int[] st = PALS[constrain(p, 0, PALS.length - 1)];
  t = constrain(t, 0, 1);
  float f = t * (st.length - 1);
  int i = min(st.length - 2, (int) f);
  return lerpColor(st[i], st[i + 1], f - i);
}

int layerColor(int k, int L) {
  return palColor(pPal.i(), L <= 1 ? 0 : k / (float) (L - 1));
}

// ---------------- HUD ----------------
void drawHud() {
  textFont(hudFont);
  textAlign(LEFT, TOP);
  noStroke();
  fill(0, 175);
  rect(6, 6, 340, hudH, 6);
  int x = 14, y = 12, lh = 15;
  String lastGroup = "";
  String selGroup = params.get(selIdx).group;
  for (int i = 0; i < params.size(); i++) {
    Param p = params.get(i);
    boolean open = p.group.equals(selGroup);
    if (!p.group.equals(lastGroup)) {
      fill(255, 185, 90);
      int cnt = 0;
      for (Param q : params) if (q.group.equals(p.group)) cnt++;
      text((open ? "- " : "+ ") + p.group + (open ? "" : "  (" + cnt + ")"), x, y);
      y += lh;
      lastGroup = p.group;
    }
    if (!open) continue;
    boolean sel = (i == selIdx);
    String note = paramNote(p);
    if (note == null) fill(sel ? color(255, 230, 120) : color(215));
    else fill(sel ? color(170, 150, 90) : color(110));
    text((sel ? "> " : "  ") + String.format("%-18s", p.name) + p.show() + (note == null ? "" : "  (" + note + ")"), x, y);
    y += lh;
  }
  y += 6;
  fill(160, 210, 255);
  float mp = exportW() * (float) exportH() / 1e6;
  text("Blatt " + round(sheetW) + " x " + round(sheetH) + " mm   Raster " + gw + " x " + gh, x, y); y += lh;
  text("Export " + exportW() + " x " + exportH() + " px (" + String.format(Locale.US, "%.1f", mp) + " MP)", x, y); y += lh;
  text(gpxInfo(), x, y); y += lh;
  String ero = "Erosion: " + (dropsDone / 1000) + "k / " + (targetDrops() / 1000) + "k"
    + (eroding ? (paused ? "  (Pause)" : "  läuft") : "  fertig");
  text(ero, x, y); y += lh;
  text("Ansicht: " + VIEW_NAMES[view] + "   Lagen: " + layers.size() + "   Pfade: " + loopCount, x, y); y += lh;
  text("Kontur " + contourMs + " ms   Vorschau " + renderMs + " ms", x, y); y += lh + 4;
  fill(170);
  text("Auf/Ab wählen  Links/Rechts ändern (Shift x10)", x, y); y += lh;
  text("Tab nächste Gruppe  G GPX laden", x, y); y += lh;
  text("R Seed  Leer Pause  E Erosion neu", x, y); y += lh;
  text("V Ansicht  H HUD", x, y); y += lh;
  text("T TIFF  P PNG  S SVG  M Höhenkarte  X alles", x, y); y += lh;
  if (millis() < msgUntil) {
    fill(140, 255, 160);
    text(msg, x, y); y += lh;
  }
  hudH = y;
}

// null = Parameter wirkt; sonst kurzer Hinweis, warum er gerade nichts bewirkt
String paramNote(Param p) {
  boolean growth = pSource.i() == 2, gpxSrc = pSource.i() == 1, river = pRivD.v > 0;
  if (p == pMix && pSource.i() == 0) return "nur GPX/Growth";
  if (p == pGpxSm && !gpxSrc) return "nur Quelle GPX";
  if ((p == pGrForm || p == pGrStart || p == pGrSteps || p == pGrDist) && !growth) return "nur Quelle Growth";
  if (p == pGrStart && pGrStart.i() == 1 && !gpxLoaded()) return "keine GPX";
  if ((p == pRivW || p == pRivSteps || p == pRivBias || p == pRivStart) && !river) return "Tiefe = 0";
  if (p == pRivStart && pRivStart.i() == 1 && !gpxLoaded()) return "keine GPX";
  if (p == pFrame && pMode.i() != 0) return "nur Passepartout";
  return null;
}

void flash(String s) {
  msg = s;
  msgUntil = millis() + 6000;
  println(s);
}

// ---------------- Eingabe ----------------
void keyPressed() {
  if (key == CODED) {
    int n = params.size();
    if (keyCode == SHIFT) shiftDown = true;
    else if (keyCode == UP) selIdx = (selIdx - 1 + n) % n;
    else if (keyCode == DOWN) selIdx = (selIdx + 1) % n;
    else if (keyCode == LEFT) changeParam(-1);
    else if (keyCode == RIGHT) changeParam(1);
    return;
  }
  if (key == TAB) {
    String g0 = params.get(selIdx).group;
    int n = params.size(), i = selIdx;
    do { i = (i + 1) % n; } while (params.get(i).group.equals(g0) && i != selIdx);
    selIdx = i;
    return;
  }
  switch (Character.toLowerCase(key)) {
    case 'g': selectInput("GPX-Datei wählen", "gpxSelected"); break;
    case 'r': pSeed.v = floor(random(100000)); onChange(pSeed); break;
    case ' ': paused = !paused; break;
    case 'e': restartErosion(); break;
    case 'v': view = (view + 1) % 3; break;
    case 'h': showHud = !showHud; break;
    case 't': { String d = newDir(); exportTiff(d); writeParams(d); flash("TIFF: " + d); break; }
    case 'p': { String d = newDir(); exportPng(d); writeParams(d); flash("PNG: " + d); break; }
    case 's': { String d = newDir(); exportSvg(d); writeParams(d); flash("SVG: " + d); break; }
    case 'm': { String d = newDir(); exportHeight(d); writeParams(d); flash("Höhenkarte: " + d); break; }
    case 'x': exportAll(); break;
  }
}

void keyReleased() {
  if (key == CODED && keyCode == SHIFT) shiftDown = false;
}

void changeParam(int dir) {
  Param p = params.get(selIdx);
  float st = p.step * (shiftDown ? 10 : 1);
  float nv = constrain(p.v + dir * st, p.min, p.max);
  nv = round(nv / p.step) * p.step;
  if (p.isInt) nv = round(nv);
  if (nv != p.v) {
    p.v = nv;
    onChange(p);
  }
}

void onChange(Param p) {
  if (p.level == LV_EXPORT) return;
  // Growth-Strukturen sind feiner als Noise: zu viel Erosion füllt die Rinnen zu einem Plateau auf
  if (p == pSource && pSource.i() == 2 && pDrops.v > 80) {
    pDrops.v = 60;
    flash("Tropfen auf 60k gesetzt, sonst füllt die Erosion die Growth-Struktur auf");
  }
  if (p.level == LV_FORMAT) applyFormat();
  else if (p.level == LV_TERRAIN) regenerateTerrain();
  else if (p.level == LV_EROSION) restartErosion();
  else if (p.level == LV_CONTOUR) contoursDirty = true;
  renderDirty = true;
  heightImgDirty = true;
}
