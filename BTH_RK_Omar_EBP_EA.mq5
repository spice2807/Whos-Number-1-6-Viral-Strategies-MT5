//+------------------------------------------------------------------+
//|                      BTH_RK_Omar_EBP_EA.mq5                      |
//|                                              Backtest the Hype   |
//|  Omar Agag - "The 1H pattern Nobody Talks About" (NAqsFuVnup0)   |
//|  "Who's #1" ranking, 29 Nov 2026.                                |
//|  HIS RULES: liquidity = Asia range 18:00-00:00 NY + prior day    |
//|   high/low (CME day 18:00-17:00) · Engulfing Bar Play on the     |
//|   chart timeframe (his 1H): bearish = high above the prior bar's |
//|   high AND close below the prior bar's OPEN, bullish mirror ·    |
//|   EBP candle opens 9:00-12:00 NY · must come with a run on stops |
//|   (bull: EBP low below Asia low or prior-day low; bear mirror) · |
//|   entry = limit at 25% retracement of the EBP, next candle only  |
//|   · stop 2 ticks beyond the prior bar's low/high · target 2R,    |
//|   held until stop or target · first valid EBP of the day only.   |
//|  TEST VERSION: V1 25% entry (his words) · V2 50% entry.          |
//|  Timeframe = the chart / tester timeframe (his = H1).            |
//+------------------------------------------------------------------+
#property copyright "Backtest the Hype"
#property version   "1.00"
#property description "Omar Agag 1H Engulfing Bar Play. Coded by Backtest the Hype."

input group "TEST VERSION - change only this"
input int InpVersion = 1;            // Test version: 1 = 25% entry (his words) · 2 = 50% entry

#include "BTH_RK_Common.mqh"

input group "Strategy (optional)"
input int    InpFirstNY     = 540;   // First EBP candle open (NY minutes, 9:00)
input int    InpLastNY      = 720;   // Last EBP candle open (NY minutes, 12:00 = his Fri 7 Nov trade)
input double InpEntryFib    = 0;     // Entry retracement of the EBP range from its close side (0 = version: V1 0.25, V2 0.50)
input double InpRR          = 2.0;   // Target in R
input double InpSlBuffer    = 0.5;   // Stop buffer beyond the prior bar (price units; 0.5 = 2 NQ ticks)
input bool   InpUseAsia     = true;  // Pool: Asia range
input bool   InpUsePrevDay  = true;  // Pool: prior day high / low
input int    InpDayStartNY  = 1080;  // Trading day starts (NY minutes, 18:00 = CME)
input int    InpAsiaStartNY = 1080;  // Asia range start (NY minutes, 18:00)
input int    InpAsiaEndNY   = 0;     // Asia range end (NY minutes, 00:00)
input bool   InpOnePerDay   = true;  // First valid EBP of the day only (his words)

RKBars B;
int    g_doneDay = 0, g_poolDay = 0;
double g_ah = 0, g_al = 0, g_pdh = 0, g_pdl = 0;
bool   g_hasAsia = false, g_hasPrev = false;

double Fib() { return InpEntryFib > 0 ? InpEntryFib : (InpVersion == 2 ? 0.50 : 0.25); }

// NY time (as datetime) of the start of the trading day that contains server time t
datetime DayStartNY(const datetime t)
  {
   datetime ny = NY(t);
   int shift = (1440 - InpDayStartNY) * 60;
   datetime lab = ny + shift; lab -= lab % 86400;
   return lab - shift;
  }
int DayLabel(const datetime t) { datetime d = DayStartNY(t) + (1440 - InpDayStartNY) * 60; MqlDateTime x; TimeToStruct(d, x); return x.year * 10000 + x.mon * 100 + x.day; }

bool RangeHL(const datetime nyFrom, const datetime nyTo, double &hi, double &lo)
  {
   MqlRates a[];
   int got = CopyRates(_Symbol, PERIOD_M1, SRV(nyFrom), SRV(nyTo) - 1, a);
   if(got <= 0) return false;
   hi = a[0].high; lo = a[0].low;
   for(int i = 1; i < got; i++) { hi = MathMax(hi, a[i].high); lo = MathMin(lo, a[i].low); }
   return true;
  }

void Pools(const datetime t)
  {
   int lab = DayLabel(t);
   if(lab == g_poolDay) return;
   g_poolDay = lab;
   datetime ds = DayStartNY(t);
   datetime as = ds + ((InpAsiaStartNY - InpDayStartNY + 1440) % 1440) * 60;
   int alen = (InpAsiaEndNY - InpAsiaStartNY + 1440) % 1440; if(alen == 0) alen = 1440;
   g_hasAsia = RangeHL(as, as + alen * 60, g_ah, g_al);
   g_hasPrev = false;
   for(int back = 1; back <= 7 && !g_hasPrev; back++)
      g_hasPrev = RangeHL(ds - back * 86400, ds - (back - 1) * 86400, g_pdh, g_pdl);
  }

void OnBar(const long i)
  {
   if(!B.Has(i - 1)) return;
   datetime t = B.T(i);
   if(B.T(i - 1) != t - PeriodSeconds((ENUM_TIMEFRAMES)_Period)) return;      // prior bar must be the candle right before
   int m = NYMin(t);
   if(m < InpFirstNY || m > InpLastNY) return;
   int lab = DayLabel(t);
   if(InpOnePerDay && g_doneDay == lab) return;
   Pools(t);
   if(!g_hasAsia || !g_hasPrev) return;
   double o = B.O(i), h = B.H(i), l = B.L(i), c = B.C(i), po = B.O(i - 1), ph = B.H(i - 1), pl = B.L(i - 1);
   bool bull = l < pl && c > po, bear = h > ph && c < po;
   int side = 0;
   if(bull && ((InpUseAsia && l < g_al) || (InpUsePrevDay && l < g_pdl))) side = 1;
   else if(bear && ((InpUseAsia && h > g_ah) || (InpUsePrevDay && h > g_pdh))) side = -1;
   if(side == 0) return;
   s_setups++; g_doneDay = lab;
   double rng = h - l;
   double entry = side > 0 ? h - Fib() * rng : l + Fib() * rng;
   double sl = side > 0 ? pl - InpSlBuffer : ph + InpSlBuffer;
   if(side * (entry - sl) <= 0) { s_skipped++; return; }
   string info = StringFormat("\"ebp\":\"%s\",\"ebp_h\":%s,\"ebp_l\":%s,\"prior_h\":%s,\"prior_l\":%s,\"asia_h\":%s,\"asia_l\":%s,\"pdh\":%s,\"pdl\":%s",
                              NYStr(t), DoubleToString(h, _Digits), DoubleToString(l, _Digits), DoubleToString(ph, _Digits), DoubleToString(pl, _Digits),
                              DoubleToString(g_ah, _Digits), DoubleToString(g_al, _Digits), DoubleToString(g_pdh, _Digits), DoubleToString(g_pdl, _Digits));
   // limit valid during the NEXT candle only ("must hit on the next candle")
   RK_Pending(side, false, entry, sl, 0, InpRR, 0, 0, t + 2 * PeriodSeconds((ENUM_TIMEFRAMES)_Period), info, t);
  }

int OnInit()
  {
   if(InpVersion < 1 || InpVersion > 2) { Print("Omar: test version 1-2"); return INIT_PARAMETERS_INCORRECT; }
   B.Init((ENUM_TIMEFRAMES)_Period); B.Warm(5);
   RK_Init("Omar", StringFormat("EBP %d%% entry, %.0fR", (int)MathRound(Fib() * 100), InpRR));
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
