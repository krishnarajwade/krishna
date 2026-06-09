//+------------------------------------------------------------------+
//|                           GRID AVERAGING GFX EA v16             |
//|                       Advanced Grid Trading System               |
//|                    Copyright 2026, Professional Edition          |
//+------------------------------------------------------------------+
#include <Trade\Trade.mqh>

enum ENUM_TRADE_DIRECTION {
   TRADE_BUY,
   TRADE_SELL,
   TRADE_BOTH
};

//+------------------------------------------------------------------+
//| INPUT PARAMETERS - GENERAL SETTINGS                              |
//+------------------------------------------------------------------+
input group "=== GENERAL SETTINGS ==="
input ENUM_TRADE_DIRECTION InpDirection = TRADE_BOTH;
input int    InpGridStepPoints  = 200;
input double InpStartLot        = 0.01;
input double InpLotIncrement    = 0.01;
input double InpBasketTP_USD    = 10.0;
input double InpEquityTarget    = 0.0;

//+------------------------------------------------------------------+
//| INPUT PARAMETERS - SAFETY LOCKS                                  |
//+------------------------------------------------------------------+
input group "=== SAFETY LOCKS ==="
input bool   InpResetCounters   = false;
input bool   InpEnableBuyLock   = false;
input int    InpMaxInitialBuy   = 1;
input bool   InpEnableSellLock  = false;
input int    InpMaxInitialSell  = 1;

//+------------------------------------------------------------------+
//| INPUT PARAMETERS - ZONE ENTRY                                    |
//+------------------------------------------------------------------+
input group "=== ZONE ENTRY SETTINGS ==="
input bool   InpEnableZoneEntry = false;
input int    InpZoneBufferPoints = 20;
input double InpBuyZone1  = 0.0;
input double InpBuyZone2  = 0.0;
input double InpBuyZone3  = 0.0;
input double InpSellZone1 = 0.0;
input double InpSellZone2 = 0.0;
input double InpSellZone3 = 0.0;

//+------------------------------------------------------------------+
//| INPUT PARAMETERS - MAGIC NUMBERS & GRAPHICS                      |
//+------------------------------------------------------------------+
input group "=== MAGIC NUMBERS ==="
input int    InpMagicNumBuy     = 111111;
input int    InpMagicNumSell    = 222222;

input group "=== GRAPHICS SETTINGS ==="
input bool   InpShowGraphics    = true;
input color  InpColorBuy        = clrBlue;
input color  InpColorSell       = clrRed;
input color  InpColorTP         = clrGreen;
input int    InpChartSubwindow  = 0;

//+------------------------------------------------------------------+
//| GLOBAL VARIABLES & OBJECTS                                        |
//+------------------------------------------------------------------+
CTrade trade;
double gPointValue;
string gSymbol;

// Global Variable Names (persisted data)
string GV_BUY_COUNT  = "";
string GV_SELL_COUNT = "";
string GV_HARD_LOCK  = "";

//+------------------------------------------------------------------+
//| INITIALIZATION FUNCTION                                           |
//+------------------------------------------------------------------+
int OnInit() {
   gSymbol = _Symbol;
   gPointValue = SymbolInfoDouble(gSymbol, SYMBOL_POINT);
   
   // Initialize Global Variable Names
   GV_BUY_COUNT  = "EA_BuyCount_"  + gSymbol;
   GV_SELL_COUNT = "EA_SellCount_" + gSymbol;
   GV_HARD_LOCK  = "EA_HardLock_"  + gSymbol;
   
   // Reset System if Requested
   if (InpResetCounters) {
      GlobalVariableSet(GV_BUY_COUNT, 0);
      GlobalVariableSet(GV_SELL_COUNT, 0);
      GlobalVariableSet(GV_HARD_LOCK, 0);
      Print("[SYSTEM RESET] All counters and locks have been reset.");
      Alert("EA RESET: Ready for new trading session");
   }
   
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| MAIN TICK HANDLER                                                 |
//+------------------------------------------------------------------+
void OnTick() {
   // Check Hard Lock Status
   if (GlobalVariableGet(GV_HARD_LOCK) >= 1.0) {
      return;
   }
   
   double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   double totalProfit = CalculateTotalProfit();
   
   // Equity Target Check
   if (InpEquityTarget > 0.0 && currentEquity >= InpEquityTarget) {
      Print("[TARGET ACHIEVED] Equity: ", currentEquity, " >= Target: ", InpEquityTarget);
      GlobalVariableSet(GV_HARD_LOCK, 1.0);
      CloseAllPositions();
      if (InpShowGraphics) DrawAlertBox("EQUITY TARGET HIT!", clrGreen);
      Alert("Equity target reached! EA locked.");
      return;
   }
   
   // Basket Profit Check
   if (totalProfit >= InpBasketTP_USD && totalProfit > 0) {
      Print("[BASKET TP HIT] Total Profit: $", totalProfit);
      CloseAllPositions();
      if (InpShowGraphics) DrawAlertBox("BASKET TP HIT!", clrGreen);
      return;
   }
   
   // Update Graphics
   if (InpShowGraphics) {
      DrawDashboard(currentEquity, totalProfit);
   }
   
   // Execute Trading Logic
   if (InpDirection == TRADE_BUY || InpDirection == TRADE_BOTH) {
      if (!InpEnableZoneEntry || IsInZone(TRADE_BUY)) {
         if (IsValidDirection(PERIOD_H1, TRADE_BUY)) {
            ManageGrid(TRADE_BUY);
         }
      }
   }
   
   if (InpDirection == TRADE_SELL || InpDirection == TRADE_BOTH) {
      if (!InpEnableZoneEntry || IsInZone(TRADE_SELL)) {
         if (IsValidDirection(PERIOD_H1, TRADE_SELL)) {
            ManageGrid(TRADE_SELL);
         }
      }
   }
}

//+------------------------------------------------------------------+
//| DEINIT: Clean Up Graphics                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason) {
   DeleteAllGraphics();
}

//+------------------------------------------------------------------+
//| MANAGE GRID TRADING LOGIC                                         |
//+------------------------------------------------------------------+
void ManageGrid(ENUM_TRADE_DIRECTION dir) {
   // Exit if Zone Entry Enabled and Price not in Zone
   if (InpEnableZoneEntry && !IsInZone(dir)) return;
   
   // Exit if Direction not Valid on M5
   if (!IsValidDirection(PERIOD_M5, dir)) return;
   
   int currentMagic = (dir == TRADE_BUY) ? InpMagicNumBuy : InpMagicNumSell;
   double lastPrice = (dir == TRADE_BUY) ? 999999.0 : 0.0;
   int orderCount = 0;
   
   // Find Last Executed Order
   for (int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if (ticket == 0) continue;
      
      if (!PositionSelectByTicket(ticket)) continue;
      
      if ((long)PositionGetInteger(POSITION_MAGIC) != currentMagic) continue;
      
      double price = PositionGetDouble(POSITION_PRICE_OPEN);
      
      if (dir == TRADE_BUY) {
         if (price < lastPrice) lastPrice = price;
      } else {
         if (price > lastPrice) lastPrice = price;
      }
      orderCount++;
   }
   
   // Get Current Prices
   double currentAsk = SymbolInfoDouble(gSymbol, SYMBOL_ASK);
   double currentBid = SymbolInfoDouble(gSymbol, SYMBOL_BID);
   
   trade.SetExpertMagicNumber(currentMagic);
   
   // INITIAL ORDER
   if (orderCount == 0) {
      bool canTrade = true;
      
      if (dir == TRADE_BUY && InpEnableBuyLock) {
         if (GlobalVariableGet(GV_BUY_COUNT) >= InpMaxInitialBuy) canTrade = false;
      }
      
      if (dir == TRADE_SELL && InpEnableSellLock) {
         if (GlobalVariableGet(GV_SELL_COUNT) >= InpMaxInitialSell) canTrade = false;
      }
      
      if (canTrade) {
         if (dir == TRADE_BUY) {
            if (trade.Buy(InpStartLot, gSymbol, currentAsk, 0, 0, "Initial BUY")) {
               GlobalVariableSet(GV_BUY_COUNT, GlobalVariableGet(GV_BUY_COUNT) + 1);
               Print("[BUY] Initial order executed at ", currentAsk, " Lot: ", InpStartLot);
            }
         } else {
            if (trade.Sell(InpStartLot, gSymbol, currentBid, 0, 0, "Initial SELL")) {
               GlobalVariableSet(GV_SELL_COUNT, GlobalVariableGet(GV_SELL_COUNT) + 1);
               Print("[SELL] Initial order executed at ", currentBid, " Lot: ", InpStartLot);
            }
         }
      }
   }
   // GRID ORDERS
   else {
      bool gridTrigger = false;
      double gridDistance = InpGridStepPoints * gPointValue;
      
      if (dir == TRADE_BUY) {
         if (currentBid <= (lastPrice - gridDistance)) {
            gridTrigger = true;
         }
      } else {
         if (currentAsk >= (lastPrice + gridDistance)) {
            gridTrigger = true;
         }
      }
      
      if (gridTrigger) {
         double nextLot = InpStartLot + (orderCount * InpLotIncrement);
         
         if (dir == TRADE_BUY) {
            if (trade.Buy(nextLot, gSymbol, currentAsk, 0, 0, "Grid BUY")) {
               Print("[GRID BUY] Order #", orderCount + 1, " at ", currentAsk, " Lot: ", nextLot);
            }
         } else {
            if (trade.Sell(nextLot, gSymbol, currentBid, 0, 0, "Grid SELL")) {
               Print("[GRID SELL] Order #", orderCount + 1, " at ", currentBid, " Lot: ", nextLot);
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| CLOSE ALL POSITIONS                                               |
//+------------------------------------------------------------------+
void CloseAllPositions() {
   for (int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if (ticket == 0) continue;
      
      if (!PositionSelectByTicket(ticket)) continue;
      
      long magic = PositionGetInteger(POSITION_MAGIC);
      if (magic == InpMagicNumBuy || magic == InpMagicNumSell) {
         if (trade.PositionClose(ticket)) {
            Print("[CLOSE] Position closed. Ticket: ", ticket);
         }
      }
   }
}

//+------------------------------------------------------------------+
//| CHECK IF PRICE IS IN DEFINED ZONES                                |
//+------------------------------------------------------------------+
bool IsInZone(ENUM_TRADE_DIRECTION dir) {
   if (!InpEnableZoneEntry) return true;
   
   double price = (dir == TRADE_BUY) ? SymbolInfoDouble(gSymbol, SYMBOL_BID) : SymbolInfoDouble(gSymbol, SYMBOL_ASK);
   double buffer = InpZoneBufferPoints * gPointValue;
   
   if (dir == TRADE_BUY) {
      if (InpBuyZone1 > 0.0 && MathAbs(price - InpBuyZone1) <= buffer) return true;
      if (InpBuyZone2 > 0.0 && MathAbs(price - InpBuyZone2) <= buffer) return true;
      if (InpBuyZone3 > 0.0 && MathAbs(price - InpBuyZone3) <= buffer) return true;
   } else {
      if (InpSellZone1 > 0.0 && MathAbs(price - InpSellZone1) <= buffer) return true;
      if (InpSellZone2 > 0.0 && MathAbs(price - InpSellZone2) <= buffer) return true;
      if (InpSellZone3 > 0.0 && MathAbs(price - InpSellZone3) <= buffer) return true;
   }
   
   return false;
}

//+------------------------------------------------------------------+
//| VALIDATE DIRECTION USING HEIKIN-ASHI                              |
//+------------------------------------------------------------------+
bool IsValidDirection(ENUM_TIMEFRAMES tf, ENUM_TRADE_DIRECTION dir) {
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   
   if (CopyRates(gSymbol, tf, 0, 2, rates) < 2) return false;
   
   // Heikin-Ashi Calculation
   double haClose = (rates[0].open + rates[0].high + rates[0].low + rates[0].close) / 4.0;
   double haOpen = (rates[1].open + rates[1].close) / 2.0;
   
   if (dir == TRADE_BUY) {
      return (haOpen < haClose); // Bullish
   } else {
      return (haOpen > haClose); // Bearish
   }
}

//+------------------------------------------------------------------+
//| CALCULATE TOTAL PROFIT OF ALL POSITIONS                           |
//+------------------------------------------------------------------+
double CalculateTotalProfit() {
   double total = 0.0;
   
   for (int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if (ticket == 0) continue;
      
      if (!PositionSelectByTicket(ticket)) continue;
      
      long magic = PositionGetInteger(POSITION_MAGIC);
      if (magic == InpMagicNumBuy || magic == InpMagicNumSell) {
         double profit = PositionGetDouble(POSITION_PROFIT);
         double swap = PositionGetDouble(POSITION_SWAP);
         double commission = PositionGetDouble(POSITION_COMMISSION);
         
         total += profit + swap + commission;
      }
   }
   
   return total;
}

//+------------------------------------------------------------------+
//| GRAPHICS: DRAW DASHBOARD                                          |
//+------------------------------------------------------------------+
void DrawDashboard(double equity, double totalProfit) {
   string objPrefix = "GRID_EA_";
   
   // Background
   CreateRectangle(objPrefix + "BG", 10, 25, 400, 200, clrBlack, true);
   
   // Title
   CreateLabel(objPrefix + "Title", 20, 35, "GRID AVERAGING EA v16", 12, clrWhite);
   
   // Symbol
   CreateLabel(objPrefix + "Symbol", 20, 60, "Symbol: " + gSymbol, 10, clrYellow);
   
   // Equity Display
   color eqColor = (equity >= InpEquityTarget && InpEquityTarget > 0) ? clrGreen : clrWhite;
   CreateLabel(objPrefix + "Equity", 20, 80, "Equity: $" + DoubleToString(equity, 2), 10, eqColor);
   
   // Total Profit
   color profitColor = (totalProfit > 0) ? clrGreen : (totalProfit < 0) ? clrRed : clrYellow;
   CreateLabel(objPrefix + "Profit", 20, 100, "Total P/L: $" + DoubleToString(totalProfit, 2), 10, profitColor);
   
   // Buy Positions Count
   int buyCount = CountPositions(InpMagicNumBuy);
   CreateLabel(objPrefix + "BuyPos", 20, 120, "Buy Orders: " + IntegerToString(buyCount), 10, InpColorBuy);
   
   // Sell Positions Count
   int sellCount = CountPositions(InpMagicNumSell);
   CreateLabel(objPrefix + "SellPos", 20, 140, "Sell Orders: " + IntegerToString(sellCount), 10, InpColorSell);
   
   // Status
   string status = "ACTIVE";
   if (GlobalVariableGet(GV_HARD_LOCK) >= 1.0) status = "LOCKED";
   CreateLabel(objPrefix + "Status", 20, 160, "Status: " + status, 10, clrCyan);
   
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| GRAPHICS: DRAW ALERT BOX                                          |
//+------------------------------------------------------------------+
void DrawAlertBox(string text, color clr) {
   string objName = "GRID_EA_ALERT_" + TimeToString(TimeCurrent());
   
   CreateRectangle(objName + "_BG", 50, 100, 800, 300, clr, true);
   CreateLabel(objName + "_TXT", 60, 150, text, 16, clrWhite);
}

//+------------------------------------------------------------------+
//| CREATE LABEL OBJECT                                               |
//+------------------------------------------------------------------+
void CreateLabel(string name, int x, int y, string text, int fontSize, color clr) {
   if (ObjectFind(0, name) >= 0) {
      ObjectSetString(0, name, OBJPROP_TEXT, text);
      return;
   }
   
   ObjectCreate(0, name, OBJ_LABEL, InpChartSubwindow, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
}

//+------------------------------------------------------------------+
//| CREATE RECTANGLE OBJECT                                           |
//+------------------------------------------------------------------+
void CreateRectangle(string name, int x1, int y1, int x2, int y2, color clr, bool fill) {
   if (ObjectFind(0, name) >= 0) return;
   
   ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, InpChartSubwindow, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x1);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y1);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, x2 - x1);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, y2 - y1);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FILL, fill);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
}

//+------------------------------------------------------------------+
//| DELETE ALL GRAPHICS                                               |
//+------------------------------------------------------------------+
void DeleteAllGraphics() {
   int objCount = ObjectsTotal(0, -1, -1);
   for (int i = objCount - 1; i >= 0; i--) {
      string objName = ObjectName(0, i, -1, -1);
      if (StringFind(objName, "GRID_EA_") == 0) {
         ObjectDelete(0, objName);
      }
   }
}

//+------------------------------------------------------------------+
//| COUNT POSITIONS WITH SPECIFIC MAGIC NUMBER                        |
//+------------------------------------------------------------------+
int CountPositions(int magic) {
   int count = 0;
   for (int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if (ticket == 0) continue;
      
      if (!PositionSelectByTicket(ticket)) continue;
      
      if ((long)PositionGetInteger(POSITION_MAGIC) == magic) count++;
   }
   return count;
}

//+------------------------------------------------------------------+
//| END OF EA                                                          |
//+------------------------------------------------------------------+
