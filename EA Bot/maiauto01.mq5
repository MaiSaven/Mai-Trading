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
input double SL_Pips = 0.6;
double ask = 0;
double bid = 0;
double lastSlPrice = 0;
double newSL = 0;
double entryPrice = 0;
double currentSL  = 0;
double currentTP  = 0;
double spread = 0.25;
bool isSlBuy=true;

double open = 0;
int delays = 1000; //1s


int OnInit()
{

   ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double spread = ask - bid;
   
   int totalPositions = PositionsTotal();
   
   if (totalPositions == 0){
      open  = iOpen(_Symbol, PERIOD_M1, 0);
      /*
      double high  = iHigh(_Symbol, PERIOD_M5, 0);
      double low   = iLow(_Symbol, PERIOD_M5, 0);
      double close = iClose(_Symbol, PERIOD_M5, 0);
      */
      
      if (open<spread){
         entryBuy();
      } else {
         entrySell();
      }
   }

   return(INIT_SUCCEEDED);
}
//+------------------------------------------------------------------+

void OnTick(){
   ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double spread = ask - bid;

   Print("zCurrent Ask Price: ", ask);
   Print("zCurrent Bid Price: ", bid);
   Print("zCurrent Spread Price: ", spread);
   
   int totalPositions = PositionsTotal();
   
   Print("totalPositions: ", totalPositions);
   
   if (totalPositions > 0) {
      moveSL();
      
   } else {
   /*
      if (isSlBuy){
         entrySell();
      } else {
         entryBuy();
      }
   */
   
      Print("open: ", open);
      Sleep(delays); // Wait 3 seconds
      open  = iOpen(_Symbol, PERIOD_M1, 0);
      if (bid>open){
         entryBuy();
      } else {
         entrySell();
      }
      
   }

}

void entryBuy(){
   //========= entry
   ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   double lot = 0.01;
   double sl = ask - SL_Pips;
   double tp = 0;
   lastSlPrice = sl;

   bool result = trade.Buy(lot, _Symbol, ask, sl, tp, "My First Buy");
   isSlBuy = true;
   if(result)
   {
      Print("BUY order request successful. Ask: ", ask);
   }
   else
   {
      Print("BUY failed. Error: ", trade.ResultRetcodeDescription());
   }
   //=======================
}

void entrySell(){
      //========= entry sell
   bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   double lot = 0.01;
   double sl = bid + SL_Pips;
   double tp = 0;
   lastSlPrice = sl;

   bool result = trade.Sell(lot, _Symbol, bid, sl, tp, "My First Sell");
   isSlBuy = false;
   
   if(result)
   {
      Print("SELL order request successful. Bid: ", bid);
   }
   else
   {
      Print("SELL failed: ", trade.ResultRetcodeDescription());
   }
   //=======================
}

void moveSL(){

   for(int i = PositionsTotal() - 1; i >= 0; i--) {
   
      ulong ticket = PositionGetTicket(i);

      if(ticket == 0)
         continue;

      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;

      entryPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      currentSL  = PositionGetDouble(POSITION_SL);
      currentTP  = PositionGetDouble(POSITION_TP);
   
   
      double currentSL = PositionGetDouble(POSITION_SL);
      long type = PositionGetInteger(POSITION_TYPE);
      
      // BUY position
      if (type == POSITION_TYPE_BUY) {
         newSL = bid - spread;
         
         Print("moveSL newSL BUY: ", newSL);
         Print("moveSL entryPrice BUY: ", entryPrice);
         Print("moveSL currentSL BUY: ", currentSL);
         Print("moveSL bid BUY: ", bid);
         
         // Only move SL upward
         if(newSL > entryPrice && newSL > currentSL) {
         //if(newSL > entryPrice) {
            if(newSL < bid && trade.PositionModify(ticket, newSL, currentTP)) {
               lastSlPrice = newSL;
               //isSlBuy = true;
               Print("BUY SL moved: ", newSL);
            }
         }
      // SELL position
      } else if (type == POSITION_TYPE_SELL) {
         // Only move SL downward
         newSL = ask + spread;
         
         Print("moveSL newSL SELL: ", newSL);
         Print("moveSL entryPrice SELL: ", entryPrice);
         Print("moveSL currentSL SELL: ", currentSL);
         Print("moveSL bid SELL: ", ask);
         
         if(newSL < entryPrice && newSL < currentSL) {
         //if(newSL < entryPrice) {
            if(newSL > ask && trade.PositionModify(ticket, newSL, currentTP)) {
               lastSlPrice = newSL;
               //isSlBuy = false;
               Print("SELL SL moved: ", newSL);
            }
         }
      }
   }
}