//+------------------------------------------------------------------+
//|                                                MyEA_Template.mq5 |
//|                                      Copyright 2026, Your Name   |
//+------------------------------------------------------------------+
#property strict
#include <Trade/Trade.mqh>

CTrade trade;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
// ATR settings
input ENUM_TIMEFRAMES ATR_Timeframe = PERIOD_M1;
input int ATR_Period = 14;
input double ATR_Multiplier = 0.5;

// Global ATR handle
int atrHandle;


int OnInit()
{
   atrHandle = iATR(_Symbol, PERIOD_M1, 14);

   if(atrHandle == INVALID_HANDLE)
   {
      Print("Failed to create ATR handle");
      return(INIT_FAILED);
   }
   
   Print("Mai Quick Scalping Start...");

   return(INIT_SUCCEEDED);
}
//+------------------------------------------------------------------+

void OnTick(){

   double atr = getATR();

   if(atr <= 0)
      return;

   double targetProfit = calculateBasketTP();
   double currentProfit = getTotalProfit();

   Print("ATR: ", atr,
         " | Target Profit: ", targetProfit,
         " | Current Profit: ", currentProfit,
         " | Total Position:", PositionsTotal());

   if(targetProfit > 0 && currentProfit >= targetProfit)
   {
      Print("ATR TAKE PROFIT REACHED!");

      closeAllPositions();
   }
   
/*
   getATR();
   calculateBasketTP();
   double totalProfit = calcualteTotalProfit();

   if(totalProfit >= 5.0)
   {
      closeAllPositions();
   }
 */
}

void closeAllPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);

      if(ticket == 0)
         continue;

      if(PositionGetString(POSITION_SYMBOL) == _Symbol)
      {
         if(trade.PositionClose(ticket))
         {
            Print("Position closed: ", ticket);
         }
         else
         {
            Print("Close failed: ", trade.ResultRetcodeDescription());
         }
      }
   }
}

double calcualteTotalProfit()
{
   double totalProfit = 0;

   // Calculate total profit for current symbol
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);

      if(ticket == 0)
         continue;

      if(PositionGetString(POSITION_SYMBOL) == _Symbol)
      {
         double profit = PositionGetDouble(POSITION_PROFIT);
         double swap   = PositionGetDouble(POSITION_SWAP);

         totalProfit += profit + swap;
      }
   }

   Print("Total Profit: ", totalProfit);
   return totalProfit;
}

double getATR()
{
   double atrBuffer[];

   ArraySetAsSeries(atrBuffer, true);

   int copied = CopyBuffer(
      atrHandle,
      0,
      1,       // Previous closed candle
      1,
      atrBuffer
   );

   if(copied < 1)
   {
      Print("Failed to get ATR value");
      return 0;
   }

   return atrBuffer[0];
}

double calculateBasketTP()
{
   double atr = getATR();

   if(atr <= 0)
      return 0;

   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   
   if(tickSize <= 0 || tickValue <= 0)
      return 0;

   double totalVolume = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);

      if(ticket == 0)
         continue;

      if(PositionGetString(POSITION_SYMBOL) == _Symbol)
      {
         totalVolume += PositionGetDouble(POSITION_VOLUME); // Sum total lot size
      }
   }

   if(totalVolume <= 0)
      return 0;

   double priceDistance = atr * ATR_Multiplier;

   double targetProfit = (priceDistance / tickSize) * tickValue * totalVolume;

   Print("atr: ", atr);
   Print("tickSize: ", tickSize);
   Print("tickValue: ", tickValue);
   Print("priceDistance: ", priceDistance);
   Print("totalVolume: ", totalVolume);
   Print("targetProfit: ", targetProfit);
   
   return targetProfit;
}

double getTotalProfit()
{
   double totalProfit = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);

      if(ticket == 0)
         continue;

      if(PositionGetString(POSITION_SYMBOL) == _Symbol)
      {
         totalProfit += PositionGetDouble(POSITION_PROFIT);
         totalProfit += PositionGetDouble(POSITION_SWAP);
      }
   }

   return totalProfit;
}