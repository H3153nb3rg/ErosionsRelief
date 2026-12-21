// ---------------- Differential Growth ----------------
// Eine Kurve wächst: Nachbarknoten ziehen sich an (glätten), alle Knoten im Radius R stoßen
// sich ab, zu lange Kanten werden geteilt. Ergebnis: gefaltete, korallenartige Linien.
//   Quelle "Growth": geschlossene Kurve -> Tafelberg (Innenfläche hoch) oder Grat (Linie hoch)
//   Fluss:           offene Kurve mit festen Enden, mäandert talwärts und wird eingeschnitten
// Alle Koordinaten in Rasterzellen.

float[] growthX, growthY, riverX, riverY;   // für die Anzeige
float[] riverMask;                          // 0..1, Tropfen im Fluss werden abtransportiert

// Kräfte (Verschiebung pro Schritt, bezogen auf den Abstoßungsradius R)
float GR_SMOOTH       = 0.1;    // Zug zur Mitte der Nachbarn (Growth): glättet, bremst Wachstum
float GR_RIVER_SMOOTH = 0.2;    // dasselbe für den Fluss: weichere, längere Bögen
float GR_RIVER_R      = 6;      // Abstoßungsradius des Flusses in Flussbreiten
float GR_REPEL        = 0.03;   // Abstoßung
float GR_JITTER       = 0.008;  // Zufall, bricht Symmetrie
float GR_EDGE         = 0.4;    // max. Kantenlänge / R
float GR_BIAS         = 0.03;   // Zug talwärts (Fluss) bei "folgt Tal" = 1
float GR_INSERT       = 0.0015; // Wahrscheinlichkeit pro Kante und Schritt für zusätzliches Teilen
float GR_MAXMOVE      = 0.05;   // max. Verschiebung pro Schritt / R
boolean growthClosed = true;

float cellMM() { return max(sheetW, sheetH) / (max(gw, gh) - 1); }
float mmToCells(float mm) { return mm / cellMM(); }

float[][] runGrowth(float[] sx, float[] sy, boolean closed, float R, int steps, int maxNodes,
                    float smooth, float[] bias, float biasStr) {
  float maxEdge = R * GR_EDGE;
  float[][] init = resampleCurve(sx, sy, closed, maxEdge * 0.8);
  float[] x = init[0], y = init[1];
  int n = x.length;
  float bx0 = 1, by0 = 1, bx1 = gw - 2, by1 = gh - 2;
  int cols = (int) (gw / R) + 2, rows = (int) (gh / R) + 2;
  int[] head = new int[cols * rows];
  float R2 = R * R, maxMove = GR_MAXMOVE * R;
  float[] grad = new float[2];

  for (int it = 0; it < steps && n < maxNodes; it++) {
    int[] nxt = new int[n];
    Arrays.fill(head, -1);
    for (int i = 0; i < n; i++) {
      int c = (int) (y[i] / R) * cols + (int) (x[i] / R);
      nxt[i] = head[c];
      head[c] = i;
    }
    float[] fx = new float[n], fy = new float[n];
    for (int i = 0; i < n; i++) {
      if (!closed && (i == 0 || i == n - 1)) continue;   // Enden fest
      int ip = closed ? (i - 1 + n) % n : i - 1;
      int in = closed ? (i + 1) % n : i + 1;
      float ax = ((x[ip] + x[in]) * 0.5 - x[i]) * smooth;
      float ay = ((y[ip] + y[in]) * 0.5 - y[i]) * smooth;

      float rx = 0, ry = 0;
      int cx = (int) (x[i] / R), cy = (int) (y[i] / R);
      for (int gy = max(0, cy - 1); gy <= min(rows - 1, cy + 1); gy++) {
        for (int gx = max(0, cx - 1); gx <= min(cols - 1, cx + 1); gx++) {
          for (int j = head[gy * cols + gx]; j != -1; j = nxt[j]) {
            if (j == i) continue;
            float dx = x[i] - x[j], dy = y[i] - y[j];
            float d2 = dx * dx + dy * dy;
            if (d2 < R2 && d2 > 0.000001) {
              float d = sqrt(d2), s = (R - d) / R;
              rx += dx / d * s;
              ry += dy / d * s;
            }
          }
        }
      }
      float mx = ax + rx * GR_REPEL * R + random(-1, 1) * GR_JITTER * R;
      float my = ay + ry * GR_REPEL * R + random(-1, 1) * GR_JITTER * R;

      if (bias != null && biasStr > 0) {                // talwärts ziehen
        sampleGrad(bias, x[i], y[i], grad);
        float gl = sqrt(grad[0] * grad[0] + grad[1] * grad[1]);
        if (gl > 0.0000001) {
          mx -= biasStr * GR_BIAS * R * grad[0] / gl;
          my -= biasStr * GR_BIAS * R * grad[1] / gl;
        }
      }
      float ml = sqrt(mx * mx + my * my);
      if (ml > maxMove) { mx *= maxMove / ml; my *= maxMove / ml; }
      fx[i] = mx; fy[i] = my;
    }
    for (int i = 0; i < n; i++) {
      x[i] = constrain(x[i] + fx[i], bx0, bx1);
      y[i] = constrain(y[i] + fy[i], by0, by1);
    }

    // zu lange Kanten teilen
    FloatList nx = new FloatList(), ny = new FloatList();
    int last = closed ? n : n - 1;
    for (int i = 0; i < n; i++) {
      nx.append(x[i]); ny.append(y[i]);
      if (i >= last) break;
      int j = (i + 1) % n;
      float dx = x[j] - x[i], dy = y[j] - y[i];
      boolean split = dx * dx + dy * dy > maxEdge * maxEdge || random(1) < GR_INSERT;
      if (split && nx.size() + (n - i) < maxNodes) {
        nx.append((x[i] + x[j]) * 0.5);
        ny.append((y[i] + y[j]) * 0.5);
      }
    }
    x = nx.array(); y = ny.array();
    n = x.length;
  }
  return new float[][] { x, y };
}

// fein abtasten und mit Chaikin abrunden, damit Kanten im Druck nicht eckig wirken
float[][] refineCurve(float[][] g, boolean closed) {
  float[][] r = resampleCurve(g[0], g[1], closed, 1.0);
  float[] x = r[0], y = r[1];
  for (int k = 0; k < 2; k++) {
    int n = x.length;
    int m = closed ? n * 2 : (n - 1) * 2 + 2;
    float[] nx = new float[m], ny = new float[m];
    int o = 0;
    if (!closed) { nx[o] = x[0]; ny[o] = y[0]; o++; }
    int segs = closed ? n : n - 1;
    for (int i = 0; i < segs; i++) {
      int j = (i + 1) % n;
      nx[o] = 0.75 * x[i] + 0.25 * x[j]; ny[o] = 0.75 * y[i] + 0.25 * y[j]; o++;
      nx[o] = 0.25 * x[i] + 0.75 * x[j]; ny[o] = 0.25 * y[i] + 0.75 * y[j]; o++;
    }
    if (!closed) { nx[o] = x[n - 1]; ny[o] = y[n - 1]; o++; }
    x = nx; y = ny;
  }
  return new float[][] { x, y };
}

void sampleGrad(float[] f, float px, float py, float[] out) {
  int x = constrain((int) px, 0, gw - 2), y = constrain((int) py, 0, gh - 2);
  float u = constrain(px - x, 0, 1), v = constrain(py - y, 0, 1);
  int i = y * gw + x;
  float nw = f[i], ne = f[i + 1], sw = f[i + gw], se = f[i + gw + 1];
  out[0] = (ne - nw) * (1 - v) + (se - sw) * v;
  out[1] = (sw - nw) * (1 - u) + (se - ne) * u;
}

// Polylinie gleichmäßig neu abtasten; offene Kurven behalten ihre Endpunkte
float[][] resampleCurve(float[] x, float[] y, boolean closed, float spacing) {
  int n = x.length;
  int segs = closed ? n : n - 1;
  float total = 0;
  for (int i = 0; i < segs; i++) { int j = (i + 1) % n; total += dist(x[i], y[i], x[j], y[j]); }
  int m = max(closed ? 3 : 2, round(total / spacing) + (closed ? 0 : 1));
  float step = total / (closed ? m : m - 1);
  float[] rx = new float[m], ry = new float[m];
  int seg = 0;
  float acc = 0;
  for (int k = 0; k < m; k++) {
    float target = k * step;
    while (seg < segs - 1 && acc + dist(x[seg], y[seg], x[(seg + 1) % n], y[(seg + 1) % n]) < target) {
      acc += dist(x[seg], y[seg], x[(seg + 1) % n], y[(seg + 1) % n]);
      seg++;
    }
    int j = (seg + 1) % n;
    float L = max(0.0000001, dist(x[seg], y[seg], x[j], y[j]));
    float t = constrain((target - acc) / L, 0, 1);
    rx[k] = lerp(x[seg], x[j], t);
    ry[k] = lerp(y[seg], y[j], t);
  }
  return new float[][] { rx, ry };
}

float[][] startCircle() {
  float cx = (gw - 1) * 0.5, cy = (gh - 1) * 0.5, r = 0.15 * min(gw, gh);
  int n = 64;
  float[] x = new float[n], y = new float[n];
  for (int i = 0; i < n; i++) {
    float a = TWO_PI * i / n;
    x[i] = cx + cos(a) * r;
    y[i] = cy + sin(a) * r;
  }
  return new float[][] { x, y };
}

// Linie quer über die lange Seite, leicht gewellt
float[][] startLine() {
  int n = 32;
  float[] x = new float[n], y = new float[n];
  boolean horiz = gw >= gh;
  float shortSide = horiz ? gh : gw;
  float ph = random(TWO_PI);
  for (int i = 0; i < n; i++) {
    float t = i / (n - 1.0);
    float off = sin(t * TWO_PI * 1.5 + ph) * 0.08 * shortSide;
    if (horiz) { x[i] = 1 + t * (gw - 3); y[i] = (gh - 1) * 0.5 + off; }
    else       { y[i] = 1 + t * (gh - 3); x[i] = (gw - 1) * 0.5 + off; }
  }
  return new float[][] { x, y };
}

// Abstand jeder Rasterzelle zur Kurve (bis cutoff)
float[] curveDistance(float[] x, float[] y, boolean closed, float cutoff) {
  float[] d = new float[gw * gh];
  Arrays.fill(d, cutoff);
  int n = x.length;
  int segs = closed ? n : n - 1;
  for (int s = 0; s < segs; s++) {
    int t = (s + 1) % n;
    float ax = x[s], ay = y[s], bx = x[t], by = y[t];
    float vx = bx - ax, vy = by - ay;
    float vv = max(0.0000001, vx * vx + vy * vy);
    int i0 = max(0, floor(min(ax, bx) - cutoff)), i1 = min(gw - 1, ceil(max(ax, bx) + cutoff));
    int j0 = max(0, floor(min(ay, by) - cutoff)), j1 = min(gh - 1, ceil(max(ay, by) + cutoff));
    for (int j = j0; j <= j1; j++) {
      for (int i = i0; i <= i1; i++) {
        float u = constrain(((i - ax) * vx + (j - ay) * vy) / vv, 0, 1);
        float dx = i - (ax + u * vx), dy = j - (ay + u * vy);
        float dd = sqrt(dx * dx + dy * dy);
        int k = j * gw + i;
        if (dd < d[k]) d[k] = dd;
      }
    }
  }
  return d;
}

// Innenfläche einer geschlossenen Kurve (Scanline, gerade/ungerade)
boolean[] curveInside(float[] x, float[] y) {
  boolean[] in = new boolean[gw * gh];
  int n = x.length;
  FloatList xs = new FloatList();
  for (int j = 0; j < gh; j++) {
    xs.clear();
    for (int i = 0; i < n; i++) {
      int k = (i + 1) % n;
      float y0 = y[i], y1 = y[k];
      if ((y0 <= j && y1 > j) || (y1 <= j && y0 > j)) {
        xs.append(x[i] + (j - y0) / (y1 - y0) * (x[k] - x[i]));
      }
    }
    xs.sort();
    for (int q = 0; q + 1 < xs.size(); q += 2) {
      int a = max(0, ceil(xs.get(q))), b = min(gw - 1, floor(xs.get(q + 1)));
      for (int i = a; i <= b; i++) in[j * gw + i] = true;
    }
  }
  return in;
}

// Quelle "Growth": Tafelberg (Innenfläche hoch, weiche Kante) oder Grat (Linie hoch)
float[] growthField() {
  float R = max(2, mmToCells(pGrDist.v));
  boolean fromGpx = pGrStart.i() == 1 && gpxGX != null;
  float[][] st = fromGpx ? new float[][] { gpxGX, gpxGY } : startCircle();
  boolean tafel = pGrForm.i() == 0;
  boolean closed = tafel || !fromGpx;
  float[][] g = runGrowth(st[0], st[1], closed, R, pGrSteps.i(), 15000, GR_SMOOTH, null, 0);
  g = refineCurve(g, closed);
  growthX = g[0]; growthY = g[1]; growthClosed = closed;

  // Tafelberg: weiche Kante über halben Faltenabstand; Grat: schmaler Rücken mit tiefer Rinne dazwischen
  float W = tafel ? R * 0.5 : R * 0.22;
  float[] d = curveDistance(g[0], g[1], closed, 3 * W);
  float[] f = new float[gw * gh];
  if (tafel) {
    boolean[] in = curveInside(g[0], g[1]);
    for (int i = 0; i < f.length; i++) f[i] = smooth01(-W, W, in[i] ? d[i] : -d[i]);
  } else {
    for (int i = 0; i < f.length; i++) f[i] = exp(-sq(d[i] / W));
  }
  return f;
}

// Fluss: offene Wachstumskurve mäandert talwärts und wird ins Feld eingeschnitten
void carveRiver(float[] f) {
  float W = max(1, mmToCells(pRivW.v));
  float R = W * GR_RIVER_R;
  boolean fromGpx = pRivStart.i() == 1 && gpxGX != null;
  float[][] st = fromGpx ? new float[][] { gpxGX, gpxGY } : startLine();
  float[][] g = runGrowth(st[0], st[1], false, R, pRivSteps.i(), 6000, GR_RIVER_SMOOTH, f, pRivBias.v);
  g = refineCurve(g, false);
  riverX = g[0]; riverY = g[1];
  float[] d = curveDistance(g[0], g[1], false, 3 * W);
  float depth = pRivD.v;
  riverMask = new float[f.length];
  for (int i = 0; i < f.length; i++) {
    float m = exp(-sq(d[i] / W));
    riverMask[i] = m;
    f[i] = max(0, f[i] - depth * m);
  }
}

// Kurven über der Höhenkarte anzeigen: GPX orange, Growth türkis, Fluss blau
void drawCurveOverlay() {
  noFill();
  strokeWeight(1.5);
  if (gpxGX != null) { stroke(255, 150, 40); drawGridCurve(gpxGX, gpxGY, false); }
  if (growthX != null) { stroke(60, 230, 210); drawGridCurve(growthX, growthY, growthClosed); }
  if (riverX != null) { stroke(70, 140, 255); drawGridCurve(riverX, riverY, false); }
}

void drawGridCurve(float[] x, float[] y, boolean closed) {
  float sx = pw / (gw - 1.0), sy = ph / (gh - 1.0);
  beginShape();
  for (int i = 0; i < x.length; i++) vertex(px0 + x[i] * sx, py0 + y[i] * sy);
  if (closed) endShape(CLOSE); else endShape();
}
