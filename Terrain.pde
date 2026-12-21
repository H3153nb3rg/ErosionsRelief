// ---------------- Höhenfeld ----------------

float smooth01(float e0, float e1, float x) {
  float t = constrain((x - e0) / (e1 - e0), 0, 1);
  return t * t * (3 - 2 * t);
}

void regenerateTerrain() {
  noiseSeed(pSeed.i());
  randomSeed(pSeed.i());
  noiseDetail(pOct.i(), 0.5);
  growthX = growthY = riverX = riverY = null;
  riverMask = null;
  projectGpx();

  // 1) Ausgangsform: Noise, GPX-Höhenprofil oder Differential Growth, mit Noise gemischt
  float[] nf = noiseField();
  float[] f = nf;
  int src = pSource.i();
  if (src == 1) {
    if (gpxGX != null) f = mixFields(gpxField(), nf, pMix.v);
    else flash("Keine GPX geladen (G), Quelle Noise wird verwendet");
  } else if (src == 2) {
    f = mixFields(growthField(), nf, pMix.v);
  }
  normalize(f);

  // 2) Randabfall und Tafelberge
  float pl = pPlat.v, ps = pPlatS.v, fall = pFall.v;
  for (int j = 0; j < gh; j++) {
    for (int i = 0; i < gw; i++) {
      int k = j * gw + i;
      float v = f[k];
      if (fall > 0) {
        float u = i / (gw - 1.0), w = j / (gh - 1.0);
        float d = min(min(u, 1 - u), min(w, 1 - w)) * 2;
        v *= smooth01(0, fall, d);
      }
      if (v > pl) v = pl + (v - pl) * (1 - ps);
      f[k] = v;
    }
  }

  // 3) optional: mäandernder Fluss
  if (pRivD.v > 0) carveRiver(f);

  float mx2 = 0;
  for (float v : f) mx2 = max(mx2, v);
  if (mx2 > 0) {
    for (int k = 0; k < f.length; k++) f[k] /= mx2;
    capLevel = min(1, pl / mx2);
  }
  base = f;
  restartErosion();
}

float[] noiseField() {
  float[] f = new float[gw * gh];
  float sc = pScale.v, warp = pWarp.v;
  float gl = max(gw, gh);              // Noise-Koordinaten über die lange Seite: Form unabhängig vom Raster
  for (int j = 0; j < gh; j++) {
    for (int i = 0; i < gw; i++) {
      float x = i / gl * sc;
      float y = j / gl * sc;
      float wx = (noise(x * 0.5 + 31.7, y * 0.5 + 11.3) - 0.5) * 2 * warp;
      float wy = (noise(x * 0.5 + 73.1, y * 0.5 + 57.9) - 0.5) * 2 * warp;
      f[j * gw + i] = noise(x + wx, y + wy);
    }
  }
  normalize(f);
  return f;
}

void normalize(float[] f) {
  float mn = Float.MAX_VALUE, mx = -Float.MAX_VALUE;
  for (float v : f) { mn = min(mn, v); mx = max(mx, v); }
  float r = max(0.000001, mx - mn);
  for (int i = 0; i < f.length; i++) f[i] = (f[i] - mn) / r;
}

float[] mixFields(float[] a, float[] b, float m) {
  normalize(a);
  float[] o = new float[a.length];
  for (int i = 0; i < a.length; i++) o[i] = a[i] * (1 - m) + b[i] * m;
  return o;
}

// Höhenkarte mit Schummerung für die Ansicht "Höhenkarte"
void updateHeightImg() {
  if (heightImg == null || heightImg.width != gw || heightImg.height != gh) heightImg = createImage(gw, gh, RGB);
  float mn = Float.MAX_VALUE, mx = -Float.MAX_VALUE;
  for (float v : h) { mn = min(mn, v); mx = max(mx, v); }
  float range = max(0.000001, mx - mn);
  float la = radians(pLight.v);
  float lx = cos(la) * 0.7, ly = -sin(la) * 0.7, lz = 0.7;
  float zs = max(gw, gh) * 0.8;
  heightImg.loadPixels();
  for (int j = 0; j < gh; j++) {
    int j0 = max(j - 1, 0), j1 = min(j + 1, gh - 1);
    for (int i = 0; i < gw; i++) {
      int i0 = max(i - 1, 0), i1 = min(i + 1, gw - 1);
      float dzdx = (h[j * gw + i1] - h[j * gw + i0]) / (i1 - i0) * zs;
      float dzdy = (h[j1 * gw + i] - h[j0 * gw + i]) / (j1 - j0) * zs;
      float len = sqrt(dzdx * dzdx + dzdy * dzdy + 1);
      float d = (-dzdx * lx - dzdy * ly + lz) / len;
      float shade = 0.35 + 0.75 * max(0, d);
      int c = palColor(pPal.i(), (h[j * gw + i] - mn) / range);
      int r = constrain(round(((c >> 16) & 0xFF) * shade), 0, 255);
      int g2 = constrain(round(((c >> 8) & 0xFF) * shade), 0, 255);
      int b = constrain(round((c & 0xFF) * shade), 0, 255);
      heightImg.pixels[j * gw + i] = 0xFF000000 | (r << 16) | (g2 << 8) | b;
    }
  }
  heightImg.updatePixels();
  heightImgDirty = false;
}
