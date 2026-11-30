//+------------------------------------------------------------------+
//|                     BTH_RK_Lewis_SMC_EA.mq5                      |
//|                                              Backtest the Hype   |
//|  Lewis Kelly - "ULTIMATE 3 Step SMC Trading Strategy"            |
//|  (4lCEfZIhYD4) + "Read Market Structure Like a Pro" (96zkjMbEvyI)|
//|  "Who's #1" ranking, 29 Nov 2026.                                |
//|  HIS RULES:                                                      |
//|   1 DIRECTION: 15m external structure, his BOX METHOD - a break  |
//|     needs a candle CLOSE; after a break the opposite swing = the |
//|     extreme of the leg from the broken swing to the break; the   |
//|     new swing = the leg extreme once a 2-candle pullback forms.  |
//|   2 LOCATION: 15m area of interest = the consolidation at the    |
//|     start of the final leg that broke structure (leg start = the |
//|     first turn >= 3 x ATR when walking back) + session liquidity:|
//|     New York (07-10 NY) takes the London (02-05) high / low,     |
//|     London takes the Asia (20-00) high / low. The sweep extreme  |
//|     must sit inside a live area of interest; 15m trend agrees.   |
//|   3 CONFIRMATION: 1m CHoCH (box method, close) after the sweep.  |
//|   ENTRY: limit at the near edge of the last 1m candle before the |
//|   impulse · STOP: the sweep extreme · up to 2 attempts a session |
//|   (the 2nd needs a NEW sweep extreme).                           |
//|  TEST VERSION: V1 half at 1:5, half at the previous day's low /  |
//|   high · V2 everything to the previous day's low / high.         |
//|  Entry timeframe = the chart / tester timeframe (his = M1);      |
//|  structure timeframe = input (his = M15).                        |
//+------------------------------------------------------------------+
#property copyright "Backtest the Hype"
#property version   "1.00"
#property description "Lewis Kelly 3-step SMC (box-method structure, session sweep, 1m CHoCH). Coded by Backtest the Hype."

input group "TEST VERSION - change only this"
input int InpVersion = 1;            // Test version: 1 = half at 1:5 + half at prev-day level · 2 = all to prev-day level

#include "BTH_RK_Common.mqh"

input group "Strategy (optional)"
input ENUM_TIMEFRAMES InpStructTF = PERIOD_M15; // Direction + area-of-interest timeframe (his 15m)
input int    InpPiv       = 2;       // Box method pullback: candles each side
input double InpAoiATR    = 3.0;     // Area of interest: a real turn = this x ATR(14) of the structure timeframe
input int    InpAoiCap    = 40;      // Area of interest: max candles in the base
input double InpAoiTol    = 0.0002;  // Area of interest: tolerance around the zone (price units)
input int    InpZoneBack  = 40;      // Entry base: look back this many candles for the start of the impulse
input double InpRR1       = 5.0;     // V1: first target in R (half closes there)
input int    InpMaxTries  = 2;       // Attempts per session
input int    InpAsiaS = 1200, InpAsiaE = 1440;  // Asia range (NY minutes, 20:00-00:00)
input int    InpLonS  = 120,  InpLonE  = 300;   // London session (NY minutes, 02:00-05:00)
input int    InpNYS   = 420,  InpNYE   = 600;   // New York session (NY minutes, 07:00-10:00)
input int    InpDayNY = 1020;        // Previous day high / low: day starts at (NY minutes, 17:00)

//--- box-method structure ---------------------------------------------
struct BoxS
  {
   int    t; bool hasSH, hasSL, pendHi, pendLo; double sh, sl; long shb, slb, legext;
   int    evKind, evDir; long evBar;        // event on the last updated candle: kind 1 BOS / 2 CHoCH, dir +1/-1
  };
void BoxReset(BoxS &s) { s.t = 0; s.hasSH = s.hasSL = s.pendHi = s.pendLo = false; s.sh = s.sl = 0; s.shb = s.slb = s.legext = 0; s.evKind = 0; s.evDir = 0; s.evBar = -1; }
long ArgMaxH(RKBars &b, long fr, const long to) { if(fr < b.First()) fr = b.First(); long k = fr; for(long j = fr; j <= to; j++) if(b.H(j) > b.H(k)) k = j; return k; }
long ArgMinL(RKBars &b, long fr, const long to) { if(fr < b.First()) fr = b.First(); long k = fr; for(long j = fr; j <= to; j++) if(b.L(j) < b.L(k)) k = j; return k; }
void BoxUpdate(BoxS &s, RKBars &b, const long i, const int piv)
  {
   s.evKind = 0; s.evDir = 0; s.evBar = -1;
   long p = i - piv;
   if(p - piv >= b.First())
     {
      double mxh = b.H(p - piv), mnl = b.L(p - piv);
      for(long j = p - piv; j <= i; j++) { mxh = MathMax(mxh, b.H(j)); mnl = MathMin(mnl, b.L(j)); }
      if(s.pendHi && b.H(p) >= mxh && p >= s.legext) { long k = ArgMaxH(b, s.legext, i); s.sh = b.H(k); s.shb = k; s.hasSH = true; s.pendHi = false; }
      if(s.pendLo && b.L(p) <= mnl && p >= s.legext) { long k = ArgMinL(b, s.legext, i); s.sl = b.L(k); s.slb = k; s.hasSL = true; s.pendLo = false; }
      if(s.t == 0)
        {
         if(!s.hasSH && b.H(p) >= mxh) { s.sh = b.H(p); s.shb = p; s.hasSH = true; }
         if(!s.hasSL && b.L(p) <= mnl) { s.sl = b.L(p); s.slb = p; s.hasSL = true; }
        }
     }
   double c = b.C(i);
   if(s.hasSH && c > s.sh)
     {
      long k = ArgMinL(b, s.shb, i);
      s.evKind = s.t == 1 ? 1 : 2; s.evDir = 1; s.evBar = i;
      s.sl = b.L(k); s.slb = k; s.hasSL = true; s.t = 1; s.hasSH = false; s.pendHi = true; s.legext = i;
     }
   else if(s.hasSL && c < s.sl)
     {
      long k = ArgMaxH(b, s.slb, i);
      s.evKind = s.t == -1 ? 1 : 2; s.evDir = -1; s.evBar = i;
      s.sh = b.H(k); s.shb = k; s.hasSH = true; s.t = -1; s.hasSL = false; s.pendLo = true; s.legext = i;
     }
  }

//--- areas of interest (structure timeframe) -------------------------
struct Aoi { int dir; double top, bot; datetime born, dead; };
Aoi A[];
void AoiAdd(RKBars &b, const long brk, const int d)
  {
   double s = 0; int nn = 0;
   for(long j = MathMax(brk - 14, b.First() + 1); j <= brk; j++) { s += MathMax(b.H(j), b.C(j - 1)) - MathMin(b.L(j), b.C(j - 1)); nn++; }
   double atr = (brk > b.First() + 2 && nn > 0) ? s / nn : b.H(brk) - b.L(brk);
   double thr = InpAoiATR * atr;
   long x = brk; double mx = d < 0 ? b.H(brk) : b.L(brk);
   for(long k = brk; k > MathMax(brk - 400, b.First()); k--)
     {
      if(d < 0) { if(b.H(k) >= mx) { mx = b.H(k); x = k; } if(b.L(k) <= mx - thr && k < x) break; }
      else      { if(b.L(k) <= mx) { mx = b.L(k); x = k; } if(b.H(k) >= mx + thr && k < x) break; }
     }
   long k = x + 1;
   while(k < MathMin(brk, x + InpAoiCap) && (d < 0 ? b.C(k) >= b.L(x) : b.C(k) <= b.H(x))) k++;
   double top, bot;
   if(d < 0) { top = b.H(x); bot = b.L(x); for(long j = x; j < k; j++) bot = MathMin(bot, b.L(j)); }
   else      { bot = b.L(x); top = b.H(x); for(long j = x; j < k; j++) top = MathMax(top, b.H(j)); }
   int n = ArraySize(A);
   if(n >= 300) { for(int j = 0; j < 150; j++) A[j] = A[j + n - 150]; ArrayResize(A, 150); n = 150; }
   ArrayResize(A, n + 1); A[n].dir = d; A[n].top = top; A[n].bot = bot; A[n].born = b.TClose(brk); A[n].dead = 0;
  }
void AoiKill(RKBars &b, const long i)       // dies at the first close beyond the far side (dead = that candle's open, as the twin)
  {
   double c = b.C(i);
   for(int j = 0; j < ArraySize(A); j++)
      if(A[j].dead == 0 && b.T(i) >= A[j].born && ((A[j].dir < 0 && c > A[j].top) || (A[j].dir > 0 && c < A[j].bot))) A[j].dead = b.T(i);
  }
int AoiLive(const int d, const datetime extT, const double ext)
  {
   for(int j = ArraySize(A) - 1; j >= 0; j--)
      if(A[j].dir == d && A[j].born <= extT && (A[j].dead == 0 || extT < A[j].dead) && A[j].bot - InpAoiTol <= ext && ext <= A[j].top + InpAoiTol) return j;
   return -1;
  }

//--- state -------------------------------------------------------------
RKBars E, S;                  // E = entry timeframe (chart), S = structure timeframe
BoxS   BE, BS;
int    g_trend15 = 0;
struct DirSt { int phase; double ext; long extI; int ntr; double prevSl; ulong ticket; double e, sl; };
DirSt  g_d[2];
int    g_sessDay = 0, g_sess = -1; bool g_sessOn = false, g_sessTraded = false; double g_refH = 0, g_refL = 0;
int    g_pdLab = 0; double g_pdh = 0, g_pdl = 0; bool g_hasPD = false;

bool RangeHL(const datetime nyFrom, const datetime nyTo, double &hi, double &lo, int &cnt)
  {
   MqlRates a[]; cnt = CopyRates(_Symbol, PERIOD_M1, SRV(nyFrom), SRV(nyTo) - 1, a);
   if(cnt <= 0) return false;
   hi = a[0].high; lo = a[0].low;
   for(int i = 1; i < cnt; i++) { hi = MathMax(hi, a[i].high); lo = MathMin(lo, a[i].low); }
   return true;
  }
datetime NYDate0(const datetime t) { datetime n = NY(t); return n - n % 86400; }     // NY midnight (NY clock)

void PrevDay(const datetime t)
  {
   datetime n = NY(t) - InpDayNY * 60; n -= n % 86400;                // label day (NY clock) of the 17:00-17:00 day containing t
   MqlDateTime x; TimeToStruct(n, x); int lab = x.year * 10000 + x.mon * 100 + x.day;
   if(lab == g_pdLab) return;
   g_pdLab = lab; g_hasPD = false; int cnt;
   for(int back = 1; back <= 7 && !g_hasPD; back++)
     {
      datetime s0 = n - back * 86400 + InpDayNY * 60;
      g_hasPD = RangeHL(s0, s0 + 86400, g_pdh, g_pdl, cnt);
     }
  }

// 1m entry base: last candle before the impulse that broke 1m structure (same logic as JeaFx)
void EntryBase(const int d, const long brk, double &top, double &bot)
  {
   bool bull = d > 0; long lo = MathMax(brk - InpZoneBack, E.First() + InpPiv); long p = -1;
   for(long q = brk - 2; q > lo; q--)
     {
      bool ok = true;
      for(long j = q - InpPiv; j <= q + InpPiv; j++) { if(bull && E.L(j) < E.L(q)) ok = false; if(!bull && E.H(j) > E.H(q)) ok = false; }
      if(ok) { p = q; break; }
     }
   if(p < 0) p = brk - 1;
   long k = p + 1;
   while(k < brk && (bull ? E.C(k) <= E.H(p) : E.C(k) >= E.L(p))) k++;
   long z = k - 1; top = E.H(z); bot = E.L(z);
  }

void StartScan(DirSt &s, const int d, const long i) { s.phase = 1; s.ext = d < 0 ? E.H(i) : E.L(i); s.extI = i; }

void Scan(DirSt &s, const int d, const long i)
  {
   if(d < 0 && E.H(i) > s.ext) { s.ext = E.H(i); s.extI = i; }
   if(d > 0 && E.L(i) < s.ext) { s.ext = E.L(i); s.extI = i; }
   if(s.ntr > 0 && ((d < 0 && s.ext <= s.prevSl) || (d > 0 && s.ext >= s.prevSl))) return;   // re-entry needs a NEW sweep extreme
   if(BE.evBar != i || BE.evKind != 2 || BE.evDir != d) return;                             // 1m CHoCH in the trade direction
   int a = AoiLive(d, E.T(s.extI), s.ext);
   if(a < 0) return;
   double zt, zb; EntryBase(d, i, zt, zb);
   double entry = d < 0 ? zb : zt;
   if((d < 0 && entry >= s.ext) || (d > 0 && entry <= s.ext)) return;
   PrevDay(E.T(i));
   double risk = MathAbs(entry - s.ext);
   double lvl = d < 0 ? g_pdl : g_pdh;
   double r2 = g_hasPD ? d * (lvl - entry) / risk : -1;
   double tp1 = 0, tp = 0; string tpi;
   if(r2 <= 0)        { tp = entry + d * InpRR1 * risk; tpi = "prev-day level not beyond entry -> all at 1:5"; }
   else if(InpVersion == 2) { tp = lvl; tpi = "all to prev-day level"; }
   else if(r2 <= InpRR1)   { tp = lvl; tpi = "prev-day level closer than 1:5 -> all there"; }
   else               { tp1 = entry + d * InpRR1 * risk; tp = lvl; tpi = "half at 1:5, half at prev-day level"; }
   string info = StringFormat("\"session\":\"%s\",\"sweep_ext\":%s,\"sweep_t\":\"%s\",\"ref_h\":%s,\"ref_l\":%s,\"aoi\":\"%s-%s\",\"pdh\":%s,\"pdl\":%s,\"tp_rule\":\"%s\",\"attempt\":%d",
                              g_sess == 0 ? "London" : "New York", DoubleToString(s.ext, _Digits), NYStr(E.T(s.extI)), DoubleToString(g_refH, _Digits), DoubleToString(g_refL, _Digits),
                              DoubleToString(A[a].bot, _Digits), DoubleToString(A[a].top, _Digits), DoubleToString(g_pdh, _Digits), DoubleToString(g_pdl, _Digits), tpi, s.ntr + 1);
   s_setups++;
   int k = RK_Pending(d, false, entry, s.ext, tp, 0, tp1, tp1 != 0 ? 0.5 : 0, 0, info, E.T(i));
   if(k < 0) return;
   RK_SetCancel(k, s.ext, d < 0 ? 1 : -1);                        // stop hit before the fill -> cancelled
   s.ticket = K[k].ticket; s.e = entry; s.sl = s.ext; s.phase = 2;
   if(K[k].state == 1) { s.phase = 3; s.ntr++; s.prevSl = s.sl; g_sessTraded = true; }
  }

bool TicketFilled(const ulong t) { if(PositionSelectByTicket(t)) return true; return HistorySelectByPosition(t) && HistoryDealsTotal() > 0; }

void DirStep(const int di, const long i)
  {
   int d = di == 0 ? -1 : 1;
   DirSt s = g_d[di];
   if(s.phase == 4) return;
   if(g_sessTraded && s.ntr == 0 && s.phase <= 1) { s.phase = 4; g_d[di] = s; return; }   // one direction per session
   if(s.phase == 0)
     {
      bool sw = d < 0 ? E.H(i) > g_refH : E.L(i) < g_refL;
      if(!sw) return;
      if(g_trend15 != d) { s.phase = 4; g_d[di] = s; return; }
      StartScan(s, d, i);
     }
   if(s.phase == 2)
     {
      int k = RK_Find(s.ticket);
      bool filled = (k >= 0 && K[k].state == 1) || (k < 0 && TicketFilled(s.ticket));
      if(filled) { s.phase = 3; s.ntr++; s.prevSl = s.sl; g_sessTraded = true; }
      else if(k < 0) StartScan(s, d, i);                        // cancelled (stop level hit first) -> scan again from this candle
      else { g_d[di] = s; return; }
     }
   if(s.phase == 3)
     {
      bool so = d < 0 ? E.H(i) >= s.sl : E.L(i) <= s.sl;
      double r5 = s.e + d * InpRR1 * MathAbs(s.e - s.sl);
      if(so) { if(s.ntr >= InpMaxTries) { s.phase = 4; g_d[di] = s; return; } StartScan(s, d, i); }
      else if(d < 0 ? E.L(i) <= r5 : E.H(i) >= r5) { s.phase = 4; g_d[di] = s; return; }
      else { g_d[di] = s; return; }
     }
   if(s.phase == 1) Scan(s, d, i);
   g_d[di] = s;
  }

void EndSession()
  {
   for(int di = 0; di < 2; di++)
     {
      if(g_d[di].phase == 2) { int k = RK_Find(g_d[di].ticket); if(k >= 0 && K[k].state == 0) RK_Cancel(k, "session end"); }
      g_d[di].phase = 4;
     }
   g_sessOn = false;
  }

void OnEntryBar(const long i, const bool live)
  {
   BoxUpdate(BE, E, i, InpPiv);
   if(!live) return;
   datetime t = E.T(i); int m = NYMin(t), day = NYDay(t);
   int sess = (m >= InpLonS && m < InpLonE) ? 0 : ((m >= InpNYS && m < InpNYE) ? 1 : -1);
   if(g_sessOn && (sess != g_sess || day != g_sessDay)) EndSession();
   if(sess < 0) return;
   if(!g_sessOn && (day != g_sessDay || sess != g_sess))
     {
      g_sessDay = day; g_sess = sess; g_sessOn = false; g_sessTraded = false;
      datetime d0 = NYDate0(t); int cnt = 0; bool ok;
      if(sess == 0) ok = RangeHL(d0 - 86400 + InpAsiaS * 60, d0 + InpAsiaE * 60 - 86400 + (InpAsiaE <= InpAsiaS ? 86400 : 0), g_refH, g_refL, cnt);
      else          ok = RangeHL(d0 + InpLonS * 60, d0 + InpLonE * 60, g_refH, g_refL, cnt);
      if(!ok || cnt < 30) return;
      g_sessOn = true;
      for(int di = 0; di < 2; di++) { g_d[di].phase = 0; g_d[di].ntr = 0; g_d[di].ticket = 0; g_d[di].prevSl = 0; }
     }
   if(!g_sessOn) return;
   DirStep(0, i); DirStep(1, i);
  }

void OnStructBar(const long i, const bool live)
  {
   BoxUpdate(BS, S, i, InpPiv);
   g_trend15 = BS.t;
   if(BS.evBar == i) AoiAdd(S, i, BS.evDir);
   AoiKill(S, i);
  }

int OnInit()
  {
   if(InpVersion < 1 || InpVersion > 2) { Print("Lewis: test version 1-2"); return INIT_PARAMETERS_INCORRECT; }
   if(PeriodSeconds(InpStructTF) <= PeriodSeconds((ENUM_TIMEFRAMES)_Period)) Print("Lewis: structure timeframe should be higher than the chart timeframe");
   BoxReset(BE); BoxReset(BS);
   E.Init((ENUM_TIMEFRAMES)_Period); S.Init(InpStructTF);
   S.Warm(2000); for(long i = S.First(); i <= S.Last(); i++) OnStructBar(i, false);
   E.Warm(6000); for(long i = E.First(); i <= E.Last(); i++) OnEntryBar(i, false);
   for(int di = 0; di < 2; di++) { g_d[di].phase = 4; g_d[di].ntr = 0; g_d[di].ticket = 0; }
   RK_Init("Lewis", InpVersion == 1 ? "15m box + sweep + 1m CHoCH, half 1:5 + PD level" : "15m box + sweep + 1m CHoCH, all to PD level");
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason) { RK_Deinit(); }
double OnTester() { return s_sumR; }
void OnTick()
  {
   RK_OnTick();
   int ae = E.Poll();
   if(ae > 0) for(long i = E.Last() - ae + 1; i <= E.Last(); i++) OnEntryBar(i, true);   // entry candles first (they use structure closed BEFORE them)
   int as = S.Poll();
   if(as > 0) for(long i = S.Last() - as + 1; i <= S.Last(); i++) OnStructBar(i, true);
   if(ae > 0) RK_Panel();
  }
//+------------------------------------------------------------------+
