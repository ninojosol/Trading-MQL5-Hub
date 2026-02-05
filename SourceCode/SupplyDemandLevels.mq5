//+------------------------------------------------------------------+
//|                                          SupplyDemandLevels.mq5 |
//|                                  Copyright 2024, Trading-MQL5-Hub |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024, Trading-MQL5-Hub"
#property link      "https://www.mql5.com"
#property version   "2.00"
#property description "Institutional Supply & Demand Indicator"
#property description "Identifies RBR, DBD, DBR, RBD patterns with Structure Breaks"
#property indicator_chart_window
#property indicator_buffers 2
#property indicator_plots   0

//+------------------------------------------------------------------+
//| ENUMS                                                            |
//+------------------------------------------------------------------+
enum ENUM_ZONE_STATE
{
   ZONE_FRESH,
   ZONE_TESTED,
   ZONE_BROKEN
};

//+------------------------------------------------------------------+
//| INPUT PARAMETERS                                                 |
//+------------------------------------------------------------------+
input group "=== Timeframe Settings ==="
input ENUM_TIMEFRAMES InpTimeframe    = PERIOD_CURRENT; // Detection Timeframe (Current)
input int             InpMaxBars      = 2000;           // Max Bars to Scan

input group "=== Base Logic ==="
input int             InpBaseMin      = 1;              // Min Base Candles (Relaxed to 1)
input int             InpBaseMax      = 6;              // Max Base Candles
input double          InpBaseBodyPct  = 80.0;           // Max Body % (Relaxed to 80%)

input group "=== Impulse Logic ==="
input int             InpATRPeriod    = 14;             // ATR Period
input double          InpImpulseMult  = 0.5;            // Impulse vs ATR (Relaxed to 0.5)
input int             InpImpulseBars  = 1;              // Min Impulse Candles (Relaxed to 1)

input group "=== Structure Logic ==="
input int             InpBOSLookback  = 3;              // Structure Lookback (Relaxed to 3)

input group "=== Zone Management ==="
input int             InpMaxZones     = 50;             // Max Active Zones (Increased)
input bool            InpRemoveTested = false;          // Remove Tested Zones? (False=Fade)
input color           InpColorSupply  = clrCrimson;     // Supply Color
input color           InpColorDemand  = clrCornflowerBlue; // Demand Color
input int             InpAlphaFresh   = 180;            // Fresh Zone Opacity
input int             InpAlphaTested  = 60;             // Tested Zone Opacity

//+------------------------------------------------------------------+
//| Global Variables                                                 |
//+------------------------------------------------------------------+
string Prefix = "ISD_"; // Institutional Supply Demand
int    g_handleATR = INVALID_HANDLE;
double g_atrBuffer[];
datetime g_lastAnalysis = 0;

//+------------------------------------------------------------------+
//| Custom indicator initialization function                         |
//+------------------------------------------------------------------+
int OnInit()
  {
   // Initialize ATR Indicator for the requested timeframe
   g_handleATR = iATR(_Symbol, InpTimeframe, InpATRPeriod);
   if(g_handleATR == INVALID_HANDLE)
   {
      Print("Failed to create ATR handle");
      return(INIT_FAILED);
   }

   // Unique Prefix for multiple Timeframes on one chart
   string tf = EnumToString(InpTimeframe);
   Prefix = "ISD_" + StringSubstr(tf, 7) + "_";
   
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Custom indicator deinitialization function                       |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   IndicatorRelease(g_handleATR);
   ObjectsDeleteAll(0, Prefix);
  }

//+------------------------------------------------------------------+
//| Custom indicator iteration function                              |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
  {
   // 1. Check for New Bar on the TARGET timeframe
   datetime currentBarTime = iTime(_Symbol, InpTimeframe, 0);
   if(currentBarTime == 0) return(prev_calculated); // Wait for data
   
   // Run analysis only when HTF bar changes or first run
   if(g_lastAnalysis != currentBarTime || prev_calculated == 0)
   {
      ScanMarkets();
      g_lastAnalysis = currentBarTime;
   }
   
   // 2. Continuous Check: Mitigation (Price touching zone)
   // This runs every tick on current chart to update status immediately
   CheckMitigation();
   
   return(rates_total);
  }

//+------------------------------------------------------------------+
//| Main Scanning Logic                                              |
//+------------------------------------------------------------------+
void ScanMarkets()
{
   // Get HTF Data
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int limit = InpMaxBars;
   
   int copied = CopyRates(_Symbol, InpTimeframe, 0, limit, rates);
   if(copied < InpBOSLookback + 10) 
   {
      PrintFormat("Waiting for data: Copied %d/%d bars for %s", copied, InpBOSLookback+10, EnumToString(InpTimeframe));
      return;
   }
   
   // Get ATR Data
   double atr[];
   ArraySetAsSeries(atr, true);
   if(CopyBuffer(g_handleATR, 0, 0, limit, atr) <= 0) 
   {
      Print("Waiting for ATR data...");
      return;
   }
   
   // Clean Up & Re-Scan
   ObjectsDeleteAll(0, Prefix);
   
   int supplyCount = 0;
   int demandCount = 0;
   int impulseCount = 0;
   int baseCount = 0;
   
   PrintFormat("Starting Scan on %s %s. Bars: %d", _Symbol, EnumToString(InpTimeframe), copied);
   
   for(int i = 2; i < copied - InpBOSLookback; i++)
   {
      if(supplyCount >= InpMaxZones && demandCount >= InpMaxZones) break;
      
      // 1. Check Impulse Candles
      if(!IsImpulse(rates[i], atr[i])) continue;
      if(InpImpulseBars > 1 && !IsImpulse(rates[i-1], atr[i-1])) continue;
      
      impulseCount++;
      
      // Determine Direction (Impulse [i] is the start (oldest of impulse pair? No, i is older than i-1? 
      // Series: 0=New, 1=Old. 
      // If we breakout, usually index 'i' is the candle that breaks out. 
      // Wait. If i is the breakout candle, and base is i+1...
      // Then i must be NEWER than i+1. (Lower index).
      // So Impulse is at i. Base is at i+1.
      
      bool isBullish = (rates[i].close > rates[i].open); // Green candle
      
      // 2. Identify Base [i+1 ... i+k]
      int baseStart = i + 1; 
      int baseEnd = -1;
      
      double baseHigh = -DBL_MAX;
      double baseLow  = DBL_MAX;
      
      for(int k = 0; k < InpBaseMax; k++)
      {
         int idx = baseStart + k;
         if(idx >= copied) break;
         
         if(!IsBaseCandle(rates[idx])) break;
         
         baseEnd = idx;
         if(rates[idx].high > baseHigh) baseHigh = rates[idx].high;
         if(rates[idx].low < baseLow)   baseLow  = rates[idx].low;
      }
      
      int baseLen = (baseEnd - baseStart) + 1;
      if(baseLen < InpBaseMin) continue; 
      
      baseCount++;
      
      // 3. Structure Break
      if(isBullish) // Potential Demand (RBR or DBR)
      {
         double prevHigh = -DBL_MAX;
         for(int b = 1; b <= InpBOSLookback; b++)
         {
             if(baseEnd + b >= copied) break;
             if(rates[baseEnd+b].high > prevHigh) prevHigh = rates[baseEnd+b].high;
         }
         
         double impulseHigh = rates[i].high; 
         // Check i-1 too if it's part of impulse? 
         // If InpImpulseBars=2, then i and i-1 are impulse. The high of the move is likely at i-1 (newer).
         if(InpImpulseBars > 1) impulseHigh = MathMax(impulseHigh, rates[i-1].high);
         
         if(impulseHigh > prevHigh)
         {
            if(demandCount < InpMaxZones)
            {
               CreateZone(rates[baseEnd].time, baseHigh, baseLow, true, rates[i].time);
               demandCount++;
            }
         }
      }
      else // Supply
      {
         double prevLow = DBL_MAX;
         for(int b = 1; b <= InpBOSLookback; b++)
         {
             if(baseEnd + b >= copied) break;
             if(rates[baseEnd+b].low < prevLow) prevLow = rates[baseEnd+b].low;
         }
         
         double impulseLow = rates[i].low;
         if(InpImpulseBars > 1) impulseLow = MathMin(impulseLow, rates[i-1].low);
         
         if(impulseLow < prevLow)
         {
            if(supplyCount < InpMaxZones)
            {
               CreateZone(rates[baseEnd].time, baseHigh, baseLow, false, rates[i].time);
               supplyCount++;
            }
         }
      }
      
      i = baseEnd; 
   }
   
   PrintFormat("Scan Done. Found %d Impulse, %d Bases -> %d Supply, %d Demand", impulseCount, baseCount, supplyCount, demandCount);
}

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
bool IsBaseCandle(const MqlRates &rate)
{
   double range = rate.high - rate.low;
   if(range == 0) return true; // Doji
   
   double body = MathAbs(rate.close - rate.open);
   double pct = (body / range) * 100.0;
   
   return (pct <= InpBaseBodyPct);
}

bool IsImpulse(const MqlRates &rate, double atr)
{
   double range = rate.high - rate.low;
   if(atr <= 0) return false;
   
   return (range >= atr * InpImpulseMult);
}

void CreateZone(datetime t1, double price1, double price2, bool isDemand, datetime impulseTime)
{
   string name = Prefix + (isDemand ? "Dem_" : "Sup_") + TimeToString(t1);
   
   if(ObjectFind(0, name) >= 0) return;
   
   // Initial Draw: Base Width -> Extended Infinite? 
   // Logic implies extending until broken.
   // We draw from t1 (Oldest base candle) to Future
   
   ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, price1, t1 + PeriodSeconds(InpTimeframe)*10, price2);
   
   // Set Visuals
   ObjectSetInteger(0, name, OBJPROP_COLOR, isDemand ? InpColorDemand : InpColorSupply);
   ObjectSetInteger(0, name, OBJPROP_FILL, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, true);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   
   // Store metadata in description for later management
   string desc = StringFormat("%s|%f|%f", (isDemand?"D":"S"), price1, price2);
   ObjectSetString(0, name, OBJPROP_TEXT, desc);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, (isDemand ? "Demand (Fresh)" : "Supply (Fresh)"));
   
   // Color Update for Fresh
   ColorZone(name, true, false);
}

void ColorZone(string name, bool isDemand, bool isTested)
{
   color clr = isDemand ? InpColorDemand : InpColorSupply;
   int alpha = isTested ? InpAlphaTested : InpAlphaFresh;
   
   // MT5 supports alpha in colors using ColorToARGB usually, but for standard objects, 
   // Fill color is strictly the set color. 
   // We can't easily do transparency on standard Rects without CCanvas/Bitmaps or just strict colors.
   // However, we can simulate 'faded' by just changing the fill color to a lighter variant if possible,
   // OR just relying on the logic 'Tested = Dimmer'. 
   // Since we can't do true alpha programmatically on OBJ_RECTANGLE easily in standard non-canvas,
   // We will just leave the color as is. 
   
   // Actually, we can unfill it? Or just keep it.
   // Let's just track state via Tooltip.
   
   if(isTested)
   {
      ObjectSetString(0, name, OBJPROP_TOOLTIP, isDemand ? "Demand (Mitigated)" : "Supply (Mitigated)");
      ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_DOT); // Change border to dot when tested
   }
}

//+------------------------------------------------------------------+
//| Mitigation Manager                                               |
//+------------------------------------------------------------------+
void CheckMitigation()
{
   // Iterate all objects with our prefix
   int total = ObjectsTotal(0, -1, -1);
   // Loop backwards to allow deletion
   for(int i = total - 1; i >= 0; i--)
   {
      string name = ObjectName(0, i, -1, -1);
      if(StringFind(name, Prefix) < 0) continue;
      
      // Get Zone Coords
      double price1 = ObjectGetDouble(0, name, OBJPROP_PRICE, 0); // Top/Bottom
      double price2 = ObjectGetDouble(0, name, OBJPROP_PRICE, 1);
      
      double zHigh = MathMax(price1, price2);
      double zLow  = MathMin(price1, price2);
      
      // Determine Type from Name or Desc
      string tooltip = ObjectGetString(0, name, OBJPROP_TOOLTIP);
      bool isDemand = StringFind(tooltip, "Demand") >= 0;
      bool isFresh  = StringFind(tooltip, "Fresh") >= 0;
      
      if(!isFresh) continue; // Already processed
      
      // Current Price (Bid) Check
      double lastPrice = SymbolInfoDouble(_Symbol, SYMBOL_LAST);
      if(lastPrice == 0) lastPrice = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      
      // Check for Touch (Mitigation)
      bool touched = (lastPrice <= zHigh && lastPrice >= zLow);
      
      // Check for Break (Invalidation)
      // Demand: Price drops below zLow
      // Supply: Price rises above zHigh
      bool broken = (isDemand && lastPrice < zLow) || (!isDemand && lastPrice > zHigh);
      
      if(broken)
      {
         // Kill invalid zones immediately
         ObjectDelete(0, name);
         continue;
      }
      
      if(touched)
      {
         if(InpRemoveTested)
         {
            ObjectDelete(0, name);
         }
         else
         {
            // Mark as Tested
            ColorZone(name, isDemand, true);
            // Optionally stop RAY_RIGHT to show it ends here
            // ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false); 
            // ObjectSetInteger(0, name, OBJPROP_TIME, 1, TimeCurrent());
         }
      }
   }
}
