//+------------------------------------------------------------------+
//|                    BTH_RK_JeaFx_Zones_EA.mq5                     |
//|                                              Backtest the Hype   |
//|  JeaFx - "The Only Day Trading Strategy You'll Ever Need"        |
//|  (tCgPB9ROmDk). "Who's #1" ranking, 29 Nov 2026.                 |
//|  HIS RULES: big-wave structure from wick swings (3 left / 4      |
//|   right) on ONE timeframe (his 10m) · breaks need a candle CLOSE |
//|   · a higher low only counts once price makes a new higher high  |
//|   (mirror) · uptrend = buys only, downtrend = sells only · zone =|
//|   the candle that CREATED the move that broke structure (last    |
//|   candle before the impulse), wait for price to come back to it  |
//|   (first return only, zone dead once price closes through it) ·  |
//|   entry = limit at the zone's near edge · stop beyond the zone   |
//|   AND the swing the impulse started from · target = the recent   |
//|   high (buys) / low (sells) made since the break · skip if the   |
//|   reward is below 2.5R ("$250 back for every $100").             |
//|  TEST VERSION: V1 zone = the nearest pause base before the       |
//|   impulse · V2 zone = the base at the start of the WHOLE move    |
//|   (his 9 Jul trade 2 pick; leg start = first turn >= 3 ATR).     |
//|  Timeframe = the chart / tester timeframe (his = M10).           |
//+------------------------------------------------------------------+
#property copyright "Backtest the Hype"
#property version   "1.00"
#property description "JeaFx structure + supply/demand zones. Coded by Backtest the Hype."

input group "TEST VERSION - change only this"
input int InpVersion = 1;            // Test version: 1 = nearest pause base · 2 = start-of-the-whole-move base

#include "BTH_RK_Common.mqh"

input group "Strategy (optional)"
input int    InpSwL      = 3;        // Structure swing: candles left
input int    InpSwR      = 4;        // Structure swing: candles right
input double InpMinRR    = 2.5;      // Skip trades with less reward than this (his words)
input int    InpMaxBack  = 30;       // V1: look back this many candles for the start of the impulse
input double InpLegATR   = 3.0;      // V2: a real turn = this x ATR(14) away
input int    InpLegCap   = 40;       // V2: max candles in the base
input double InpSlBuffer = 0.0;      // Extra stop buffer (price units)
input int    InpTPMode   = 0;        // Target: 0 = his words (structural target, skip < min RR) · 1 = flexible (half at structural target, half at min RR, no skip)

RKBars B;
int    g_trend = 0;
bool   g_hasRefH = false, g_hasRefL = false, g_hasProtH = false, g_hasProtL = false;
double g_refH = 0, g_refL = 0, g_protH = 0, g_protL = 0;
long   g_refHb = 0, g_refLb = 0, g_protHb = 0, g_protLb = 0;
// current zone
bool   z_on = false; int z_d = 0; double z_top = 0, z_bot = 0, z_sl = 0; long z_born = 0, z_i = 0; ulong z_ticket = 0; double z_tp = 0;

double Hh(const long i) { return B.H(i); }
double Ll(const long i) { return B.L(i); }

// lowest low / highest high in [fr, i] (last occurrence)
void Lowest(long fr, const long i, double &v, long &b)  { if(fr < B.First()) fr = B.First(); v = B.L(fr); b = fr; for(long k = fr; k <= i; k++) if(B.L(k) <= v) { v = B.L(k); b = k; } }
void Highest(long fr, const long i, double &v, long &b) { if(fr < B.First()) fr = B.First(); v = B.H(fr); b = fr; for(long k = fr; k <= i; k++) if(B.H(k) >= v) { v = B.H(k); b = k; } }

// V1: last candle before the first candle that closes beyond the leg-origin candle
void ZoneNearest(const long i, const bool bull, double &top, double &bot, long &zi, double &org)
  {
   long p = -1;
   long lo = MathMax(i - InpMaxBack, B.First() + 2);
   for(long q = i - 2; q > lo; q--)
     {
      if(q + 2 > i) continue;
      bool ok = true;
      for(long j = q - 2; j <= q + 2; j++) { if(bull && B.L(j) < B.L(q)) ok = false; if(!bull && B.H(j) > B.H(q)) ok = false; }
      if(ok) { p = q; break; }
     }
   if(p < 0) p = i - 1;
   long k = p + 1;
   while(k < i && (bull ? B.C(k) <= B.H(p) : B.C(k) >= B.L(p))) k++;
   zi = k - 1; top = B.H(zi); bot = B.L(zi); org = bull ? B.L(p) : B.H(p);
  }

// V2: base at the START of the whole move (first turn >= LegATR x ATR when walking back from the break)
void ZoneMoveStart(const long brk, const bool bull, double &top, double &bot, long &zi, double &org)
  {
   double s = 0; int nn = 0;
   for(long j = MathMax(brk - 14, B.First() + 1); j <= brk; j++)
     { s += MathMax(B.H(j), B.C(j - 1)) - MathMin(B.L(j), B.C(j - 1)); nn++; }
   double atr = nn > 0 ? s / nn : B.H(brk) - B.L(brk);
   double thr = InpLegATR * atr;
   long x = brk; double mx = bull ? B.L(brk) : B.H(brk);
   for(long k = brk; k > MathMax(brk - 400, B.First()); k--)
     {
      if(bull) { if(B.L(k) <= mx) { mx = B.L(k); x = k; } if(B.H(k) >= mx + thr && k < x) break; }
      else     { if(B.H(k) >= mx) { mx = B.H(k); x = k; } if(B.L(k) <= mx - thr && k < x) break; }
     }
   long k = x + 1;
   while(k < MathMin(brk, x + InpLegCap) && (bull ? B.C(k) <= B.H(x) : B.C(k) >= B.L(x))) k++;
   zi = x;
   if(bull) { top = B.H(x); for(long j = x; j < k; j++) top = MathMax(top, B.H(j)); bot = B.L(x); org = bot; }
   else     { bot = B.L(x); for(long j = x; j < k; j++) bot = MathMin(bot, B.L(j)); top = B.H(x); org = top; }
  }

void NewZone(const int d, const long i)
  {
   double top, bot, org; long zi;
   if(InpVersion == 2) ZoneMoveStart(i, d > 0, top, bot, zi, org);
   else                ZoneNearest(i, d > 0, top, bot, zi, org);
   KillZoneOrder();
   z_on = true; z_d = d; z_top = top; z_bot = bot; z_i = zi; z_born = i; z_ticket = 0;
   z_sl = d > 0 ? MathMin(bot, org) - InpSlBuffer : MathMax(top, org) + InpSlBuffer;
  }

void KillZoneOrder()
  {
   if(z_ticket == 0) return;
   int k = RK_Find(z_ticket);
   if(k >= 0 && K[k].state == 0) RK_Cancel(k, "zone replaced / dead");
   z_ticket = 0;
  }

// structural target = highest high / lowest low of the CLOSED candles since the break
double StructTP(const long i) { double v; long b; if(z_d > 0) { Highest(z_born, i, v, b); } else { Lowest(z_born, i, v, b); } return v; }

void ArmZone(const long i)
  {
   if(!z_on || RK_Count(1) > 0) return;
   double e = z_d > 0 ? z_top : z_bot;
   double tp = StructTP(i);
   double rr = z_d > 0 ? (tp - e) / (e - z_sl) : (e - tp) / (z_sl - e);
   int k = z_ticket != 0 ? RK_Find(z_ticket) : -1;
   if(k >= 0 && K[k].state == 0 && MathAbs(K[k].tp - Np(tp)) < _Point / 2) return;      // already resting with this target
   if(k >= 0 && K[k].state == 0) { RK_Cancel(k, "re-arm"); z_ticket = 0; }
   string info = StringFormat("\"zone_top\":%s,\"zone_bot\":%s,\"zone_candle\":\"%s\",\"break\":\"%s\",\"rr_at_zone\":%.2f",
                              DoubleToString(z_top, _Digits), DoubleToString(z_bot, _Digits), NYStr(B.T(z_i)), NYStr(B.T(z_born)), rr);
   int nk = -1;
   if(InpTPMode == 0)
     {
      if(rr < InpMinRR) return;                                       // no order: a touch now = skipped trade (zone ends)
      nk = RK_Pending(z_d, false, e, z_sl, tp, 0, 0, 0, 0, info, B.T(z_born));
     }
   else
     {
      if(rr <= 0) return;
      double tMin = e + z_d * InpMinRR * MathAbs(e - z_sl);
      double nearT = z_d > 0 ? MathMin(tp, tMin) : MathMax(tp, tMin), farT = z_d > 0 ? MathMax(tp, tMin) : MathMin(tp, tMin);
      nk = RK_Pending(z_d, false, e, z_sl, farT, 0, nearT, 0.5, 0, info, B.T(z_born));
     }
   z_ticket = nk >= 0 ? K[nk].ticket : 0;
   if(nk >= 0 && K[nk].state == 1) { z_on = false; z_ticket = 0; }    // filled at once (price already in the zone)
  }

void OnBar(const long i, const bool live)
  {
   // zone fill bookkeeping: a resting order that filled = zone used
   if(z_ticket != 0)
     {
      int k = RK_Find(z_ticket);
      if(k < 0 || K[k].state == 1) { z_on = false; z_ticket = 0; }
     }
   // swings confirmed now (pivot p = i - R)
   long p = i - InpSwR;
   if(p - InpSwL >= B.First())
     {
      bool sh = true, sl = true;
      for(long j = p - InpSwL; j < p; j++) { if(B.H(j) >= B.H(p)) sh = false; if(B.L(j) <= B.L(p)) sl = false; }
      for(long j = p + 1; j <= i; j++) { if(B.H(j) > B.H(p)) sh = false; if(B.L(j) < B.L(p)) sl = false; }
      if(sh && g_trend >= 0 && (!g_hasRefH || B.H(p) > g_refH)) { g_refH = B.H(p); g_refHb = p; g_hasRefH = true; }
      if(sl && g_trend <= 0 && (!g_hasRefL || B.L(p) < g_refL)) { g_refL = B.L(p); g_refLb = p; g_hasRefL = true; }
      if(g_trend == -1 && g_hasProtH && sh && B.H(p) > g_protH) { g_protH = B.H(p); g_protHb = p; }
      if(g_trend == 1 && g_hasProtL && sl && B.L(p) < g_protL) { g_protL = B.L(p); g_protLb = p; }
     }
   double c = B.C(i); int nd = 0; double v; long b;
   if(g_trend >= 0 && g_hasRefH && c > g_refH)
     { Lowest(g_refHb, i, v, b); g_protL = v; g_protLb = b; g_hasProtL = true; g_trend = 1; g_hasRefH = g_hasRefL = false; nd = 1; }
   if(nd == 0 && g_trend <= 0 && g_hasRefL && c < g_refL)
     { Highest(g_refLb, i, v, b); g_protH = v; g_protHb = b; g_hasProtH = true; g_trend = -1; g_hasRefL = g_hasRefH = false; nd = -1; }
   if(nd == 0 && g_trend == 1 && g_hasProtL && c < g_protL)
     { Highest(g_protLb, i, v, b); g_protH = v; g_protHb = b; g_hasProtH = true; g_trend = -1; g_hasRefL = g_hasRefH = false; g_hasProtL = false; nd = -1; }
   if(nd == 0 && g_trend == -1 && g_hasProtH && c > g_protH)
     { Lowest(g_protHb, i, v, b); g_protL = v; g_protLb = b; g_hasProtL = true; g_trend = 1; g_hasRefH = g_hasRefL = false; g_hasProtH = false; nd = 1; }
   if(!live) return;
   if(nd != 0) { s_setups++; NewZone(nd, i); ArmZone(i); return; }
   if(!z_on) return;
   if(RK_Count(1) > 0) { KillZoneOrder(); return; }                 // one trade at a time - the zone waits
   // touched during this candle without an order (reward too small) -> skipped, zone ends
   bool touched = z_d > 0 ? B.L(i) <= z_top : B.H(i) >= z_bot;
   bool gap = z_d > 0 ? B.O(i) < z_bot : B.O(i) > z_top;
   if(touched && !gap && z_ticket == 0 && i > z_born) { z_on = false; s_skipped++; return; }
   bool dead = z_d > 0 ? (g_trend != 1 || c < z_bot || B.O(i) < z_bot) : (g_trend != -1 || c > z_top || B.O(i) > z_top);
   if(dead) { KillZoneOrder(); z_on = false; return; }
   ArmZone(i);
  }

int OnInit()
  {
   if(InpVersion < 1 || InpVersion > 2) { Print("JeaFx: test version 1-2"); return INIT_PARAMETERS_INCORRECT; }
   B.Init((ENUM_TIMEFRAMES)_Period);
   B.Warm(3000);
   for(long i = B.First(); i <= B.Last(); i++) OnBar(i, false);
   RK_Init("JeaFx", InpVersion == 1 ? "zones: nearest base, min 2.5R" : "zones: start of the move, min 2.5R");
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason) { RK_Deinit(); }
double OnTester() { return s_sumR; }
void OnTick()
  {
   RK_OnTick();
   int add = B.Poll();
   if(add > 0) { for(long i = B.Last() - add + 1; i <= B.Last(); i++) OnBar(i, true); RK_Panel(); }
  }
//+------------------------------------------------------------------+
