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
input int Max_Orders = 30;

// Global ATR handle
int atrHandle;

// AutoEntry
bool isActiveEntry = false;
bool isNotExistLimitOrder = true;
double firstEntryPrice = 0.0;
double firstLotSize = 0.0;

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

   autoEntry();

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

/*
   Print("atr: ", atr);
   Print("tickSize: ", tickSize);
   Print("tickValue: ", tickValue);
   Print("priceDistance: ", priceDistance);
   Print("totalVolume: ", totalVolume);
   Print("targetProfit: ", targetProfit);
*/
  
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

void autoEntry()
{
   // Check if first entry exists
   checkExistFirstEntry();

   if(isActiveEntry && isNotExistLimitOrder)
   {
      bool positionFound = false;

      // Find the first position for current symbol
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);

         if(ticket == 0)
            continue;

         if(PositionGetString(POSITION_SYMBOL) != _Symbol)
            continue;

         positionFound = true;

         ENUM_POSITION_TYPE positionType =
            (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);

         Print("Position Type: ", positionType);

         checkExistEntryAndSetFirstLotSizeAndEntryPrice();

         if(positionType == POSITION_TYPE_SELL)
         {
            placeSellLimitGrid(firstLotSize, firstEntryPrice);
         }
         else if(positionType == POSITION_TYPE_BUY)
         {
            placeBuyLimitGrid(firstLotSize, firstEntryPrice);
         }

         break;
      }

      if(positionFound)
      {
         firstLotSize = 0.0;
         firstEntryPrice = 0.0;
         isActiveEntry = false;

         Print("isActiveEntry updated to false");
      }
   }
}

void placeSellLimitGrid(double baseLot, double basePrice)
{
   //int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   for(int i = 0; i < Max_Orders; i++)
   {
      // Calculate price
      double sellPrice = basePrice + i + 1;

      //sellPrice = NormalizeDouble(sellPrice, digits);  // Scal up or down of price

      // Calculate lot
      double lotSize = baseLot * (i + 2);

      // Place Sell Limit
      bool result = trade.SellLimit(
         lotSize,
         sellPrice,
         _Symbol,
         0,                 // Stop Loss
         0,                 // Take Profit
         ORDER_TIME_GTC,
         0,
         "Mai Grid Sell"
      );

      if(result)
      {
         isNotExistLimitOrder = false;
         
         Print("Sell Limit placed | Price: ", sellPrice,
               " | Lot: ", lotSize,
               " | Retcode: ", trade.ResultRetcodeDescription());
      }
      else
      {
         Print("Order failed | Price: ", sellPrice,
               " | Lot: ", lotSize,
               " | Error: ", trade.ResultRetcodeDescription());
      }
   }
}

void placeBuyLimitGrid(double baseLot, double basePrice)
{
   //int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   for(int i = 0; i < Max_Orders; i++)
   {
      // Calculate price
      double buyPrice = basePrice - (i + 1);

      //buyPrice = NormalizeDouble(buyPrice, digits);  // Scal up or down of price

      // Calculate lot
      double lotSize = baseLot * (i + 2);

      // Place Buy Limit
      bool result = trade.BuyLimit(
         lotSize,
         buyPrice,
         _Symbol,
         0,                 // Stop Loss
         0,                 // Take Profit
         ORDER_TIME_GTC,
         0,
         "Mai Grid Buy"
      );

      if(result)
      {
         isNotExistLimitOrder = false;
         
         Print("Buy Limit placed | Price: ", buyPrice,
               " | Lot: ", lotSize,
               " | Retcode: ", trade.ResultRetcodeDescription());
      }
      else
      {
         Print("Order failed | Price: ", buyPrice,
               " | Lot: ", lotSize,
               " | Error: ", trade.ResultRetcodeDescription());
      }
   }
}

void checkExistEntryAndSetFirstLotSizeAndEntryPrice()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);

      if(ticket == 0)
         continue;

      if(PositionGetString(POSITION_SYMBOL) == _Symbol)
      {
         firstLotSize = PositionGetDouble(POSITION_VOLUME);         
         firstEntryPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         
         Print("checkExistEntryAndSetFirstLotSizeAndEntryPrice i:", i);
         
         return;
      }  
   }
}

void checkExistFirstEntry(){

   if (PositionsTotal() == 1) {
      Print("Total Entry : " , PositionsTotal());
      isActiveEntry = true;
   } else if (PositionsTotal() == 0) {
      isNotExistLimitOrder = true;
      cancelAllPendingOrders();
   }
}

void cancelAllPendingOrders()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);

      if(ticket == 0)
         continue;

      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;

      if(trade.OrderDelete(ticket))
      {
         Print("Order cancelled: ", ticket);
      }
      else
      {
         Print("Cancel failed: ", trade.ResultRetcodeDescription());
      }
   }
}