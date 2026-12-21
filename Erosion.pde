// ---------------- Hydraulische Erosion (Tropfensimulation) ----------------
// Alle Größen sind auf ein Raster von 256 Punkten (lange Seite) abgestimmt und werden
// mit resScale umgerechnet, damit ein feineres Raster ein ähnliches Bild ergibt.

float resScale = 1;
int maxSteps = 64;
float evapStep = 0.015;
int dropsPerFrame = DROPS_PER_FRAME;
int[] bdx, bdy;
float[] bw;
float[] hg = new float[3];

void setupErosionScale() {
  resScale = max(gw, gh) / 256.0;
  maxSteps = round(64 * resScale);
  evapStep = 1 - pow(1 - 0.015, 1 / resScale);
  initBrush(max(2, round(BRUSH_RADIUS * resScale)));
  dropsPerFrame = max(100, round(DROPS_PER_FRAME / (resScale * resScale * resScale)));
}

// Tropfen-Parameter gilt pro 256²-Zellen, damit die Dichte bei jedem Raster gleich bleibt
int targetDrops() {
  return round(pDrops.i() * 1000.0 * (gw * (float) gh) / (256.0 * 256.0));
}

void restartErosion() {
  h = base.clone();
  dropsDone = 0;
  eroding = targetDrops() > 0;
  contoursDirty = true;
  renderDirty = true;
  heightImgDirty = true;
}

void initBrush(int r) {
  IntList xs = new IntList(), ys = new IntList();
  FloatList ws = new FloatList();
  float sum = 0;
  for (int dy = -r; dy <= r; dy++) {
    for (int dx = -r; dx <= r; dx++) {
      float d = sqrt(dx * dx + dy * dy);
      if (d < r) {
        xs.append(dx); ys.append(dy); ws.append(r - d);
        sum += r - d;
      }
    }
  }
  bdx = xs.array(); bdy = ys.array(); bw = ws.array();
  for (int i = 0; i < bw.length; i++) bw[i] /= sum;
}

void heightGrad(float px, float py) {
  int x = (int) px, y = (int) py;
  float u = px - x, v = py - y;
  int i = y * gw + x;
  float nw = h[i], ne = h[i + 1], sw = h[i + gw], se = h[i + gw + 1];
  hg[0] = (ne - nw) * (1 - v) + (se - sw) * v;
  hg[1] = (sw - nw) * (1 - u) + (se - ne) * u;
  hg[2] = nw * (1 - u) * (1 - v) + ne * u * (1 - v) + sw * (1 - u) * v + se * u * v;
}

// Erodierbarkeit: schmale harte Bänder + harte Deckschicht auf Plateauhöhe
float erodibility(float z) {
  float b = 0.5 + 0.5 * sin(z * pFreq.v * TWO_PI);
  b = b * b; b = b * b;
  float f = 1 - pHard.v * b;
  float cap = smooth01(capLevel - 0.03, capLevel, z) * pPlatS.v;
  f *= 1 - 0.85 * cap;
  return max(0.02, f);
}

void droplet() {
  final float inertia = pInert.v, capF = 4, minCap = 0.01;
  final float depR = pDepos.v, eroR = pErode.v, grav = 4;

  float px = random(gw - 1), py = random(gh - 1);
  float dx = 0, dy = 0, speed = 1, water = 1, sed = 0;

  for (int s = 0; s < maxSteps; s++) {
    int nx = (int) px, ny = (int) py;
    float ox = px - nx, oy = py - ny;
    heightGrad(px, py);
    float gx = hg[0], gy = hg[1], hOld = hg[2];

    dx = dx * inertia - gx * (1 - inertia);
    dy = dy * inertia - gy * (1 - inertia);
    float len = sqrt(dx * dx + dy * dy);
    if (len < 0.0000001) {
      float a = random(TWO_PI);
      dx = cos(a); dy = sin(a);
    } else {
      dx /= len; dy /= len;
    }
    px += dx; py += dy;
    if (px < 0 || px >= gw - 1 || py < 0 || py >= gh - 1) break;
    if (riverMask != null && riverMask[(int) (py + 0.5) * gw + (int) (px + 0.5)] > 0.6) break;   // vom Fluss abtransportiert

    heightGrad(px, py);
    float dh = hg[2] - hOld;
    float dhs = dh * resScale;                 // Gefälle bezogen auf das 256er-Raster
    float cap = max(-dhs * speed * water * capF, minCap);
    int i0 = ny * gw + nx;

    if (sed > cap || dh > 0) {
      float amt = dh > 0 ? min(dh, sed) : (sed - cap) * depR;
      sed -= amt;
      h[i0]          += amt * (1 - ox) * (1 - oy);
      h[i0 + 1]      += amt * ox * (1 - oy);
      h[i0 + gw]     += amt * (1 - ox) * oy;
      h[i0 + gw + 1] += amt * ox * oy;
    } else {
      float amt = min((cap - sed) * eroR * erodibility(hOld), -dh);
      for (int b = 0; b < bw.length; b++) {
        int bx = nx + bdx[b], by = ny + bdy[b];
        if (bx < 0 || by < 0 || bx >= gw || by >= gh) continue;
        int bi = by * gw + bx;
        float we = amt * bw[b];
        float d = h[bi] < we ? h[bi] : we;
        h[bi] -= d;
        sed += d;
      }
    }
    speed = sqrt(max(0, speed * speed - dhs * grav));
    water *= (1 - evapStep);
  }
}
