# Who's #1? Six Viral Trading Strategies, Coded for MT5

**Free MT5 Expert Advisors by [Backtest the Hype](https://www.youtube.com/@backtestthehype)**

These are the six EAs from the video **"I Backtested 6 Viral Trading Strategies. The Biggest Loser Got Paid the Most"**. Every rule is an input, so you can check each one against the trader's own video and change it.

▶️ **Watch the video:** https://youtu.be/LjLCHd8XqCY
🔬 **Test your own strategy:** https://backtestthehype.com
💬 **Telegram:** https://t.me/morbillzcapitalfx

> The strategy ideas belong to their creators. The code and the exact definitions are by Backtest the Hype. This is our mechanical reading of their videos, not their official rules, and none of these traders is affiliated with us. For education and entertainment, not financial advice.

## The six EAs

| File | Trader and video | Chart we used | Versions (change only `InpVersion`) |
|---|---|---|---|
| `BTH_RK_JeaFx_Zones_EA.mq5` | JeaFx: [The Only Day Trading Strategy You'll Ever Need](https://youtu.be/tCgPB9ROmDk) | GBPUSD, EURUSD · M10 | 1 = nearest pause base · 2 = start-of-the-whole-move base |
| `BTH_RK_JJ_FairPrice_EA.mq5` | JJ Simon: [My $1,300,000 Trading Strategy](https://youtu.be/UVKVSWKFlvo) + [Copy My News Trading Strategy](https://youtu.be/8lbkj0PF1uM) | Nasdaq · M1 | 1 = 25 stop / 38 target · 2 = reversion target at fair price |
| `BTH_RK_Lewis_SMC_EA.mq5` | Lewis Kelly: [The ULTIMATE 3 Step SMC Trading Strategy](https://youtu.be/4lCEfZIhYD4) | EURUSD, GBPUSD · M1 | 1 = half at 5R, half at the previous day's level · 2 = all at the previous day's level |
| `BTH_RK_Nitro_CRT_EA.mq5` | Nitro Trades: [This CRT Trading Strategy Wins 8 Out of 10 Trades](https://youtu.be/5BTMur908Xs) | Nasdaq, gold · M15 | 1 = direct break · 2 = rebreak · 3 = direct break + 15% runner |
| `BTH_RK_Omar_EBP_EA.mq5` | Omar Agag: [The 1H pattern Nobody Talks About](https://youtu.be/NAqsFuVnup0) | Nasdaq, S&P 500 · H1 | 1 = 25% entry · 2 = 50% entry |
| `BTH_RK_TMA_Scalp_EA.mq5` | The Moving Average: [5 Minute Scalping Strategy](https://youtu.be/wbfXaqjIrJ0) | AUDUSD, EURUSD · M5 | 1 = 2R · 2 = 80% at 2R + support/resistance runner · 3 = 80% at 2R + RSI divergence runner |

`BTH_RK_Common.mqh` and `BTH_RK_NewsUSD.mqh` are shared code. Keep them in the same folder as the EAs.

The results are in the video. Period: November 2020 to November 2026, with spread and commission included.

## How to run one

1. In MetaTrader 5: **File → Open Data Folder → MQL5 → Experts**. Put all the files in one folder there.
2. Open **MetaEditor**, open the EA and press **Compile**.
3. In the **Strategy Tester**, pick the EA, the symbol and the timeframe from the table. Use a **hedging** account.
4. Set **InpServerMinusNY** to your broker's server time minus New York time (7 on many brokers).
5. Change only **InpVersion** and run.

Your result will differ with your broker's data, spread and commission. Most brokers have real ticks only for recent months, so older years use generated ticks.

## Think we coded a rule wrong?

Comment on the video with the exact rule and the moment in the trader's video that shows it.

Want to change a rule without coding? Go to **[backtestthehype.com](https://backtestthehype.com)** and twist it your way.

---

*Past results do not guarantee future returns. Test on a demo account first.*
