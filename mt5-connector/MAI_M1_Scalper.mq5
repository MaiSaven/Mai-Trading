//+------------------------------------------------------------------+
//|                                               MAI_M1_Scalper.mq5 |
//|                                  MAI Trading - Fast M1 Scalper   |
//|                                                                  |
//|  Fast 1-Minute Scalping EA:                                      |
//|   - Bullish M1 candle (Close > Open) -> BUY                      |
//|   - Bearish M1 candle (Close < Open) -> SELL                     |
//|   - Initial Stop Loss: 5 pips                                    |
//|   - Continuous Trailing Stop: moves SL up on Buy / down on Sell  |
//|     as price moves favorably                                     |
//+------------------------------------------------------------------+
#property copyright "MAI Trading"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\SymbolInfo.mqh>

//--- Input Parameters
input group "=== Trade & Signal Settings ==="
input ENUM_TIMEFRAMES InpTimeframe      = PERIOD_M1; // Signal Timeframe
input double          InpLotSize        = 0.01;      // Lot Size
input double          InpMinBodyPips    = 0.0;       // Min Candle Body (pips, 0 = any up/down)
input int             InpMaxPositions   = 1;         // Max Simultaneous Open Positions
input bool            InpCloseOpposite  = false;     // Close Opposite Position on New Signal
input ulong           InpMagicNumber    = 20261126;  // EA Magic Number
input int             InpDeviationPts   = 20;        // Max Slippage (points)

input group "=== Stop Loss & Trailing Settings ==="
input double          InpStopLossPips   = 5.0;       // Initial Stop Loss (pips)
input double          InpTakeProfitPips = 0.0;       // Take Profit (pips, 0 = disabled, trail only)
input double          InpTrailStopPips  = 5.0;       // Trailing Stop Distance (pips)
input double          InpTrailStepPips  = 0.5;       // Min Move to Update SL (pips, 0 = every tick)
input bool            InpTrailInProfitOnly = false;  // Only Trail After Reaching Entry (Break-Even+)

input group "=== Spread & Pip Settings ==="
input double          InpMaxSpreadPips  = 3.0;       // Max Allowed Spread (pips, 0 = no limit)
input int             InpPointsPerPip   = 0;         // Points per Pip (0 = Auto: 10 for 3/5 digits)
input bool            InpEnableLogging  = true;      // Print Trade & Trailing Logs

//--- Global Objects & State
CTrade         g_trade;
CPositionInfo  g_pos;
CSymbolInfo    g_sym;

datetime       g_lastBarTime = 0;
double         g_pipSize     = 0.0;

//+------------------------------------------------------------------+
//| Calculate pip size in price terms                                |
//+------------------------------------------------------------------+
double CalculatePipSize()
{
   if(InpPointsPerPip > 0)
      return InpPointsPerPip * _Point;

   // Standard 5-digit forex (0.00010 -> 10 pts) & 3-digit JPY/Gold (0.010 -> 10 pts)
   if(_Digits == 3 || _Digits == 5)
      return _Point * 10.0;

   // 2-digit / 4-digit symbols
   return _Point;
}

//+------------------------------------------------------------------+
//| Detect broker supported filling mode                             |
//+------------------------------------------------------------------+
ENUM_ORDER_TYPE_FILLING GetFillingMode()
{
   uint filling = (uint)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK)
      return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC)
      return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   if(!g_sym.Name(_Symbol))
   {
      Alert("MAI_M1_Scalper: Failed to initialize symbol ", _Symbol);
      return INIT_FAILED;
   }

   g_pipSize = CalculatePipSize();

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpDeviationPts);
   g_trade.SetTypeFilling(GetFillingMode());

   // Initialize bar tracker to current bar so we don't fire mid-bar on attach
   g_lastBarTime = iTime(_Symbol, InpTimeframe, 0);

   if(InpEnableLogging)
   {
      PrintFormat("MAI_M1_Scalper initialized on %s (%s) | Digits=%d | Point=%.5f | 1 Pip=%.5f | SL=%.1f pips | Trail=%.1f pips",
                  _Symbol, EnumToString(InpTimeframe), _Digits, _Point, g_pipSize, InpStopLossPips, InpTrailStopPips);
   }

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(InpEnableLogging)
      PrintFormat("MAI_M1_Scalper stopped (reason=%d).", reason);
}

//+------------------------------------------------------------------+
//| Count open positions managed by this EA on current symbol        |
//+------------------------------------------------------------------+
int CountOpenPositions(int filterType = -1)
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(g_pos.SelectByIndex(i))
      {
         if(g_pos.Symbol() == _Symbol && g_pos.Magic() == InpMagicNumber)
         {
            if(filterType == -1 || g_pos.PositionType() == (ENUM_POSITION_TYPE)filterType)
               count++;
         }
      }
   }
   return count;
}

//+------------------------------------------------------------------+
//| Close all positions of a specific type managed by this EA        |
//+------------------------------------------------------------------+
void ClosePositionsByType(ENUM_POSITION_TYPE posType)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(g_pos.SelectByIndex(i))
      {
         if(g_pos.Symbol() == _Symbol && g_pos.Magic() == InpMagicNumber && g_pos.PositionType() == posType)
         {
            ulong ticket = g_pos.Ticket();
            if(!g_trade.PositionClose(ticket))
            {
               if(InpEnableLogging)
                  PrintFormat("Failed to close ticket #%I64u: %s", ticket, g_trade.ResultRetcodeDescription());
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Trailing Stop Manager (runs every tick for fast scalping)        |
//+------------------------------------------------------------------+
void ManageTrailingStop()
{
   if(InpTrailStopPips <= 0.0)
      return;

   if(!g_sym.RefreshRates())
      return;

   double bid = g_sym.Bid();
   double ask = g_sym.Ask();
   double trailDist = InpTrailStopPips * g_pipSize;
   double stepDist  = InpTrailStepPips * g_pipSize;
   double minStopLevel = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double effectiveTrail = MathMax(trailDist, minStopLevel);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i))
         continue;

      if(g_pos.Symbol() != _Symbol || g_pos.Magic() != InpMagicNumber)
         continue;

      ulong  ticket    = g_pos.Ticket();
      double openPrice = g_pos.PriceOpen();
      double currentSL = g_pos.StopLoss();
      double currentTP = g_pos.TakeProfit();

      if(g_pos.PositionType() == POSITION_TYPE_BUY)
      {
         double newSL = NormalizeDouble(bid - effectiveTrail, _Digits);

         // Optional: only trail once SL would be at/above break-even
         if(InpTrailInProfitOnly && newSL < openPrice)
            continue;

         // Move SL up only if it improves current SL by at least stepDist
         if(currentSL == 0.0 || newSL > currentSL + stepDist)
         {
            // Ensure newSL is strictly below current Bid by broker min stop level
            if(bid - newSL >= minStopLevel)
            {
               if(g_trade.PositionModify(ticket, newSL, currentTP))
               {
                  if(InpEnableLogging)
                     PrintFormat("BUY #%I64u Trail SL moved UP -> %.5f (Bid=%.5f)", ticket, newSL, bid);
               }
            }
         }
      }
      else if(g_pos.PositionType() == POSITION_TYPE_SELL)
      {
         double newSL = NormalizeDouble(ask + effectiveTrail, _Digits);

         // Optional: only trail once SL would be at/below break-even
         if(InpTrailInProfitOnly && newSL > openPrice)
            continue;

         // Move SL down only if it improves current SL by at least stepDist
         if(currentSL == 0.0 || newSL < currentSL - stepDist)
         {
            // Ensure newSL is strictly above current Ask by broker min stop level
            if(newSL - ask >= minStopLevel)
            {
               if(g_trade.PositionModify(ticket, newSL, currentTP))
               {
                  if(InpEnableLogging)
                     PrintFormat("SELL #%I64u Trail SL moved DOWN -> %.5f (Ask=%.5f)", ticket, newSL, ask);
               }
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Open Buy or Sell Order with Initial SL/TP                        |
//+------------------------------------------------------------------+
void OpenTrade(ENUM_ORDER_TYPE orderType)
{
   if(!g_sym.RefreshRates())
      return;

   double ask = g_sym.Ask();
   double bid = g_sym.Bid();

   // Spread filter
   if(InpMaxSpreadPips > 0.0)
   {
      double spreadPips = (ask - bid) / g_pipSize;
      if(spreadPips > InpMaxSpreadPips)
      {
         if(InpEnableLogging)
            PrintFormat("Trade skipped: spread %.2f pips > max %.2f pips", spreadPips, InpMaxSpreadPips);
         return;
      }
   }

   double minStopLevel = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double slDist = InpStopLossPips > 0.0 ? MathMax(InpStopLossPips * g_pipSize, minStopLevel) : 0.0;
   double tpDist = InpTakeProfitPips > 0.0 ? MathMax(InpTakeProfitPips * g_pipSize, minStopLevel) : 0.0;

   // Normalize lot size to broker limits
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double lot     = MathFloor(InpLotSize / lotStep) * lotStep;
   lot = MathMax(minLot, MathMin(maxLot, lot));

   if(orderType == ORDER_TYPE_BUY)
   {
      double sl = (slDist > 0.0) ? NormalizeDouble(bid - slDist, _Digits) : 0.0;
      double tp = (tpDist > 0.0) ? NormalizeDouble(ask + tpDist, _Digits) : 0.0;

      if(g_trade.Buy(lot, _Symbol, ask, sl, tp, "MAI M1 Scalper BUY"))
      {
         if(InpEnableLogging)
            PrintFormat("BUY opened: Lot=%.2f Ask=%.5f SL=%.5f TP=%.5f", lot, ask, sl, tp);
      }
      else if(InpEnableLogging)
      {
         PrintFormat("BUY failed: %d - %s", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      }
   }
   else if(orderType == ORDER_TYPE_SELL)
   {
      double sl = (slDist > 0.0) ? NormalizeDouble(ask + slDist, _Digits) : 0.0;
      double tp = (tpDist > 0.0) ? NormalizeDouble(bid - tpDist, _Digits) : 0.0;

      if(g_trade.Sell(lot, _Symbol, bid, sl, tp, "MAI M1 Scalper SELL"))
      {
         if(InpEnableLogging)
            PrintFormat("SELL opened: Lot=%.2f Bid=%.5f SL=%.5f TP=%.5f", lot, bid, sl, tp);
      }
      else if(InpEnableLogging)
      {
         PrintFormat("SELL failed: %d - %s", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   // 1. Always manage trailing SL on every tick for fast response
   ManageTrailingStop();

   // 2. Check for a new M1 bar to evaluate the completed candle (bar 1)
   datetime currentBarTime = iTime(_Symbol, InpTimeframe, 0);
   if(currentBarTime == 0 || currentBarTime == g_lastBarTime)
      return;

   g_lastBarTime = currentBarTime;

   // Read completed candle (index 1)
   double open1  = iOpen(_Symbol, InpTimeframe, 1);
   double close1 = iClose(_Symbol, InpTimeframe, 1);
   double bodyPips = MathAbs(close1 - open1) / g_pipSize;

   if(bodyPips < InpMinBodyPips)
      return;

   bool isCandleUp   = (close1 > open1);
   bool isCandleDown = (close1 < open1);

   if(isCandleUp)
   {
      if(InpCloseOpposite)
         ClosePositionsByType(POSITION_TYPE_SELL);

      if(CountOpenPositions() < InpMaxPositions)
         OpenTrade(ORDER_TYPE_BUY);
   }
   else if(isCandleDown)
   {
      if(InpCloseOpposite)
         ClosePositionsByType(POSITION_TYPE_BUY);

      if(CountOpenPositions() < InpMaxPositions)
         OpenTrade(ORDER_TYPE_SELL);
   }
}
//+------------------------------------------------------------------+
