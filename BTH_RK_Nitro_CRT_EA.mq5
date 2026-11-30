//+------------------------------------------------------------------+
//|                      BTH_RK_Nitro_CRT_EA.mq5                     |
//|                                              Backtest the Hype   |
//|  Nitro Trades - "This CRT Trading Strategy Wins 8 Out of 10      |
//|  Trades" (5BTMur908Xs). "Who's #1" ranking, 29 Nov 2026.         |
//|  HIS RULES: CRT on the chart timeframe (his 15m): candle 1 =     |
//|   range, candle 2 wicks beyond candle 1's high (bear) / low      |
//|   (bull) and its body closes back inside candle 1 (outside bar = |
//|   skip) · entry = break of candle 2's low (bear) / high (bull) · |
//|   target = candle 1's other end · stop dragged to make it 1.5R · |
//|   New York: candle 1 from 9:30 ET, candle 2 closed and entry by  |
//|   12:00 · if New York gives nothing, the Asian session that      |
//|   evening (candle 1 from 20:00 ET) · first CRT only, one trade a |
//|   day · bias = "did we sweep levels on the higher timeframe":    |
//|   direction of the last completed 1H CRT before the session.     |
//|  TEST VERSION: V1 direct break · V2 rebreak (after the break a   |
//|   1m candle closes back beyond the level, enter on the second    |
//|   break) · V3 his runner (8:05): direct break, 85% at the CRT    |
//|   target, 15% runner to the next 1H level (nearest 1H swing      |
//|   beyond the target, else the high/low of the day), stop kept.   |
//|  Timeframe = the chart / tester timeframe (his = M15).           |
//+------------------------------------------------------------------+
#property copyright "Backtest the Hype"
#property version   "1.00"
#property description "Nitro Trades CRT (candle range theory). Coded by Backtest the Hype."

input group "TEST VERSION - change only this"
input int InpVersion = 1;            // Test version: 1 = direct break · 2 = rebreak · 3 = direct + 15% runner

#include "BTH_RK_Common.mqh"

input group "Strategy (optional)"
input double InpRR        = 1.5;     // Stop is dragged to make the trade this many R
input bool   InpUseBias   = true;    // Bias filter: last completed higher-timeframe CRT
input ENUM_TIMEFRAMES InpBiasTF = PERIOD_H1; // Bias timeframe
input int    InpBiasBars  = 72;      // Bias lookback (bias-timeframe bars)
input int    InpNYStart   = 570;     // New York: candle 1 from (NY minutes, 9:30)
input int    InpNYCut     = 720;     // New York: candle 2 closed + entry by (NY minutes, 12:00)
input bool   InpAsia      = true;    // Asian session if New York gives no trade
input int    InpASStart   = 1200;    // Asia: candle 1 from (NY minutes, 20:00)
input int    InpASCut     = 1439;    // Asia: candle 2 closed + entry by (NY minutes, 23:59)
input int    InpExpireH   = 3;       // Pending entry valid this many hours after candle 2 closes
input ENUM_TIMEFRAMES InpPullTF = PERIOD_M1; // V2: timeframe of the pullback candle
input double InpRunnerPart = 0.15;   // V3: runner part
input ENUM_TIMEFRAMES InpRunTF = PERIOD_H1; // V3: timeframe of the runner levels
input int    InpRunPiv    = 1;       // V3: swing size (bars each side) of the runner levels
input int    InpRunBars   = 400;     // V3: how far back to look for runner levels (bars)
input bool   InpDebug     = false;   // Print every session candle (debug)

RKBars B, P;
// session state
int      g_day = 0;            // NY date being traded
bool     g_dayDone = false;    // a trade was filled today
int      g_sess = -1;          // 0 = NY, 1 = Asia (session currently armed / searched)
bool     g_sessHasCRT = false;
int      g_side = 0; double g_lvl = 0, g_tp = 0, g_sl = 0; datetime g_start = 0, g_end = 0; string g_info = "";
bool     g_broke = false, g_pulled = false, g_watch = false; datetime g_brkT = 0;
ulong    g_ticket = 0;

bool Filled(const ulong t) { if(t == 0) return false; if(PositionSelectByTicket(t)) return true; return HistorySelectByPosition(t) && HistoryDealsTotal() > 0; }

int Bias(const datetime nySessStart)
  {
   MqlRates a[]; ArraySetAsSeries(a, false);
   int got = CopyRates(_Symbol, InpBiasTF, SRV(nySessStart) - PeriodSeconds(InpBiasTF), InpBiasBars, a);   // bars closed by the session start
   int last = 0;
   for(int i = 1; i < got; i++)
     {
      bool inside = a[i - 1].low < a[i].close && a[i].close < a[i - 1].high;
      if(a[i].high > a[i - 1].high && !(a[i].low < a[i - 1].low) && inside) last = -1;
      if(a[i].low < a[i - 1].low && !(a[i].high > a[i - 1].high) && inside) last = 1;
     }
   return last;
  }

double RunnerLevel(const int dir, const double tp)
  {
   MqlRates a[]; ArraySetAsSeries(a, false);
   int got = CopyRates(_Symbol, InpRunTF, 0, InpRunBars, a);
   double best = 0; int p = InpRunPiv;
   for(int i = p; i < got - p; i++)
     {
      bool isH = true, isL = true;
      for(int j = i - p; j <= i + p; j++) { if(a[j].high > a[i].high) isH = false; if(a[j].low < a[i].low) isL = false; }
      if(dir > 0 && isH && a[i].high > tp && (best == 0 || a[i].high < best)) best = a[i].high;
      if(dir < 0 && isL && a[i].low < tp && (best == 0 || a[i].low > best)) best = a[i].low;
     }
   if(best != 0) return best;
   // else the high / low of the day (NY day so far)
   MqlRates d[]; int n = CopyRates(_Symbol, PERIOD_M1, NYMidnight(TimeCurrent()), TimeCurrent(), d);
   double hi = 0, lo = 0;
   for(int i = 0; i < n; i++) { if(i == 0 || d[i].high > hi) hi = d[i].high; if(i == 0 || d[i].low < lo) lo = d[i].low; }
   if(dir > 0 && n > 0 && hi > tp) return hi;
   if(dir < 0 && n > 0 && lo < tp) return lo;
   return 0;
  }

void Enter(const bool isStopOrder)
  {
   double risk = MathAbs(g_tp - g_lvl) / InpRR;
   g_sl = g_lvl - g_side * risk;
   int k;
   if(InpVersion == 3)
     {
      double run = RunnerLevel(g_side, g_tp);
      if(run != 0) k = RK_Pending(g_side, isStopOrder, g_lvl, g_sl, run, 0, g_tp, 1.0 - InpRunnerPart, g_end, g_info + ",\"runner_to\":" + DoubleToString(run, _Digits), g_start);
      else         k = RK_Pending(g_side, isStopOrder, g_lvl, g_sl, g_tp, 0, 0, 0, g_end, g_info + ",\"runner\":\"none\"", g_start);
     }
   else k = RK_Pending(g_side, isStopOrder, g_lvl, g_sl, g_tp, 0, 0, 0, g_end, g_info, g_start);
   g_ticket = k >= 0 ? K[k].ticket : 0;
  }

// a new closed CRT-timeframe bar
void OnBar(const long i)
  {
   if(!B.Has(i - 1)) return;
   datetime t2 = B.T(i), t1 = B.T(i - 1);
   int tf = PeriodSeconds((ENUM_TIMEFRAMES)_Period);
   if(t2 - t1 != tf) return;
   int day = NYDay(t2), dow = NYDow(t2);
   if(dow == 0 || dow == 6) return;
   if(day != g_day) { g_day = day; g_dayDone = false; g_sess = -1; g_sessHasCRT = false; g_ticket = 0; g_watch = false; }
   if(InpDebug && NYMin(t2) >= 570 && NYMin(t2) < 720) PrintFormat("DBG0 %s day %d done %d tkt %I64u sess %d has %d", NYStr(t2), g_day, g_dayDone, g_ticket, g_sess, g_sessHasCRT);
   if(g_dayDone) return;
   int m1 = NYMin(t1), m2 = NYMin(t2);
   int sess = -1, s0 = 0, cut = 0;
   bool sameDay = NYDay(t1) == day && m2 > m1;
   if(sameDay && m1 >= InpNYStart && m2 < InpNYCut && m2 * 60 + tf <= InpNYCut * 60 + 60) { sess = 0; s0 = InpNYStart; cut = InpNYCut; }
   else if(sameDay && InpAsia && m1 >= InpASStart && m2 < InpASCut && m2 * 60 + tf <= InpASCut * 60 + 60) { sess = 1; s0 = InpASStart; cut = InpASCut; }
   if(sess < 0) return;
   if(InpDebug) PrintFormat("DBG %s sess %d done %d has %d c1 %s", NYStr(t2), sess, g_dayDone, g_sessHasCRT, NYStr(t1));
   if(sess == 1 && Filled(g_ticket) && NYDay(B.T(i)) == g_day) { g_dayDone = true; return; }
   if(sess != g_sess) { g_sess = sess; g_sessHasCRT = false; }
   if(g_sessHasCRT) return;                                       // first CRT of the session only
   double ah = B.H(i - 1), al = B.L(i - 1), bh = B.H(i), bl = B.L(i), bc = B.C(i);
   bool up = bh > ah, dn = bl < al, inside = al < bc && bc < ah;
   if((up && dn) || !inside) return;
   int side = 0;
   if(up && bl > al) side = -1;
   else if(dn && bh < ah) side = 1;
   if(side == 0) return;
   datetime dayMid = NYMidnight(t2);
   datetime nyStart = NY(dayMid) + s0 * 60;
   int bias = InpUseBias ? Bias(nyStart) : 0;
   if(bias != 0 && side != bias) return;                         // CRTs against the bias are skipped (not "used")
   g_sessHasCRT = true; s_setups++;
   g_side = side; g_lvl = side < 0 ? bl : bh; g_tp = side < 0 ? al : ah;
   g_start = t2 + tf;
   datetime dl = dayMid + cut * 60;
   g_end = MathMin(g_start + InpExpireH * 3600, dl);
   g_info = StringFormat("\"session\":\"%s\",\"bias\":%d,\"c1\":\"%s\",\"c1_h\":%s,\"c1_l\":%s,\"c2_h\":%s,\"c2_l\":%s",
                         sess == 0 ? "NY" : "Asia", bias, NYStr(t1), DoubleToString(ah, _Digits), DoubleToString(al, _Digits),
                         DoubleToString(bh, _Digits), DoubleToString(bl, _Digits));
   g_ticket = 0;
   if(InpVersion == 2) { g_watch = true; g_broke = false; g_pulled = false; return; }
   Enter(true);
  }

// V2: rebreak state machine on closed pullback-timeframe candles
void OnPullBar(const long j)
  {
   if(!g_watch) return;
   datetime t = P.T(j);
   if(t < g_start) return;
   if(t >= g_end) { g_watch = false; return; }
   double h = P.H(j), l = P.L(j), c = P.C(j);
   bool hit = g_side < 0 ? l <= g_lvl : h >= g_lvl;
   bool tpHit = g_side < 0 ? l <= g_tp : h >= g_tp;
   if(!g_broke)
     {
      if(tpHit) { g_watch = false; return; }
      if(hit) { g_broke = true; g_brkT = t; }
      return;
     }
   if(!g_pulled)
     {
      if(tpHit) { g_watch = false; return; }
      if(t > g_brkT && (g_side < 0 ? c > g_lvl : c < g_lvl)) { g_pulled = true; g_watch = false; Enter(true); }   // stop order = "breaks the level again"
      return;
     }
  }

int OnInit()
  {
   if(InpVersion < 1 || InpVersion > 3) { Print("Nitro: test version 1-3"); return INIT_PARAMETERS_INCORRECT; }
   B.Init((ENUM_TIMEFRAMES)_Period); B.Warm(5);
   P.Init(InpPullTF); P.Warm(5);
   RK_Init("Nitro", InpVersion == 1 ? "CRT direct break, 1.5R" : InpVersion == 2 ? "CRT rebreak, 1.5R" : "CRT direct, 85% TP + 15% runner");
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason) { RK_Deinit(); }
double OnTester() { return s_sumR; }
void OnTick()
  {
   RK_OnTick();
   if(g_ticket != 0 && !g_dayDone && Filled(g_ticket)) g_dayDone = true;
   int ap = P.Poll();
   if(ap > 0 && InpVersion == 2) for(long j = P.Last() - ap + 1; j <= P.Last(); j++) OnPullBar(j);
   int add = B.Poll();
   if(add > 0) { for(long i = B.Last() - add + 1; i <= B.Last(); i++) OnBar(i); RK_Panel(); }
  }
//+------------------------------------------------------------------+
