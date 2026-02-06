//+------------------------------------------------------------------+
//|                                          SupplyDemandLevels.mq5 |
//|                                  Copyright 2024, Trading-MQL5-Hub |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024, Trading-MQL5-Hub"
#property link      "https://www.mql5.com"
#property version   "3.20"
#property description "Strict Institutional Supply & Demand (Cleanup Mode)"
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
input ENUM_TIMEFRAMES InpTimeframe    = PERIOD_M30;     // Detection Timeframe (Target: M30)
input int             InpMaxBars      = 2000;           // Max Bars to Scan

input group "=== Strict Impulse Logic ==="
input double          InpImpulseMult  = 1.5;            // Min Range vs ATR (x1.5 Strong)
input int             InpImpulseCons  = 1;              // Consecutive Big Candles (Min 1 or 2)

input group "=== Base Accumulation ==="
input int             InpBaseMin      = 2;              // Min Base Candles (Consolidation)
input int             InpBaseMax      = 10;             // Max Base Candles (Tightness)
input double          InpBaseBodyPct  = 50.0;           // Max Body Size % (Compression)

input group "=== Structure Logic ==="
input int             InpBOSLookback  = 20;             // Swing Lookback (Structure Break)

input group "=== Zone Management ==="
input int             InpMaxZones     = 2;              // Max Zones Per Type (Recent Only)
input bool            InpRemoveTested = false;          // Remove Tested Zones?
input color           InpColorSupply  = clrCrimson;     // Supply Color
input color           InpColorDemand  = clrDodgerBlue;  // Demand Color
input int             InpAlpha        = 255;            // Transparency (Simulated via Fill)

input group "=== Debugging ==="
input bool            InpDebugMode    = true;           // Enable Debug Logs & Arrows

//+------------------------------------------------------------------+
//| Global Variables                                                 |
//+------------------------------------------------------------------+
// Prefix structure: SDZ_ + Symbol + Timeframe + _
// Example: SDZ_EURUSD_M30_
string Prefix = "SDZ_"; 
int    g_handleATR = INVALID_HANDLE;
datetime g_lastAnalysis = 0;

//+------------------------------------------------------------------+
//| Custom indicator initialization function                         |
//+------------------------------------------------------------------+
int OnInit()
{
   // Initialize ATR
   g_handleATR = iATR(_Symbol, InpTimeframe, 14);
   if(g_handleATR == INVALID_HANDLE)
   {
      Print("Error: Failed to create ATR handle");
      return(INIT_FAILED);
   }

   // Robust Prefix Creation
   string tf = EnumToString(InpTimeframe);
   // Remove "PERIOD_" if present for cleaner name
   StringReplace(tf, "PERIOD_", "");
   
   Prefix = "SDZ_" + _Symbol + "_" + tf + "_";
   
   // 1) Cleanup existing objects on Init
   ObjectsDeleteAll(0, Prefix);
   ObjectsDeleteAll(0, Prefix + "Db_"); // Delete debugs matching prefix
   
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Custom indicator deinitialization function                       |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   IndicatorRelease(g_handleATR);
   
   // 2) Cleanup ALL objects on Deinit
   ObjectsDeleteAll(0, Prefix);
   ObjectsDeleteAll(0, Prefix + "Db_");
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
   // Check for New Bar on Target Timeframe
   datetime currentBarTime = iTime(_Symbol, InpTimeframe, 0);
   if(currentBarTime == 0) return(prev_calculated);
   
   // Run analysis only when HTF bar changes OR first run
   // Force run if prev_calculated == 0 (recompile/init)
   if(g_lastAnalysis != currentBarTime || prev_calculated == 0)
   {
      ScanMarketsStrict();
      g_lastAnalysis = currentBarTime;
   }
   
   // Continuous Mitigation Check (Every tick)
   CheckMitigation();
   
   return(rates_total);
}

//+------------------------------------------------------------------+
//| CORE LOGIC: Strict Impulse-First Scan                            |
//+------------------------------------------------------------------+
void ScanMarketsStrict()
{
   if(InpDebugMode) Print("=== Starting CLEAN Scan ===");

   // 1. Get Data
   MqlRates rates[];
   ArraySetAsSeries(rates, true); // Index 0 is Newest
   
   double atr[];
   ArraySetAsSeries(atr, true);
   
   int limit = InpMaxBars;
   if(CopyRates(_Symbol, InpTimeframe, 0, limit, rates) < limit) return;
   if(CopyBuffer(g_handleATR, 0, 0, limit, atr) < limit) return;
   
   // 3) DELETE OLD OBJECTS BEFORE REDRAWING
   ObjectsDeleteAll(0, Prefix);
   ObjectsDeleteAll(0, Prefix + "Db_"); 
   
   if(InpDebugMode) PrintFormat("Objects Cleared. ATR[0]: %.5f", atr[0]);
   
   int supplyFound = 0;
   int demandFound = 0;
   
   // 4. SCAN LOOP (Recent -> Past)
   for(int i = 1; i < limit - InpBOSLookback - 10; i++)
   {
      if(supplyFound >= InpMaxZones && demandFound >= InpMaxZones) break;
      
      // --- FILTER 1: IMPULSE DISPLACEMENT ---
      bool isBullish = (rates[i].close > rates[i].open);
      bool validImpulse = true;
      double avgImpulseRange = 0;
      
      for(int c = 0; c < InpImpulseCons; c++)
      {
         int idx = i - c; 
         if(idx < 0) { validImpulse = false; break; } 
         
         double range = rates[idx].high - rates[idx].low;
         bool candleBull = (rates[idx].close > rates[idx].open);
         
         if(candleBull != isBullish) { validImpulse = false; break; }
         if(range < atr[i] * InpImpulseMult) { validImpulse = false; break; }
         
         avgImpulseRange += range;
      }
      
      if(!validImpulse) continue;
      
      // Debug Arrow
      if(InpDebugMode) 
      {
         CreateDebugArrow(rates[i].time, isBullish ? rates[i].low : rates[i].high, isBullish);
      }
      
      // --- FILTER 2: BASE ACCUMULATION ---
      int baseStart = i + 1;
      int baseEnd = -1;
      double baseHigh = -DBL_MAX;
      double baseLow  = DBL_MAX;
      
      for(int k = 0; k < InpBaseMax; k++)
      {
         int idx = baseStart + k;
         if(idx >= limit) break;
         
         double range = rates[idx].high - rates[idx].low;
         double body  = MathAbs(rates[idx].close - rates[idx].open);
         double pct   = (range > 0) ? (body/range)*100.0 : 0;
         
         // Base Rules:
         bool isSmall = (range < atr[idx] * 0.9) || (pct <= InpBaseBodyPct && range < atr[idx]*1.3);
         
         if(isSmall)
         {
            baseEnd = idx;
            if(rates[idx].high > baseHigh) baseHigh = rates[idx].high;
            if(rates[idx].low < baseLow)   baseLow  = rates[idx].low;
         }
         else
         {
            break; 
         }
      }
      
      if(baseEnd == -1) continue;
      
      int baseLen = (baseEnd - baseStart) + 1;
      if(baseLen < InpBaseMin) continue;
      
      // --- FILTER 3: STRUCTURE BREAK ---
      bool structureBroken = false;
      int lookbackIdx = baseEnd + 1;
      
      if(isBullish) // Target: Demand
      {
         double swingHigh = -DBL_MAX;
         for(int s = 0; s < InpBOSLookback; s++)
         {
            if(lookbackIdx + s >= limit) break;
            if(rates[lookbackIdx+s].high > swingHigh) swingHigh = rates[lookbackIdx+s].high;
         }
         
         double impulsePeak = -DBL_MAX;
         for(int c=0; c<InpImpulseCons; c++) impulsePeak = MathMax(impulsePeak, rates[i-c].high);
         
         if(swingHigh > 0 && impulsePeak > swingHigh) structureBroken = true;
         
         if(structureBroken && demandFound < InpMaxZones)
         {
            CreateZone(rates[baseEnd].time, baseHigh, baseLow, true, rates[baseEnd].time); 
            demandFound++;
         }
      }
      else // Target: Supply
      {
         double swingLow = DBL_MAX;
         for(int s = 0; s < InpBOSLookback; s++)
         {
            if(lookbackIdx + s >= limit) break;
            if(rates[lookbackIdx+s].low < swingLow) swingLow = rates[lookbackIdx+s].low;
         }
         
         double impulsePeak = DBL_MAX;
         for(int c=0; c<InpImpulseCons; c++) impulsePeak = MathMin(impulsePeak, rates[i-c].low);
         
         if(swingLow < DBL_MAX && impulsePeak < swingLow) structureBroken = true;
         
         if(structureBroken && supplyFound < InpMaxZones)
         {
            CreateZone(rates[baseEnd].time, baseHigh, baseLow, false, rates[baseEnd].time);
            supplyFound++;
         }
      }
      
      // Jump i to avoid inside-base scanning
      if(baseEnd > i) i = baseEnd;
   }
   
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| Visuals                                                          |
//+------------------------------------------------------------------+
void CreateZone(datetime t1, double top, double bottom, bool isDemand, datetime timeID)
{
   string name = Prefix + (isDemand ? "Dem_" : "Sup_") + TimeToString(timeID);
   if(ObjectFind(0, name) >= 0) return;
   
   // Draw Rectangle
   datetime tEnd = TimeCurrent() + PeriodSeconds(InpTimeframe) * 50; 
   ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, top, tEnd, bottom);
   
   ObjectSetInteger(0, name, OBJPROP_COLOR, isDemand ? InpColorDemand : InpColorSupply);
   ObjectSetInteger(0, name, OBJPROP_FILL, true); 
   ObjectSetInteger(0, name, OBJPROP_BACK, true); 
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, true);
   
   string txt = isDemand ? "DEMAND (Accumulation)" : "SUPPLY (Distribution)";
   ObjectSetString(0, name, OBJPROP_TOOLTIP, txt);
   ObjectSetString(0, name, OBJPROP_TEXT, isDemand ? "D" : "S");
}

void CreateDebugArrow(datetime time, double price, bool isBullish)
{
    string name = Prefix + "Db_" + TimeToString(time);
    ENUM_OBJECT type = isBullish ? OBJ_ARROW_UP : OBJ_ARROW_DOWN;
    
    if(ObjectFind(0, name) >= 0) return;
    
    ObjectCreate(0, name, type, 0, time, price);
    
    if(isBullish) ObjectSetDouble(0, name, OBJPROP_PRICE, price - 0.0005); 
    else          ObjectSetDouble(0, name, OBJPROP_PRICE, price + 0.0005); 
    
    ObjectSetInteger(0, name, OBJPROP_COLOR, isBullish ? clrGreen : clrRed);
    ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
    ObjectSetString(0, name, OBJPROP_TOOLTIP, "Impulse");
}

//+------------------------------------------------------------------+
//| Ongoing Management                                               |
//+------------------------------------------------------------------+
void CheckMitigation()
{
   int total = ObjectsTotal(0, -1, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      string name = ObjectName(0, i, -1, -1);
      // Check prefix
      if(StringFind(name, Prefix) < 0) continue;
      if(StringFind(name, "Db_") >= 0) continue; // Skip debugs
      
      double zTop = ObjectGetDouble(0, name, OBJPROP_PRICE, 0); 
      double zBot = ObjectGetDouble(0, name, OBJPROP_PRICE, 1);
      
      double zHigh = MathMax(zTop, zBot);
      double zLow  = MathMin(zTop, zBot);
      
      string tip = ObjectGetString(0, name, OBJPROP_TOOLTIP);
      bool isDemand = (StringFind(tip, "DEMAND") >= 0);
      
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      
      // 1. Invalidation Check
      bool broken = (isDemand && bid < zLow) || (!isDemand && bid > zHigh);
      if(broken)
      {
         ObjectDelete(0, name);
         continue;
      }
      
      // 2. Mitigation Check
      bool inside = (bid <= zHigh && bid >= zLow);
      if(inside)
      {
         if(InpRemoveTested) ObjectDelete(0, name);
         else
         {
             ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_DOT);
             ObjectSetInteger(0, name, OBJPROP_FILL, false); 
         }
      }
   }
}
