//+------------------------------------------------------------------+
//|                      BTH_RK_TMA_Scalp_EA.mq5                     |
//|                                              Backtest the Hype   |
//|  The Moving Average - "5 Minute Scalping Strategy **HIGHEST WIN  |
//|  RATE**" (wbfXaqjIrJ0). "Who's #1" ranking, 29 Nov 2026.         |
//|  HIS RULES: smoothed MAs 21 > 50 > 200 and the signal candle     |
//|   closes above all three (shorts mirror) · signal = bullish      |
//|   engulfing OR bullish 3-line strike (3 red, then a green closing|
//|   above the first red's open) · RSI(14) above 50 (shorts below)  |
//|   · London session only (07:00-12:00 London = 02:00-07:00 NY) ·  |
//|   entry at the signal candle's close · stop = 2x the signal      |
//|   candle's length · target 2R · one trade a day.                 |
//|  TEST VERSION: V1 all out at 2R · V2 80% at 2R, 20% runner to    |
//|   the next 1H support/resistance (his 10:03) · V3 80% at 2R, 20% |
//|   held until an RSI divergence against the trade (his 10:28).    |
//|   Runners keep the original stop (he gives no breakeven).        |
//|  Timeframe = the chart / tester timeframe (his = M5).            |
//+------------------------------------------------------------------+
#property copyright "Backtest the Hype"
#property version   "1.00"
#property description "The Moving Average 5-min scalp (21/50/200 SMMA + engulfing / 3-line strike + RSI 50). Coded by Backtest the Hype."

input group "TEST VERSION - change only this"
input int InpVersion = 1;            // Test version: 1 = 2R · 2 = 80% at 2R + 1H S/R runner · 3 = 80% at 2R + RSI-divergence runner

#include "BTH_RK_Common.mqh"

input group "Strategy (optional)"
input int    InpMaFast    = 21;      // Smoothed MA fast
input int    InpMaMid     = 50;      // Smoothed MA middle
input int    InpMaSlow    = 200;     // Smoothed MA slow
input int    InpRsiLen    = 14;      // RSI length
input double InpRsiMid    = 50;      // RSI line
input bool   InpEngulf    = true;    // Signal: engulfing candle
input bool   InpThreeLine = true;    // Signal: 3-line strike
input int    InpStartNY   = 120;     // Session start (NY minutes, 02:00 = 07:00 London)
input int    InpEndNY     = 420;     // Session end (NY minutes, 07:00 = 12:00 London)
input double InpSlMult    = 2.0;     // Stop = this x the signal candle's high-low
input double InpRR        = 2.0;     // Target (V1) / first target (V2, V3) in R
input double InpPart1     = 0.80;    // V2/V3: part closed at the first target
input ENUM_TIMEFRAMES InpSRTF = PERIOD_H1; // V2: timeframe of the support/resistance lines
input int    InpSRPiv     = 1;       // V2: swing size (bars each side) for the S/R lines
input int    InpSRBars    = 400;     // V2: how far back to look for S/R lines (bars)
input int    InpDivL      = 5;       // V3: RSI pivot lookback left
input int    InpDivR      = 5;       // V3: RSI pivot lookback right
input int    InpDivMin    = 5;       // V3: min bars between the two pivots
input int    InpDivMax    = 60;      // V3: max bars between the two pivots
input int    InpDivFromH  = 2;       // V3: track RSI pivots from this many hours before the signal
input bool   InpOnePerDay = true;    // One trade a day (his words)

RKBars B;
double R[]; long RB = 0;             // RSI per bar, same absolute index as B
double g_f = 0, g_m = 0, g_s = 0, g_up = 0, g_dn = 0; bool g_seed = false; long g_cnt = 0;
int    g_doneDay = 0;
struct Piv { long idx; double r, px; };
Piv PH[], PL[];

double RAt(const long i) { return R[(int)(i - RB)]; }
void   RPush(const double v)
  {
   int n = ArraySize(R);
   if(n >= 2 * RK_KEEP) { int drop = n - RK_KEEP; for(int j = 0; j < RK_KEEP; j++) R[j] = R[j + drop]; ArrayResize(R, RK_KEEP); RB += drop; n = RK_KEEP; }
   ArrayResize(R, n + 1, 4096); R[n] = v;
  }
void PivPush(Piv &a[], const long idx, const double r, const double px)
  {
   int n = ArraySize(a);
   if(n >= 400) { for(int j = 0; j < 200; j++) a[j] = a[j + n - 200]; ArrayResize(a, 200); n = 200; }
   ArrayResize(a, n + 1); a[n].idx = idx; a[n].r = r; a[n].px = px;
  }

// nearest 1H swing high above (dir +1) / low below (dir -1) the level; 0 = none
double NextSR(const int dir, const double level)
  {
   MqlRates a[]; ArraySetAsSeries(a, false);
   int got = CopyRates(_Symbol, InpSRTF, 0, InpSRBars, a);       // includes the candle still forming
   double best = 0; int p = InpSRPiv;
   for(int i = p; i < got - p; i++)
     {
      bool isH = true, isL = true;
      for(int j = i - p; j <= i + p; j++) { if(a[j].high > a[i].high) isH = false; if(a[j].low < a[i].low) isL = false; }
      if(dir > 0 && isH && a[i].high > level && (best == 0 || a[i].high < best)) best = a[i].high;
      if(dir < 0 && isL && a[i].low < level && (best == 0 || a[i].low > best)) best = a[i].low;
     }
   return best;
  }

void V3Check(const bool isHigh, const long i)
  {
   if(InpVersion != 3) return;
   for(int k = ArraySize(K) - 1; k >= 0; k--)
     {
      if(K[k].state != 1 || !K[k].tp1Done) continue;
      int d = K[k].dir;
      if((d > 0) != isHigh) continue;
      if(B.T(i) < K[k].tp1T - K[k].tp1T % 60) continue;            // divergence counts once the runner exists
      datetime tf = K[k].setupT - InpDivFromH * 3600;
      // previous pivot of the same kind, tracked from (signal - 2h)
      int n = isHigh ? ArraySize(PH) : ArraySize(PL);
      if(n < 2) continue;
      Piv cur = isHigh ? PH[n - 1] : PL[n - 1], prv = isHigh ? PH[n - 2] : PL[n - 2];
      if(!B.Has(prv.idx) || B.T(prv.idx) < tf) continue;
      long gap = cur.idx - prv.idx;
      if(gap < InpDivMin || gap > InpDivMax) continue;
      bool div = isHigh ? (cur.r < prv.r && cur.px > prv.px) : (cur.r > prv.r && cur.px < prv.px);
      if(div) RK_Close(k, "RSI divergence (runner)");
     }
  }

void OnBar(const long i, const bool live)
  {
   double c = B.C(i), o = B.O(i);
   // smoothed MAs + RSI (Wilder)
   if(!g_seed) { g_f = g_m = g_s = c; g_seed = true; RPush(50); g_cnt = 1; return; }
   double pc = B.C(i - 1), d = c - pc;
   g_f += (c - g_f) / InpMaFast; g_m += (c - g_m) / InpMaMid; g_s += (c - g_s) / InpMaSlow;
   if(g_cnt == 1) { g_up = MathMax(d, 0); g_dn = MathMax(-d, 0); }
   else { g_up += (MathMax(d, 0) - g_up) / InpRsiLen; g_dn += (MathMax(-d, 0) - g_dn) / InpRsiLen; }
   g_cnt++;
   double rsi = g_dn > 0 ? 100 - 100 / (1 + g_up / g_dn) : 100;
   RPush(rsi);
   // RSI pivots confirmed now (V3)
   long p = i - InpDivR;
   if(B.Has(p - InpDivL) && p - InpDivL >= RB)
     {
      bool ph = true, pl = true; double rp = RAt(p);
      for(long j = p - InpDivL; j <= p + InpDivR; j++) { if(RAt(j) > rp) ph = false; if(RAt(j) < rp) pl = false; }
      if(ph) { PivPush(PH, p, rp, B.H(p)); if(live) V3Check(true, i); }
      if(pl) { PivPush(PL, p, rp, B.L(p)); if(live) V3Check(false, i); }
     }
   if(!live || g_cnt < 3 * InpMaSlow || !B.Has(i - 3)) return;
   // session + one trade a day
   int m = NYMin(B.T(i));
   if(m < InpStartNY || m >= InpEndNY) return;
   int day = NYDay(B.T(i));
   if(InpOnePerDay && g_doneDay == day) return;
   double po = B.O(i - 1);
   bool red1 = B.C(i - 1) < B.O(i - 1), red2 = B.C(i - 2) < B.O(i - 2), red3 = B.C(i - 3) < B.O(i - 3);
   bool grn1 = B.C(i - 1) > B.O(i - 1), grn2 = B.C(i - 2) > B.O(i - 2), grn3 = B.C(i - 3) > B.O(i - 3);
   bool bullEng = InpEngulf && c > o && pc < po && c >= po && o <= pc;
   bool bearEng = InpEngulf && c < o && pc > po && c <= po && o >= pc;
   bool bull3 = InpThreeLine && red1 && red2 && red3 && c > o && c > B.O(i - 3);
   bool bear3 = InpThreeLine && grn1 && grn2 && grn3 && c < o && c < B.O(i - 3);
   bool up = g_f > g_m && g_m > g_s && c > g_f && c > g_m && c > g_s;
   bool dn = g_f < g_m && g_m < g_s && c < g_f && c < g_m && c < g_s;
   int dir = ((bullEng || bull3) && up && rsi > InpRsiMid) ? 1 : (((bearEng || bear3) && dn && rsi < InpRsiMid) ? -1 : 0);
   if(dir == 0) return;
   s_setups++; g_doneDay = day;
   double rng = B.H(i) - B.L(i);
   if(rng <= 0) { s_skipped++; return; }
   double stopPts = InpSlMult * rng;
   string info = StringFormat("\"signal\":\"%s\",\"why\":\"%s\",\"rsi\":%.1f,\"ma21\":%s,\"ma50\":%s,\"ma200\":%s",
                              NYStr(B.T(i)), (bullEng || bearEng) ? "engulfing" : "3-line strike", rsi,
                              DoubleToString(g_f, _Digits), DoubleToString(g_m, _Digits), DoubleToString(g_s, _Digits));
   if(InpVersion == 1) { RK_Market(dir, 0, 0, 0, 0, stopPts, InpRR, 0, info, B.T(i)); return; }
   if(InpVersion == 2)
     {
      double tp1est = c + dir * InpRR * stopPts;
      double lvl = NextSR(dir, tp1est);
      if(lvl == 0) { RK_Market(dir, 0, 0, 0, 0, stopPts, InpRR, 0, info + ",\"runner\":\"none - all at 2R\"", B.T(i)); return; }
      RK_Market(dir, 0, lvl, 0, InpPart1, stopPts, 0, InpRR, info + ",\"runner_to\":" + DoubleToString(lvl, _Digits), B.T(i));
      return;
     }
   RK_Market(dir, 0, 0, 0, InpPart1, stopPts, 0, InpRR, info, B.T(i));    // V3: runner has no target, exits on divergence or stop
  }

int OnInit()
  {
   if(InpVersion < 1 || InpVersion > 3) { Print("TMA: test version 1-3"); return INIT_PARAMETERS_INCORRECT; }
   B.Init((ENUM_TIMEFRAMES)_Period);
   int got = B.Warm(5000);
   RB = B.First();
   for(long i = B.First(); i <= B.Last(); i++) OnBar(i, false);
   RK_Init("TMA", InpVersion == 1 ? "SMMA 21/50/200, 2R" : InpVersion == 2 ? "80% at 2R + 1H S/R runner" : "80% at 2R + RSI divergence runner");
   PrintFormat("TMA: warmed %d bars", got);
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
