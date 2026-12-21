// ---------------- GPX: einlesen, projizieren, Höhenfeld ----------------
// Trackpunkte (trkpt) und Routenpunkte (rtept) werden gelesen. Lage und Höhe werden auf
// das Raster projiziert. Aus dem Höhenprofil entsteht per Interpolation (IDW) ein Höhenfeld.

float[] gpxLat, gpxLon, gpxEle;     // Rohdaten
String gpxFile = null;
volatile String pendingGpx = null;  // von selectInput gesetzt, in draw() geladen
boolean gpxHasEle = false;
float gpxEleMin, gpxEleMax;

float[] gpxGX, gpxGY, gpxGE;        // projiziert, gleichmäßig abgetastet, Rasterkoordinaten, Höhe 0..1

boolean gpxLoaded() { return gpxLat != null && gpxLat.length >= 2; }

void gpxSelected(File f) {
  if (f != null) pendingGpx = f.getAbsolutePath();
}

void loadGpx(String path) {
  XML xml;
  try {
    xml = loadXML(path);
  } catch (Exception e) {
    flash("GPX nicht lesbar: " + e.getMessage());
    return;
  }
  if (xml == null) { flash("GPX nicht lesbar"); return; }
  FloatList la = new FloatList(), lo = new FloatList(), el = new FloatList();
  collectGpxPoints(xml, la, lo, el);
  if (la.size() < 2) { flash("GPX enthält keine Track- oder Routenpunkte"); return; }

  gpxLat = la.array(); gpxLon = lo.array(); gpxEle = el.array();
  // fehlende Höhen mit dem letzten bekannten Wert füllen
  float last = Float.NaN;
  for (int i = 0; i < gpxEle.length; i++) if (!Float.isNaN(gpxEle[i])) { last = gpxEle[i]; break; }
  gpxHasEle = !Float.isNaN(last);
  gpxEleMin = Float.MAX_VALUE; gpxEleMax = -Float.MAX_VALUE;
  for (int i = 0; i < gpxEle.length; i++) {
    if (Float.isNaN(gpxEle[i])) gpxEle[i] = gpxHasEle ? last : 0;
    last = gpxEle[i];
    gpxEleMin = min(gpxEleMin, gpxEle[i]);
    gpxEleMax = max(gpxEleMax, gpxEle[i]);
  }
  gpxFile = new File(path).getName();
  flash("GPX geladen: " + gpxFile + " (" + gpxLat.length + " Punkte" + (gpxHasEle ? "" : ", ohne Höhen") + ")");
}

void collectGpxPoints(XML x, FloatList la, FloatList lo, FloatList el) {
  String n = x.getName();
  if (n != null) {
    int c = n.indexOf(':');
    if (c >= 0) n = n.substring(c + 1);
    if (n.equals("trkpt") || n.equals("rtept")) {
      la.append(x.getFloat("lat"));
      lo.append(x.getFloat("lon"));
      float e = Float.NaN;
      XML[] ch = x.getChildren();
      if (ch != null) {
        for (XML k : ch) {
          String kn = k.getName();
          if (kn == null) continue;
          if (kn.equals("ele") || kn.endsWith(":ele")) {
            try { e = Float.parseFloat(k.getContent().trim()); } catch (Exception ex) { }
          }
        }
      }
      el.append(e);
      return;
    }
  }
  XML[] ch = x.getChildren();
  if (ch == null) return;
  for (XML k : ch) collectGpxPoints(k, la, lo, el);
}

String gpxInfo() {
  if (!gpxLoaded()) return "GPX: keine (G laden)";
  String s = "GPX: " + gpxFile + "  " + gpxLat.length + " Pkt";
  if (gpxHasEle) s += "  " + round(gpxEleMin) + "-" + round(gpxEleMax) + " m";
  return s;
}

// Lage -> Rasterkoordinaten (abstandstreu genähert), auf 80 % des Rasters eingepasst,
// gleichmäßig neu abgetastet; Höhe geglättet und auf 0..1 normiert
void projectGpx() {
  gpxGX = gpxGY = gpxGE = null;
  if (!gpxLoaded()) return;
  int n = gpxLat.length;
  float lat0 = 0;
  for (float v : gpxLat) lat0 += v;
  lat0 /= n;
  float k = cos(radians(lat0));
  float[] x = new float[n], y = new float[n];
  float x0 = Float.MAX_VALUE, y0 = Float.MAX_VALUE, x1 = -Float.MAX_VALUE, y1 = -Float.MAX_VALUE;
  for (int i = 0; i < n; i++) {
    x[i] = gpxLon[i] * k;
    y[i] = -gpxLat[i];
    x0 = min(x0, x[i]); x1 = max(x1, x[i]);
    y0 = min(y0, y[i]); y1 = max(y1, y[i]);
  }
  float sx = max(0.0000001, x1 - x0), sy = max(0.0000001, y1 - y0);
  float sc = min((gw - 1) * 0.8 / sx, (gh - 1) * 0.8 / sy);
  float ox = (gw - 1) * 0.5 - (x0 + x1) * 0.5 * sc;
  float oy = (gh - 1) * 0.5 - (y0 + y1) * 0.5 * sc;
  for (int i = 0; i < n; i++) { x[i] = x[i] * sc + ox; y[i] = y[i] * sc + oy; }

  // gleichmäßig abtasten (Abstand ~1 Zelle, max. 3000 Punkte)
  float total = 0;
  for (int i = 1; i < n; i++) total += dist(x[i - 1], y[i - 1], x[i], y[i]);
  int m = constrain(round(total), 2, 3000);
  float step = total / (m - 1);
  float[] rx = new float[m], ry = new float[m], re = new float[m];
  int seg = 0;
  float acc = 0;
  for (int j = 0; j < m; j++) {
    float target = j * step;
    while (seg < n - 2 && acc + dist(x[seg], y[seg], x[seg + 1], y[seg + 1]) < target) {
      acc += dist(x[seg], y[seg], x[seg + 1], y[seg + 1]);
      seg++;
    }
    float L = max(0.0000001, dist(x[seg], y[seg], x[seg + 1], y[seg + 1]));
    float t = constrain((target - acc) / L, 0, 1);
    rx[j] = lerp(x[seg], x[seg + 1], t);
    ry[j] = lerp(y[seg], y[seg + 1], t);
    re[j] = lerp(gpxEle[seg], gpxEle[seg + 1], t);
  }

  // Höhe glätten (gleitender Mittelwert) und normieren
  int win = max(1, m / 200);
  float[] se = new float[m];
  for (int j = 0; j < m; j++) {
    float s = 0;
    int c = 0;
    for (int q = max(0, j - win); q <= min(m - 1, j + win); q++) { s += re[q]; c++; }
    se[j] = s / c;
  }
  float e0 = Float.MAX_VALUE, e1 = -Float.MAX_VALUE;
  for (float v : se) { e0 = min(e0, v); e1 = max(e1, v); }
  float er = max(0.000001, e1 - e0);
  for (int j = 0; j < m; j++) se[j] = (se[j] - e0) / er;

  gpxGX = rx; gpxGY = ry; gpxGE = se;
}

// Höhenfeld aus dem Höhenprofil: inverse Distanzgewichtung mit Glättungsradius
float[] gpxField() {
  int m = gpxGX.length;
  int stride = max(1, ceil(m / 600.0));
  int k = (m + stride - 1) / stride;
  float[] px = new float[k], py = new float[k], pe = new float[k];
  for (int i = 0, j = 0; i < m && j < k; i += stride, j++) { px[j] = gpxGX[i]; py[j] = gpxGY[i]; pe[j] = gpxGE[i]; }

  float eps = pGpxSm.v * max(gw, gh);
  float eps2 = eps * eps;
  float[] f = new float[gw * gh];
  for (int y = 0; y < gh; y++) {
    for (int x = 0; x < gw; x++) {
      float sw = 0, s = 0;
      for (int i = 0; i < k; i++) {
        float dx = x - px[i], dy = y - py[i];
        float w = 1 / (dx * dx + dy * dy + eps2);
        sw += w;
        s += w * pe[i];
      }
      f[y * gw + x] = s / sw;
    }
  }
  return f;
}
