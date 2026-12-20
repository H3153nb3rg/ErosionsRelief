// ---------------- Höhenlinien und Lagen ----------------
// Jede Lage ist eine Liste geschlossener Pfade in mm. Tiefe gerade = Fläche, ungerade = Loch.
// Wicklung normiert: Flächen im Uhrzeigersinn, Löcher gegen den Uhrzeigersinn (y nach unten).

class Loop {
  float[] x, y;
  float area;            // > 0 = im Uhrzeigersinn
  int depth;
  float bx0, by0, bx1, by1;
  float tx, ty;          // Testpunkt für die Verschachtelung

  Loop(float[] x, float[] y) { this.x = x; this.y = y; update(); }

  void update() {
    int n = x.length;
    float a = 0, best = -1;
    bx0 = by0 = Float.MAX_VALUE;
    bx1 = by1 = -Float.MAX_VALUE;
    for (int i = 0; i < n; i++) {
      int j = (i + 1) % n;
      a += x[i] * y[j] - x[j] * y[i];
      bx0 = min(bx0, x[i]); bx1 = max(bx1, x[i]);
      by0 = min(by0, y[i]); by1 = max(by1, y[i]);
      float ed = min(min(x[i], sheetW - x[i]), min(y[i], sheetH - y[i]));
      if (ed > best) { best = ed; tx = x[i]; ty = y[i]; }
    }
    area = a * 0.5;
  }

  void reverse() {
    int n = x.length;
    for (int i = 0; i < n / 2; i++) {
      float t = x[i]; x[i] = x[n - 1 - i]; x[n - 1 - i] = t;
      t = y[i]; y[i] = y[n - 1 - i]; y[n - 1 - i] = t;
    }
    area = -area;
  }

  boolean contains(float px, float py) {
    if (px < bx0 || px > bx1 || py < by0 || py > by1) return false;
    boolean in = false;
    int n = x.length;
    for (int i = 0, j = n - 1; i < n; j = i++) {
      if (((y[i] > py) != (y[j] > py)) &&
          (px < (x[j] - x[i]) * (py - y[i]) / (y[j] - y[i]) + x[i])) in = !in;
    }
    return in;
  }
}

Loop rectLoop() {
  return new Loop(new float[] { 0, sheetW, sheetW, 0 },
                  new float[] { 0, 0, sheetH, sheetH });
}

void ensureContours() {
  if (contoursDirty || layers.isEmpty()) {
    buildContours();
    contoursDirty = false;
    renderDirty = true;
  }
}

void buildContours() {
  long t0 = millis();
  int L = pLayers.i();
  boolean frameMode = pMode.i() == 0;
  float fr = frameMode ? pFrame.v : 0;
  mGX0 = fr; mGY0 = fr;
  mGW = sheetW - 2 * fr;
  mGH = sheetH - 2 * fr;
  mDX = mGW / (gw - 1);
  mDY = mGH / (gh - 1);
  MW = gw + 2; MH = gh + 2;
  padVal = frameMode ? 1000000.0 : -1000000.0;   // Passepartout: Rand "hoch", Löcher schließen sich innen
  ensureMarchBuffers();

  float mn = Float.MAX_VALUE, mx = -Float.MAX_VALUE;
  for (float v : h) { mn = min(mn, v); mx = max(mx, v); }
  levels = new float[L];
  float[] sorted = null;
  if (pQuant.i() == 1) { sorted = h.clone(); Arrays.sort(sorted); }
  for (int k = 0; k < L; k++) {
    float q = (k + 1) / (float) (L + 1);
    levels[k] = sorted != null ? sorted[min(sorted.length - 1, (int) (q * sorted.length))] : mn + (mx - mn) * q;
  }

  ArrayList<ArrayList<Loop>> out = new ArrayList<ArrayList<Loop>>();
  ArrayList<Loop> baseLayer = new ArrayList<Loop>();
  baseLayer.add(rectLoop());
  finalizeLayer(baseLayer);
  out.add(baseLayer);

  loopCount = 0;
  for (int k = 0; k < L; k++) {
    ArrayList<Loop> raw = marching(levels[k]);
    ArrayList<Loop> loops = new ArrayList<Loop>();
    for (Loop l : raw) {
      Loop s = smoothLoop(l, pSmooth.i());
      if (s != null && abs(s.area) >= pMinA.v) loops.add(s);
    }
    if (frameMode) loops.add(rectLoop());
    finalizeLayer(loops);
    out.add(loops);
    loopCount += loops.size();
  }
  layers = out;
  contourMs = millis() - t0;
}

void finalizeLayer(ArrayList<Loop> loops) {
  for (Loop a : loops) {
    int d = 0;
    float aa = abs(a.area);
    for (Loop b : loops) {
      if (b == a || abs(b.area) <= aa) continue;
      if (b.contains(a.tx, a.ty)) d++;
    }
    a.depth = d;
  }
  for (Loop a : loops) {
    boolean wantPos = (a.depth % 2 == 0);
    if ((a.area > 0) != wantPos) a.reverse();
  }
  Collections.sort(loops, new Comparator<Loop>() {
    public int compare(Loop p, Loop q) { return p.depth - q.depth; }
  });
}

Loop smoothLoop(Loop l, int it) {
  float[] x = l.x, y = l.y;
  for (int k = 0; k < it; k++) {          // Chaikin
    int n = x.length;
    float[] nx = new float[n * 2], ny = new float[n * 2];
    for (int i = 0; i < n; i++) {
      int j = (i + 1) % n;
      nx[2 * i]     = 0.75 * x[i] + 0.25 * x[j];
      ny[2 * i]     = 0.75 * y[i] + 0.25 * y[j];
      nx[2 * i + 1] = 0.25 * x[i] + 0.75 * x[j];
      ny[2 * i + 1] = 0.25 * y[i] + 0.75 * y[j];
    }
    x = nx; y = ny;
  }
  FloatList ox = new FloatList(), oy = new FloatList();
  float lx = x[0], ly = y[0];
  ox.append(lx); oy.append(ly);
  float d2 = MIN_POINT_DIST_MM * MIN_POINT_DIST_MM;
  for (int i = 1; i < x.length; i++) {
    float dx = x[i] - lx, dy = y[i] - ly;
    if (dx * dx + dy * dy >= d2) {
      ox.append(x[i]); oy.append(y[i]);
      lx = x[i]; ly = y[i];
    }
  }
  if (ox.size() < 3) return null;
  return new Loop(ox.array(), oy.array());
}

// ---- Marching Squares mit Kanten-IDs (exakte Verkettung, keine Toleranzen) ----
int MW, MH;
float padVal, mT, mGX0, mGY0, mGW, mGH, mDX, mDY;
int[] nbA, nbB, touched;
float[] ex, ey;
boolean[] vis;
int nTouched;

void ensureMarchBuffers() {
  int nE = 2 * MW * MH;
  if (nbA == null || nbA.length != nE) {
    nbA = new int[nE]; nbB = new int[nE];
    Arrays.fill(nbA, -1); Arrays.fill(nbB, -1);
    ex = new float[nE]; ey = new float[nE];
    vis = new boolean[nE];
    touched = new int[nE];
  }
}

float P(int a, int b) {
  if (a <= 0 || b <= 0 || a >= MW - 1 || b >= MH - 1) return padVal;
  return h[(b - 1) * gw + (a - 1)];
}

void computeEdgePoint(int e) {
  int idx = e >> 1;
  boolean vert = (e & 1) == 1;
  int a = idx % MW, b = idx / MW;
  float va = P(a, b);
  float vb = vert ? P(a, b + 1) : P(a + 1, b);
  float f = (vb == va) ? 0.5 : (mT - va) / (vb - va);
  f = constrain(f, 0, 1);
  float gi = (a - 1) + (vert ? 0 : f);
  float gj = (b - 1) + (vert ? f : 0);
  ex[e] = constrain(mGX0 + gi * mDX, mGX0, mGX0 + mGW);
  ey[e] = constrain(mGY0 + gj * mDY, mGY0, mGY0 + mGH);
}

void touchEdge(int e) {
  if (nbA[e] == -1) {
    computeEdgePoint(e);
    vis[e] = false;
    touched[nTouched++] = e;
  }
}

void seg(int e1, int e2) {
  touchEdge(e1);
  touchEdge(e2);
  if (nbA[e1] == -1) nbA[e1] = e2; else nbB[e1] = e2;
  if (nbA[e2] == -1) nbA[e2] = e1; else nbB[e2] = e1;
}

ArrayList<Loop> marching(float t) {
  mT = t;
  nTouched = 0;
  for (int b = 0; b < MH - 1; b++) {
    for (int a = 0; a < MW - 1; a++) {
      float vtl = P(a, b), vtr = P(a + 1, b), vbr = P(a + 1, b + 1), vbl = P(a, b + 1);
      int c = (vtl > t ? 8 : 0) | (vtr > t ? 4 : 0) | (vbr > t ? 2 : 0) | (vbl > t ? 1 : 0);
      if (c == 0 || c == 15) continue;
      int eT = (b * MW + a) << 1;
      int eB = ((b + 1) * MW + a) << 1;
      int eL = ((b * MW + a) << 1) | 1;
      int eR = ((b * MW + a + 1) << 1) | 1;
      switch (c) {
        case 1: case 14: seg(eL, eB); break;
        case 2: case 13: seg(eB, eR); break;
        case 3: case 12: seg(eL, eR); break;
        case 4: case 11: seg(eT, eR); break;
        case 6: case 9:  seg(eT, eB); break;
        case 7: case 8:  seg(eT, eL); break;
        case 5: {
          float ctr = (vtl + vtr + vbr + vbl) * 0.25;
          if (ctr > t) { seg(eT, eL); seg(eB, eR); } else { seg(eT, eR); seg(eL, eB); }
          break;
        }
        case 10: {
          float ctr = (vtl + vtr + vbr + vbl) * 0.25;
          if (ctr > t) { seg(eT, eR); seg(eL, eB); } else { seg(eT, eL); seg(eB, eR); }
          break;
        }
      }
    }
  }

  ArrayList<Loop> res = new ArrayList<Loop>();
  for (int ti = 0; ti < nTouched; ti++) {
    int e = touched[ti];
    if (vis[e]) continue;
    FloatList xs = new FloatList(), ys = new FloatList();
    int prev = -1, cur = e;
    boolean ok = true;
    while (true) {
      vis[cur] = true;
      xs.append(ex[cur]); ys.append(ey[cur]);
      int nx = (nbA[cur] != prev) ? nbA[cur] : nbB[cur];
      if (nx == -1) { ok = false; break; }
      prev = cur;
      cur = nx;
      if (cur == e) break;
      if (vis[cur]) { ok = false; break; }
    }
    if (ok && xs.size() >= 3) res.add(new Loop(xs.array(), ys.array()));
  }
  for (int ti = 0; ti < nTouched; ti++) {
    nbA[touched[ti]] = -1;
    nbB[touched[ti]] = -1;
  }
  return res;
}

void drawContourView() {
  float s = pw / sheetW;
  noStroke();
  fill(12);
  rect(px0, py0, pw, ph);
  noFill();
  strokeWeight(1);
  int L = layers.size();
  for (int k = 0; k < L; k++) {
    stroke(layerColor(k, L));
    for (Loop l : layers.get(k)) {
      beginShape();
      for (int i = 0; i < l.x.length; i++) vertex(px0 + l.x[i] * s, py0 + l.y[i] * s);
      endShape(CLOSE);
    }
  }
}
