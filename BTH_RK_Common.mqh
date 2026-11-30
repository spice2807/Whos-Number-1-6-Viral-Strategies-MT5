//+------------------------------------------------------------------+
//| BTH_RK_Common.mqh - Backtest the Hype "Who's #1" ranking engine  |
//| Shared by the 6 ranking EAs (JeaFx, Lewis Kelly, JJ Simon, Omar  |
//| Agag, Nitro Trades, The Moving Average) - 29 Nov 2026.           |
//|  - New York time helpers (server time minus InpServerMinusNY)    |
//|  - closed-bar feeds for ANY timeframe (RKBars)                   |
//|  - multi-trade book (hedging account): market / limit / stop     |
//|    entries, partial close at TP1, final target, expiry, cancel   |
//|    level, R book-keeping (1R = money at risk incl. lot rounding) |
//|  - trades CSV + summary CSV + trades JSON in Common\Files, same  |
//|    columns for every EA                                          |
//|  - results panel (live / visual tester)                          |
//| Include AFTER the EA's own "TEST VERSION" input (InpVersion).    |
//+------------------------------------------------------------------+
#property copyright "Backtest the Hype"
#include <Trade/Trade.mqh>

input group "Account, time & log (optional)"
input double InpRiskUSD       = 1000.0;   // Risk per trade (account currency) = 1R
input int    InpServerMinusNY = 7;        // Server time minus New York time (IC Markets / Fusion = 7 all year)
input int    InpMaxOpen       = 10;       // Max trades open at the same time (the strategy decides; this is only a safety cap)
input bool   InpDraw          = true;     // Results panel (live / visual tester)
input bool   InpLogCSV        = true;     // Trades CSV + summary CSV + trades JSON (Common\Files)
input ulong  InpMagic         = 26112901; // Magic number

CTrade   RK;
string   RK_EA = "EA", RK_RULE = "";
bool     RK_draw = false;
datetime RK_first = 0;
ENUM_TIMEFRAMES RK_tf = PERIOD_M1;

//--- New York time --------------------------------------------------
datetime NY(const datetime t)    { return t - (datetime)(InpServerMinusNY * 3600); }
datetime SRV(const datetime ny)  { return ny + (datetime)(InpServerMinusNY * 3600); }
int      NYMin(const datetime t) { MqlDateTime d; TimeToStruct(NY(t), d); return d.hour * 60 + d.min; }
int      NYDay(const datetime t) { MqlDateTime d; TimeToStruct(NY(t), d); return d.year * 10000 + d.mon * 100 + d.day; }
int      NYDow(const datetime t) { MqlDateTime d; TimeToStruct(NY(t), d); return d.day_of_week; }
datetime NYMidnight(const datetime t) { datetime n = NY(t); return SRV(n - n % 86400); }     // server time of 00:00 NY that day
string   NYStr(const datetime t) { return TimeToString(NY(t), TIME_DATE | TIME_MINUTES); }
double   TickSz()                { double t = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE); return t > 0 ? t : _Point; }
double   Np(const double p)      { return NormalizeDouble(p, _Digits); }

//--- closed-bar feed for one timeframe -------------------------------
#define RK_KEEP 40000
class RKBars
  {
public:
   ENUM_TIMEFRAMES tf;
   datetime t[];
   double   o[], h[], l[], c[];
   long     base;
   int      n;
   datetime lastOpen;
   void     Init(const ENUM_TIMEFRAMES p) { tf = p; base = 0; n = 0; lastOpen = 0; ArrayResize(t, 0); ArrayResize(o, 0); ArrayResize(h, 0); ArrayResize(l, 0); ArrayResize(c, 0); }
   long     Last()  { return base + n - 1; }
   long     First() { return base; }
   bool     Has(const long i) { return i >= base && i < base + n; }
   double   O(const long i) { return o[(int)(i - base)]; }
   double   H(const long i) { return h[(int)(i - base)]; }
   double   L(const long i) { return l[(int)(i - base)]; }
   double   C(const long i) { return c[(int)(i - base)]; }
   datetime T(const long i) { return t[(int)(i - base)]; }
   datetime TClose(const long i) { return t[(int)(i - base)] + PeriodSeconds(tf); }
   void     Push(const MqlRates &r)
     {
      if(n >= 2 * RK_KEEP)
        {
         int drop = n - RK_KEEP;
         for(int i = 0; i < RK_KEEP; i++) { t[i] = t[i + drop]; o[i] = o[i + drop]; h[i] = h[i + drop]; l[i] = l[i + drop]; c[i] = c[i + drop]; }
         n = RK_KEEP; base += drop;
        }
      if(ArraySize(t) <= n)
        {
         int sz = n + 1024;
         ArrayResize(t, sz); ArrayResize(o, sz); ArrayResize(h, sz); ArrayResize(l, sz); ArrayResize(c, sz);
        }
      t[n] = r.time; o[n] = r.open; h[n] = r.high; l[n] = r.low; c[n] = r.close; n++;
     }
   int      Warm(const int count)
     {
      MqlRates a[]; ArraySetAsSeries(a, false);
      int got = CopyRates(_Symbol, tf, 1, count, a);
      for(int i = 0; i < got; i++) Push(a[i]);
      lastOpen = iTime(_Symbol, tf, 0);
      return got;
     }
   // appends every bar closed since the last call; returns how many (0 = nothing new)
   int      Poll()
     {
      datetime t0 = iTime(_Symbol, tf, 0);
      if(t0 == 0 || t0 == lastOpen) return 0;
      lastOpen = t0;
      MqlRates a[]; ArraySetAsSeries(a, false);
      int got;
      if(n == 0) got = CopyRates(_Symbol, tf, 1, 1, a);
      else       got = CopyRates(_Symbol, tf, t[n - 1] + 1, t0 - 1, a);
      int add = 0;
      for(int i = 0; i < got; i++)
         if(a[i].time < t0 && (n == 0 || a[i].time > t[n - 1])) { Push(a[i]); add++; }
      return add;
     }
  };

//--- sizing ---------------------------------------------------------
double RK_Step() { double s = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP); return s > 0 ? s : 0.01; }
double RK_NormLots(double lots)
  {
   double step = RK_Step(), mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   lots = MathFloor(lots / step + 1e-9) * step;
   if(lots < mn) return 0;
   if(lots > mx) lots = mx;
   return NormalizeDouble(lots, 8);
  }
double RK_MoneyPerLot(const double dist)
  {
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE), ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tv <= 0 || ts <= 0) return 0;
   return dist / ts * tv;
  }

//--- trade book -----------------------------------------------------
struct RKTrade
  {
   int      id, dir, state;            // state 0 = pending order, 1 = open position
   ulong    ticket;                    // order ticket = position ticket (hedging)
   datetime setupT, placedT, expT, entT, tp1T;
   double   entry, stop, tp, tp1, frac1, lots, riskPts, riskMoney, best;
   double   cancelLvl; int cancelDir;  // pending: cancel when price reaches cancelLvl (+1 = from below, -1 = from above)
   double   stopPts, rrTP, rrTP1;      // market entries anchored to the fill (0 = absolute levels)
   bool     tp1Done, be;
   int      tag;                       // free use by the EA (e.g. session id)
   string   info, why;
  };
RKTrade K[];
int     RK_nextId = 0;
string  g_json[];

int    s_T = 0, s_W = 0, s_consec = 0, s_maxConsec = 0, s_skipped = 0, s_setups = 0, s_cancelled = 0, s_tp1 = 0, s_tp1Stop = 0;
double s_sumR = 0, s_sumGross = 0, s_gW = 0, s_gL = 0, s_eq = 0, s_peak = 0, s_dd = 0, s_costR = 0;
int    y_T[12]; double y_R[12];          // 2018 .. 2029

int RK_Count(const int state = -1)
  {
   int k = 0;
   for(int i = 0; i < ArraySize(K); i++) if(state < 0 || K[i].state == state) k++;
   return k;
  }
int RK_Find(const ulong ticket) { for(int i = 0; i < ArraySize(K); i++) if(K[i].ticket == ticket) return i; return -1; }

int RK_New(const int dir, const string info, const datetime setupT)
  {
   int k = ArraySize(K); ArrayResize(K, k + 1);
   K[k].id = ++RK_nextId; K[k].dir = dir; K[k].state = 0; K[k].ticket = 0; K[k].setupT = setupT; K[k].placedT = TimeCurrent();
   K[k].expT = 0; K[k].entT = 0; K[k].tp1T = 0; K[k].entry = 0; K[k].stop = 0; K[k].tp = 0; K[k].tp1 = 0; K[k].frac1 = 0; K[k].lots = 0;
   K[k].riskPts = 0; K[k].riskMoney = 0; K[k].best = 0; K[k].cancelLvl = 0; K[k].cancelDir = 0; K[k].stopPts = 0;
   K[k].rrTP = 0; K[k].rrTP1 = 0; K[k].tp1Done = false; K[k].be = false; K[k].tag = 0; K[k].info = info; K[k].why = "";
   return k;
  }
void RK_Drop(const int k)
  {
   int n = ArraySize(K);
   for(int i = k; i < n - 1; i++) K[i] = K[i + 1];
   ArrayResize(K, n - 1);
  }

// position opened: read the real fill, anchor R-based levels to it, set SL/TP
void RK_OnFill(const int k)
  {
   if(!PositionSelectByTicket(K[k].ticket)) return;
   K[k].state = 1;
   K[k].entry = PositionGetDouble(POSITION_PRICE_OPEN);
   K[k].lots  = PositionGetDouble(POSITION_VOLUME);
   K[k].entT  = (datetime)PositionGetInteger(POSITION_TIME);
   int d = K[k].dir;
   if(K[k].stopPts > 0) K[k].stop = Np(K[k].entry - d * K[k].stopPts);
   K[k].riskPts = MathAbs(K[k].entry - K[k].stop);
   if(K[k].rrTP  > 0) K[k].tp  = Np(K[k].entry + d * K[k].rrTP  * K[k].riskPts);
   if(K[k].rrTP1 > 0) K[k].tp1 = Np(K[k].entry + d * K[k].rrTP1 * K[k].riskPts);
   K[k].riskMoney = K[k].lots * RK_MoneyPerLot(K[k].riskPts);
   K[k].best = K[k].entry;
   double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
   if(MathAbs(sl - K[k].stop) > _Point / 2 || MathAbs(tp - K[k].tp) > _Point / 2)
      if(!RK.PositionModify(K[k].ticket, K[k].stop, K[k].tp) || RK.ResultRetcode() != TRADE_RETCODE_DONE)
        {
         // stop/target on the wrong side already (gap) - leave the position closed at once and log it
         K[k].why = "levels invalid at fill - closed"; RK.PositionClose(K[k].ticket);
        }
  }

// Market entry. stop/tp/tp1 absolute prices, or stopPts > 0 (stop distance from the fill) with rrTP / rrTP1 in R (0 = none).
int RK_Market(const int dir, const double stop, const double tp, const double tp1, const double frac1,
              const double stopPts, const double rrTP, const double rrTP1, const string info, const datetime setupT)
  {
   if(RK_Count() >= InpMaxOpen) { s_skipped++; return -1; }
   MqlTick tk; if(!SymbolInfoTick(_Symbol, tk)) { s_skipped++; return -1; }
   double px = dir > 0 ? tk.ask : tk.bid;
   double st = stopPts > 0 ? px - dir * stopPts : stop;
   double rp = dir * (px - st);
   if(rp <= TickSz()) { s_skipped++; return -1; }
   double mpl = RK_MoneyPerLot(rp); if(mpl <= 0) { s_skipped++; return -1; }
   double lots = RK_NormLots(InpRiskUSD / mpl);
   if(lots <= 0) { s_skipped++; return -1; }
   double tpx = rrTP > 0 ? px + dir * rrTP * rp : tp;
   if(tpx != 0 && dir * (tpx - px) <= 0) { s_skipped++; return -1; }
   bool ok = dir > 0 ? RK.Buy(lots, _Symbol, 0, Np(st), tpx != 0 ? Np(tpx) : 0, RK_EA) : RK.Sell(lots, _Symbol, 0, Np(st), tpx != 0 ? Np(tpx) : 0, RK_EA);
   if(!ok || RK.ResultRetcode() != TRADE_RETCODE_DONE) { s_skipped++; return -1; }
   int k = RK_New(dir, info, setupT);
   K[k].ticket = RK.ResultOrder(); K[k].stop = Np(st); K[k].tp = tpx != 0 ? Np(tpx) : 0; K[k].tp1 = tp1; K[k].frac1 = frac1;
   K[k].stopPts = stopPts; K[k].rrTP = rrTP; K[k].rrTP1 = rrTP1;
   if(PositionSelectByTicket(K[k].ticket)) RK_OnFill(k);
   return k;
  }

// Pending entry (limit or stop) at price. If the market is already through the price, enters at market
// (better price than the limit / the stop level is already traded). expT = 0 -> no expiry.
// rrTP > 0: final target = rrTP x risk from the actual fill (else tp = absolute level, 0 = none).
int RK_Pending(const int dir, const bool isStop, const double price, const double stop, const double tp, const double rrTP,
               const double tp1, const double frac1, const datetime expT, const string info, const datetime setupT)
  {
   if(RK_Count() >= InpMaxOpen) { s_skipped++; return -1; }
   MqlTick tk; if(!SymbolInfoTick(_Symbol, tk)) { s_skipped++; return -1; }
   double p = Np(price), sl = Np(stop);
   double rp = dir * (p - sl);
   if(rp <= TickSz()) { s_skipped++; return -1; }
   double tpx = rrTP > 0 ? Np(p + dir * rrTP * rp) : (tp != 0 ? Np(tp) : 0);
   double mkt = dir > 0 ? tk.ask : tk.bid;
   bool through = isStop ? (dir * (mkt - p) >= 0) : (dir * (p - mkt) >= 0);
   if(through)
     {
      if(dir * (mkt - sl) <= TickSz() || (rrTP <= 0 && tpx != 0 && dir * (tpx - mkt) <= 0)) { s_skipped++; return -1; }
      int km = RK_Market(dir, sl, rrTP > 0 ? 0 : tpx, tp1, frac1, 0, 0, 0, info, setupT);
      if(km >= 0 && rrTP > 0) { K[km].rrTP = rrTP; RK_OnFill(km); }
      return km;
     }
   double mpl = RK_MoneyPerLot(rp); if(mpl <= 0) { s_skipped++; return -1; }
   double lots = RK_NormLots(InpRiskUSD / mpl); if(lots <= 0) { s_skipped++; return -1; }
   bool ok;
   if(dir > 0) ok = isStop ? RK.BuyStop(lots, p, _Symbol, sl, tpx, ORDER_TIME_GTC, 0, RK_EA) : RK.BuyLimit(lots, p, _Symbol, sl, tpx, ORDER_TIME_GTC, 0, RK_EA);
   else        ok = isStop ? RK.SellStop(lots, p, _Symbol, sl, tpx, ORDER_TIME_GTC, 0, RK_EA) : RK.SellLimit(lots, p, _Symbol, sl, tpx, ORDER_TIME_GTC, 0, RK_EA);
   if(!ok || RK.ResultOrder() == 0) { s_skipped++; return -1; }
   int k = RK_New(dir, info, setupT);
   K[k].ticket = RK.ResultOrder(); K[k].entry = p; K[k].stop = sl; K[k].tp = tpx; K[k].tp1 = tp1; K[k].frac1 = frac1; K[k].expT = expT;
   K[k].rrTP = rrTP;
   return k;
  }

void RK_SetCancel(const int k, const double lvl, const int fromDir) { if(k >= 0) { K[k].cancelLvl = lvl; K[k].cancelDir = fromDir; } }

void RK_Cancel(const int k, const string why)
  {
   if(k < 0 || k >= ArraySize(K) || K[k].state != 0) return;
   if(OrderSelect(K[k].ticket)) RK.OrderDelete(K[k].ticket);
   s_cancelled++;
   RK_Drop(k);
  }
void RK_Close(const int k, const string why)
  {
   if(k < 0 || k >= ArraySize(K)) return;
   if(K[k].state == 0) { RK_Cancel(k, why); return; }
   K[k].why = why;
   if(PositionSelectByTicket(K[k].ticket)) RK.PositionClose(K[k].ticket);
  }
void RK_SetStop(const int k, const double sl, const bool isBE)
  {
   if(k < 0 || K[k].state != 1 || !PositionSelectByTicket(K[k].ticket)) return;
   if(RK.PositionModify(K[k].ticket, Np(sl), PositionGetDouble(POSITION_TP))) { K[k].stop = Np(sl); if(isBE) K[k].be = true; }
  }
void RK_SetTarget(const int k, const double tp)
  {
   if(k < 0 || K[k].state != 1 || !PositionSelectByTicket(K[k].ticket)) return;
   if(RK.PositionModify(K[k].ticket, PositionGetDouble(POSITION_SL), tp != 0 ? Np(tp) : 0)) K[k].tp = tp != 0 ? Np(tp) : 0;
  }

//--- logs -----------------------------------------------------------
string RK_FBase() { return "BTH_W16_RK_" + RK_EA + "_V" + IntegerToString(InpVersion) + "_" + _Symbol; }
void RK_CsvInit()
  {
   if(!InpLogCSV) return;
   int h = FileOpen(RK_FBase() + "_trades.csv", FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ',');
   if(h == INVALID_HANDLE) return;
   FileWrite(h, "trade", "dir", "setup_ny", "entry_ny", "entry", "stop", "target", "lots", "risk_pts", "exit_ny", "exit", "reason",
             "net_profit", "net_R", "gross_R", "max_R", "tp_level_reached", "stop_after_tp1", "bars_held", "info");
   FileClose(h);
  }

void RK_Finish(const int k)
  {
   double profit = 0, gross = 0, exP = 0; datetime exT = TimeCurrent(); long reason = -1; double entry = K[k].entry;
   if(HistorySelectByPosition(K[k].ticket))
      for(int i = 0; i < HistoryDealsTotal(); i++)
        {
         ulong d = HistoryDealGetTicket(i);
         profit += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_FEE);
         long e = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(e == DEAL_ENTRY_IN && K[k].state == 0)
           {
            // filled and closed between two ticks: take the real fill
            entry = HistoryDealGetDouble(d, DEAL_PRICE); K[k].lots = HistoryDealGetDouble(d, DEAL_VOLUME);
            K[k].entT = (datetime)HistoryDealGetInteger(d, DEAL_TIME); K[k].entry = entry;
            K[k].riskPts = MathAbs(entry - K[k].stop); K[k].riskMoney = K[k].lots * RK_MoneyPerLot(K[k].riskPts); K[k].best = entry;
           }
         if(e == DEAL_ENTRY_OUT || e == DEAL_ENTRY_OUT_BY)
           {
            double px = HistoryDealGetDouble(d, DEAL_PRICE), v = HistoryDealGetDouble(d, DEAL_VOLUME);
            gross += K[k].dir * (px - entry) * v;
            exP = px; exT = (datetime)HistoryDealGetInteger(d, DEAL_TIME); reason = HistoryDealGetInteger(d, DEAL_REASON);
            if(K[k].dir * (px - K[k].best) > 0) K[k].best = px;
           }
        }
   string why = K[k].why;
   if(reason == DEAL_REASON_SL) why = K[k].be ? "breakeven" : (K[k].tp1Done ? "stop after TP1" : "stop");
   else if(reason == DEAL_REASON_TP) why = K[k].tp1Done ? "TP1 + final target" : "target";
   else if(why == "") why = K[k].tp1Done ? "TP1 + closed" : "closed";
   double riskMoney = K[k].riskMoney;
   double r = riskMoney > 0 ? profit / riskMoney : 0;
   double grossR = (K[k].riskPts > 0 && K[k].lots > 0) ? gross / (K[k].riskPts * K[k].lots) : 0;
   double maxR = K[k].riskPts > 0 ? K[k].dir * (K[k].best - entry) / K[k].riskPts : 0;
   int lvl = (int)MathFloor(maxR + 0.02); if(lvl < 0) lvl = 0; if(lvl > 20) lvl = 20;
   bool stopAfter = K[k].tp1Done && reason == DEAL_REASON_SL && !K[k].be;
   int bars = (int)((exT - K[k].entT) / PeriodSeconds(RK_tf));
   s_T++; s_sumR += r; s_sumGross += grossR; s_costR += grossR - r;
   s_eq += r; s_peak = MathMax(s_peak, s_eq); s_dd = MathMax(s_dd, s_peak - s_eq);
   if(r > 0) { s_W++; s_gW += r; s_consec = 0; } else { s_gL += -r; s_consec++; s_maxConsec = MathMax(s_maxConsec, s_consec); }
   if(K[k].tp1Done) { s_tp1++; if(stopAfter) s_tp1Stop++; }
   MqlDateTime yd; TimeToStruct(NY(K[k].entT), yd); int yi = MathMax(0, MathMin(11, yd.year - 2018)); y_T[yi]++; y_R[yi] += r;
   string info = K[k].info;
   if(InpLogCSV)
     {
      int h = FileOpen(RK_FBase() + "_trades.csv", FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ',');
      if(h != INVALID_HANDLE)
        {
         FileSeek(h, 0, SEEK_END);
         string inf = info; StringReplace(inf, ",", ";");
         FileWrite(h, K[k].id, K[k].dir > 0 ? "LONG" : "SHORT", NYStr(K[k].setupT), NYStr(K[k].entT), DoubleToString(entry, _Digits),
                   DoubleToString(K[k].stop, _Digits), DoubleToString(K[k].tp, _Digits), DoubleToString(K[k].lots, 2),
                   DoubleToString(K[k].riskPts, _Digits), NYStr(exT), DoubleToString(exP, _Digits), why,
                   DoubleToString(profit, 2), DoubleToString(r, 3), DoubleToString(grossR, 3), DoubleToString(maxR, 2), lvl,
                   stopAfter ? 1 : 0, bars, inf + (K[k].tp1 != 0 ? "; tp1 " + DoubleToString(K[k].tp1, _Digits) : ""));
         FileClose(h);
        }
     }
   int j = ArraySize(g_json); ArrayResize(g_json, j + 1);
   g_json[j] = StringFormat("{\"id\":%d,\"dir\":%d,\"setup_ny\":\"%s\",\"entry_ny\":\"%s\",\"exit_ny\":\"%s\",\"entry\":%s,\"stop\":%s,\"tp1\":%s,\"target\":%s,\"exit\":%s,\"reason\":\"%s\",\"net_r\":%s,\"gross_r\":%s,\"max_r\":%s,\"levels\":{%s}}",
                            K[k].id, K[k].dir, NYStr(K[k].setupT), NYStr(K[k].entT), NYStr(exT), DoubleToString(entry, _Digits),
                            DoubleToString(K[k].stop, _Digits), DoubleToString(K[k].tp1, _Digits), DoubleToString(K[k].tp, _Digits),
                            DoubleToString(exP, _Digits), why, DoubleToString(r, 3), DoubleToString(grossR, 3), DoubleToString(maxR, 2), info);
   RK_Drop(k);
  }

// call first in OnTick: fills, expiries, cancel levels, partial TP1, closed positions
void RK_OnTick()
  {
   if(RK_first == 0) RK_first = TimeCurrent();
   MqlTick tk; if(!SymbolInfoTick(_Symbol, tk)) return;
   for(int k = ArraySize(K) - 1; k >= 0; k--)
     {
      if(K[k].state == 0)
        {
         if(PositionSelectByTicket(K[k].ticket)) { RK_OnFill(k); }
         else if(!OrderSelect(K[k].ticket))
           {
            if(HistorySelectByPosition(K[k].ticket) && HistoryDealsTotal() > 0) { RK_Finish(k); continue; }
            s_cancelled++; RK_Drop(k); continue;
           }
         else
           {
            double px = tk.bid;
            bool cx = (K[k].expT > 0 && TimeCurrent() >= K[k].expT) ||
                      (K[k].cancelDir > 0 && px >= K[k].cancelLvl) || (K[k].cancelDir < 0 && px <= K[k].cancelLvl);
            if(cx) { RK_Cancel(k, "expired"); continue; }
            continue;
           }
        }
      if(!PositionSelectByTicket(K[k].ticket)) { RK_Finish(k); continue; }
      int d = K[k].dir;
      double px = d > 0 ? tk.bid : tk.ask;
      if(d * (px - K[k].best) > 0) K[k].best = px;
      if(K[k].tp1 != 0 && !K[k].tp1Done && d * (px - K[k].tp1) >= 0)
        {
         K[k].tp1Done = true; K[k].tp1T = TimeCurrent();
         double vol = PositionGetDouble(POSITION_VOLUME), step = RK_Step();
         double cv = MathFloor(vol * K[k].frac1 / step + 1e-9) * step;
         double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
         if(cv >= vol - 1e-9 || vol - cv < mn) { K[k].why = "TP1 (all)"; RK.PositionClose(K[k].ticket); }
         else if(cv >= mn) RK.PositionClosePartial(K[k].ticket, cv);
        }
      if(!PositionSelectByTicket(K[k].ticket)) RK_Finish(k);
     }
  }

//--- panel ----------------------------------------------------------
#define RKPFX "BTH_RK_"
void RKLabel(const string n, int x, int y, const string t, color c, ENUM_ANCHOR_POINT a)
  {
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x); ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, a); ObjectSetString(0, n, OBJPROP_TEXT, t);
   ObjectSetString(0, n, OBJPROP_FONT, "Arial"); ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c); ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
  }
void RK_Panel()
  {
   if(!RK_draw) return;
   color cG = C'0,229,97', cR = C'255,77,94', cW = C'238,244,240', cA = C'245,185,66', cP = C'11,20,16';
   const int Wd = 420, rowH = 18, rows = 12;
   int x0 = MathMax(10, (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS) - Wd - 70), y0 = 24;
   string bg = RKPFX + "bg";
   if(ObjectFind(0, bg) < 0) ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, x0); ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, y0);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, Wd); ObjectSetInteger(0, bg, OBJPROP_YSIZE, rows * rowH + 12);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, cP); ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   double wr = s_T > 0 ? 100.0 * s_W / s_T : 0;
   string L[12] = {"BTH | " + RK_EA + " V" + IntegerToString(InpVersion), "Settings", "Loaded history from", "Setups / trades", "Win rate",
                   "Total (net R)", "Total (gross R, before costs)", "Profit factor", "Max drawdown (R)", "Worst losing streak", "Costs (R)", "Risk per trade (1R)"};
   string V[12] = {_Symbol + " " + StringSubstr(EnumToString(RK_tf), 7), RK_RULE, TimeToString(RK_first, TIME_DATE), IntegerToString(s_setups) + " / " + IntegerToString(s_T),
                   DoubleToString(wr, 1) + "%", DoubleToString(s_sumR, 2) + "R", DoubleToString(s_sumGross, 2) + "R",
                   s_gL > 0 ? DoubleToString(s_gW / s_gL, 2) : "-", DoubleToString(s_dd, 2) + "R", IntegerToString(s_maxConsec),
                   DoubleToString(s_costR, 2) + "R", DoubleToString(InpRiskUSD, 0) + " " + AccountInfoString(ACCOUNT_CURRENCY)};
   for(int i = 0; i < rows; i++)
     {
      RKLabel(RKPFX + "l" + IntegerToString(i), x0 + 10, y0 + 7 + i * rowH, L[i], i == 0 ? cG : cW, ANCHOR_LEFT_UPPER);
      color vc = i == 5 ? (s_sumR >= 0 ? cG : cR) : (i == 1 ? cA : cW);
      RKLabel(RKPFX + "v" + IntegerToString(i), x0 + Wd - 10, y0 + 7 + i * rowH, V[i], vc, ANCHOR_RIGHT_UPPER);
     }
   ChartRedraw(0);
  }

void RK_Init(const string ea, const string rule)
  {
   RK_EA = ea; RK_RULE = rule; RK_tf = (ENUM_TIMEFRAMES)_Period;
   ArrayInitialize(y_T, 0); ArrayInitialize(y_R, 0);
   RK.SetExpertMagicNumber(InpMagic); RK.SetDeviationInPoints(100); RK.SetTypeFillingBySymbol(_Symbol);
   if((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("BTH: this EA expects a HEDGING account (several trades can be open at once).");
   bool tester = (bool)MQLInfoInteger(MQL_TESTER);
   RK_draw = InpDraw && (!tester || (bool)MQLInfoInteger(MQL_VISUAL_MODE));
   RK_CsvInit(); RK_Panel();
  }

void RK_Deinit()
  {
   double wr = s_T > 0 ? 100.0 * s_W / s_T : 0;
   string pf = s_gL > 0 ? DoubleToString(s_gW / s_gL, 2) : "-";
   PrintFormat("BTH RK %s V%d %s %s | setups %d | trades %d | win %.1f%% | net %.2fR | gross %.2fR | costs %.2fR | PF %s | maxDD %.2fR | streak %d | cancelled %d | skipped %d | open at end %d | from %s",
               RK_EA, InpVersion, _Symbol, EnumToString(RK_tf), s_setups, s_T, wr, s_sumR, s_sumGross, s_costR, pf, s_dd, s_maxConsec, s_cancelled, s_skipped,
               RK_Count(1), TimeToString(RK_first, TIME_DATE));
   if(!InpLogCSV) return;
   int h = FileOpen(RK_FBase() + "_summary.csv", FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ',');
   if(h != INVALID_HANDLE)
     {
      FileWrite(h, "key", "value");
      FileWrite(h, "ea", RK_EA); FileWrite(h, "version", InpVersion); FileWrite(h, "symbol", _Symbol); FileWrite(h, "timeframe", EnumToString(RK_tf));
      FileWrite(h, "rule", RK_RULE); FileWrite(h, "first_tick", TimeToString(RK_first)); FileWrite(h, "setups", s_setups); FileWrite(h, "trades", s_T);
      FileWrite(h, "wins", s_W); FileWrite(h, "win_rate_pct", DoubleToString(wr, 2)); FileWrite(h, "net_R", DoubleToString(s_sumR, 3));
      FileWrite(h, "gross_R", DoubleToString(s_sumGross, 3)); FileWrite(h, "costs_R", DoubleToString(s_costR, 3)); FileWrite(h, "profit_factor", pf);
      FileWrite(h, "max_dd_R", DoubleToString(s_dd, 3)); FileWrite(h, "worst_losing_streak", s_maxConsec);
      FileWrite(h, "orders_cancelled", s_cancelled); FileWrite(h, "skipped", s_skipped); FileWrite(h, "open_at_end", RK_Count(1));
      FileWrite(h, "tp1_hit", s_tp1); FileWrite(h, "tp1_then_stop", s_tp1Stop);
      for(int i = 0; i < 12; i++) if(y_T[i] > 0) { FileWrite(h, "year_" + IntegerToString(2018 + i) + "_trades", y_T[i]); FileWrite(h, "year_" + IntegerToString(2018 + i) + "_R", DoubleToString(y_R[i], 3)); }
      FileClose(h);
     }
   h = FileOpen(RK_FBase() + "_trades.json", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h != INVALID_HANDLE)
     {
      FileWriteString(h, "[\n");
      int n = ArraySize(g_json);
      for(int k = 0; k < n; k++) FileWriteString(h, g_json[k] + (k < n - 1 ? ",\n" : "\n"));
      FileWriteString(h, "]\n");
      FileClose(h);
     }
  }
//+------------------------------------------------------------------+
