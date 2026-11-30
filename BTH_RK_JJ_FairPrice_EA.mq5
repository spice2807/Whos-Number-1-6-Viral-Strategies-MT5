//+------------------------------------------------------------------+
//|                    BTH_RK_JJ_FairPrice_EA.mq5                    |
//|                                              Backtest the Hype   |
//|  JJ Simon - "My $1,300,000 Trading Strategy (Explained in 10     |
//|  Minutes)" (UVKVSWKFlvo) + "Copy My News Trading Strategy"       |
//|  (8lbkj0PF1uM). "Who's #1" ranking, 29 Nov 2026.                 |
//|  HIS RULES (NQ, 1-minute chart, New York time):                  |
//|   FAIR PRICE = open of the 9:30 candle. NEWS DAY (red-folder USD |
//|   8:30 release) = close of the 8:29 candle, all morning; reversion|
//|   only, no continuation, trades held through the 9:30 open.      |
//|   INFLUX: the open candle must be bigger than most candles before |
//|   it (80th percentile of the last 60), else no trades that day.  |
//|   CONTINUATION (first 15 min): trade the open candle's colour at |
//|   its close; doji open -> first candle that closes beyond it;    |
//|   body > 25 pts -> stop 50 / target 76, else 25 / 38.            |
//|   REVERSION (until 11:00): above fair price shorts only, below   |
//|   longs only, entry = close of the candle that breaks the latest |
//|   swing (2 left / 1 right) - stop 25 / target 38. Re-enter on    |
//|   every new break, one trade at a time. Flat at 16:00.           |
//|  TEST VERSION: V1 stop 25 / target 38 · V2 reversion target =    |
//|   the fair price ("sometimes I target more").                    |
//|  Timeframe = the chart / tester timeframe (his = M1).            |
//+------------------------------------------------------------------+
#property copyright "Backtest the Hype"
#property version   "1.00"
#property description "JJ Simon fair-price open + news reversion. Coded by Backtest the Hype."

input group "TEST VERSION - change only this"
input int InpVersion = 1;            // Test version: 1 = 25/38 · 2 = reversion target = fair price

#include "BTH_RK_Common.mqh"
#include "BTH_RK_NewsUSD.mqh"

input group "Strategy (optional)"
input int    InpOpenNY     = 570;    // Open candle (NY minutes, 9:30)
input int    InpNewsNY     = 510;    // News candle (NY minutes, 8:30)
input bool   InpNews       = true;   // Use the red-folder USD 8:30 news days (built-in list + extra dates)
input string InpNewsExtra  = "";     // Extra news dates, comma separated (yyyy.mm.dd)
input bool   InpNewsCont   = false;  // News days: also trade continuation (he says expected news = reversion only)
input bool   InpBEAtOpen   = false;  // News days: move a pre-open trade to break-even at 9:30 (he held through it)
input int    InpInfluxBars = 60;     // Influx filter: candles before the open
input double InpInfluxPct  = 80;     // Influx filter: open candle range must beat this percentile
input double InpDojiPct    = 10;     // Doji open: body below this % of the range
input int    InpContBars   = 15;     // Continuation window (candles from the open)
input double InpBigBody    = 25;     // Trigger body above this -> wide stop/target
input double InpSL         = 25;     // Stop (points)
input double InpTP         = 38;     // Target (points)
input double InpSLWide     = 50;     // Wide stop (points, big trigger candle)
input double InpTPWide     = 76;     // Wide target (points, big trigger candle)
input int    InpPivL       = 2;      // Swing: candles left
input int    InpPivR       = 1;      // Swing: candles right
input int    InpLastEntryNY = 660;   // No new entries from (NY minutes, 11:00)
input int    InpFlatNY     = 960;    // Close everything (NY minutes, 16:00)

RKBars B;
int    g_news[]; int g_nNews = 0;
int    g_day = 0; long g_d0 = -1, g_io = -1, g_i830 = -1;
bool   g_isNews = false, g_skip = false, g_over = false, g_contDone = false;
int    g_contDir = 0; double g_fp = 0;
long   g_lastSH = -1, g_lastSL = -1;
long   g_usedSH[], g_usedSL[];
int    g_posKind = 0;                 // 1 = continuation, 2 = reversion (for the log)

bool Used(long &a[], const long v) { for(int i = 0; i < ArraySize(a); i++) if(a[i] == v) return true; return false; }
void Use(long &a[], const long v) { if(Used(a, v)) return; int n = ArraySize(a); ArrayResize(a, n + 1); a[n] = v; }

void AddDates(const string s)
  {
   string p[]; int n = StringSplit(s, ',', p);
   for(int i = 0; i < n; i++)
     {
      string x = p[i]; StringTrimLeft(x); StringTrimRight(x);
      if(StringLen(x) < 10) continue;
      int v = (int)StringToInteger(StringSubstr(x, 0, 4)) * 10000 + (int)StringToInteger(StringSubstr(x, 5, 2)) * 100 + (int)StringToInteger(StringSubstr(x, 8, 2));
      ArrayResize(g_news, g_nNews + 1); g_news[g_nNews++] = v;
     }
  }
bool IsNews(const int day) { if(!InpNews) return false; for(int i = 0; i < g_nNews; i++) if(g_news[i] == day) return true; return false; }

double Pctl(double &v[], const double q)
  {
   int n = ArraySize(v); if(n == 0) return 0;
   ArraySort(v);
   double pos = q / 100.0 * (n - 1); int lo = (int)MathFloor(pos); int hi = MathMin(lo + 1, n - 1);
   return v[lo] + (pos - lo) * (v[hi] - v[lo]);
  }

bool HasPos() { return RK_Count() > 0; }

void Enter(const int d, const double stopPts, const double tpPts, const double tpAbs, const int kind, const long i, const string why)
  {
   string info = StringFormat("\"kind\":\"%s\",\"why\":\"%s\",\"fair_price\":%s,\"news\":%s,\"bar\":\"%s\"",
                              kind == 1 ? "continuation" : "reversion", why, DoubleToString(g_fp, _Digits), g_isNews ? "true" : "false", NYStr(B.T(i)));
   s_setups++;
   int k;
   if(tpAbs != 0) k = RK_Market(d, 0, tpAbs, 0, 0, stopPts, 0, 0, info, B.T(i));
   else           k = RK_Market(d, 0, 0, 0, 0, stopPts, tpPts / stopPts, 0, info, B.T(i));
   if(k >= 0) { g_posKind = kind; K[k].tag = NYMin(B.T(i)) < InpOpenNY ? 1 : 0; }
  }

void OnBar(const long i)
  {
   datetime t = B.T(i);
   int day = NYDay(t), tm = NYMin(t);
   if(day != g_day)
     {
      g_day = day; g_d0 = i; g_io = -1; g_i830 = -1; g_isNews = IsNews(day); g_skip = false; g_over = false; g_contDone = false;
      g_lastSH = g_lastSL = -1; ArrayResize(g_usedSH, 0); ArrayResize(g_usedSL, 0);
     }
   // flat at 16:00 (also for a trade still open from the morning)
   if(tm >= InpFlatNY && HasPos()) { for(int k = ArraySize(K) - 1; k >= 0; k--) RK_Close(k, "16:00 flat"); }
   if(g_over || g_skip) return;
   if(tm == InpNewsNY) g_i830 = i;
   // the open candle
   if(g_io < 0)
     {
      bool newsOpen = g_isNews && tm == InpNewsNY;
      bool normOpen = !g_isNews && tm == InpOpenNY;
      if(!newsOpen && !normOpen) return;
      if(!B.Has(i - InpInfluxBars) || i - 1 < g_d0) { g_skip = true; return; }
      if(normOpen)
        {
         double r[]; ArrayResize(r, InpInfluxBars);
         for(int j = 0; j < InpInfluxBars; j++) r[j] = B.H(i - InpInfluxBars + j) - B.L(i - InpInfluxBars + j);
         if(B.H(i) - B.L(i) <= Pctl(r, InpInfluxPct)) { g_skip = true; return; }
        }
      g_io = i;
      g_fp = g_isNews ? B.C(i - 1) : B.O(i);
      g_contDone = g_isNews && !InpNewsCont;
      double body0 = B.C(i) - B.O(i), rng0 = B.H(i) - B.L(i);
      g_contDir = MathAbs(body0) < InpDojiPct / 100.0 * rng0 ? 0 : (body0 > 0 ? 1 : -1);
     }
   // swing confirmed on this candle (2 left / 1 right, inside today's candles)
   long p = i - InpPivR;
   if(p - InpPivL >= g_d0)
     {
      bool sh = true, sl = true;
      for(long j = p - InpPivL; j < p; j++) { if(B.H(j) > B.H(p)) sh = false; if(B.L(j) < B.L(p)) sl = false; }
      for(long j = p + 1; j <= i; j++) { if(B.H(j) >= B.H(p)) sh = false; if(B.L(j) <= B.L(p)) sl = false; }
      if(sh) g_lastSH = p;
      if(sl) g_lastSL = p;
     }
   // news day: optional break-even at the 9:30 open for a pre-open trade
   if(InpBEAtOpen && g_isNews && tm == InpOpenNY)
      for(int k = 0; k < ArraySize(K); k++) if(K[k].state == 1 && K[k].tag == 1 && !K[k].be) RK_SetStop(k, K[k].entry, true);
   if(tm >= InpLastEntryNY) { if(!HasPos()) g_over = true; return; }
   if(HasPos()) return;
   double c = B.C(i), o = B.O(i);
   // continuation
   if(!g_contDone && i - g_io <= InpContBars - 1)
     {
      int d = (g_contDir != 0 && i == g_io) ? g_contDir : 0;
      if(g_contDir == 0 && i > g_io) d = c > B.H(g_io) ? 1 : (c < B.L(g_io) ? -1 : 0);
      if(d != 0)
        {
         bool big = MathAbs(c - o) > InpBigBody;
         Enter(d, big ? InpSLWide : InpSL, big ? InpTPWide : InpTP, 0, 1, i, g_contDir != 0 ? "open candle colour" : "close beyond the doji open");
         g_contDone = true; return;
        }
      if(g_contDir != 0) g_contDone = true;
     }
   if(i == g_io && !g_isNews) return;
   // reversion toward the fair price
   int d = 0; long lv = -1;
   if(c > g_fp && g_lastSL >= 0 && !Used(g_usedSL, g_lastSL) && c < B.L(g_lastSL)) { d = -1; lv = g_lastSL; Use(g_usedSL, g_lastSL); }
   else if(c < g_fp && g_lastSH >= 0 && !Used(g_usedSH, g_lastSH) && c > B.H(g_lastSH)) { d = 1; lv = g_lastSH; Use(g_usedSH, g_lastSH); }
   else
     {
      if(g_lastSL >= 0 && c < B.L(g_lastSL)) Use(g_usedSL, g_lastSL);
      if(g_lastSH >= 0 && c > B.H(g_lastSH)) Use(g_usedSH, g_lastSH);
      return;
     }
   double tpAbs = 0;
   if(InpVersion == 2 && d * (g_fp - c) > InpTP) tpAbs = g_fp;
   Enter(d, InpSL, InpTP, tpAbs, 2, i, d < 0 ? "break of swing low above fair price" : "break of swing high below fair price");
  }

int OnInit()
  {
   if(InpVersion < 1 || InpVersion > 2) { Print("JJ: test version 1-2"); return INIT_PARAMETERS_INCORRECT; }
   AddDates(RK_NEWS_USD_0830); AddDates(InpNewsExtra);
   B.Init((ENUM_TIMEFRAMES)_Period); B.Warm(5);
   RK_Init("JJ", InpVersion == 1 ? "fair price, 25/38" : "fair price, reversion TP = fair price");
   PrintFormat("JJ: %d news dates loaded", g_nNews);
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason) { RK_Deinit(); }
double OnTester() { return s_sumR; }
void OnTick()
  {
   RK_OnTick();
   int add = B.Poll();
   if(add > 0) { for(long i = B.Last() - add + 1; i <= B.Last(); i++) OnBar(i); RK_Panel(); }
  }
//+------------------------------------------------------------------+
