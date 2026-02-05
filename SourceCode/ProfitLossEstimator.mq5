//+------------------------------------------------------------------+
//|                                             ProfitLossEstimator.mq5 |
//|                                  Copyright 2024, Trading-MQL5-Hub |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024, Trading-MQL5-Hub"
#property link      "https://www.mql5.com"
#property version   "2.00"
#property strict

#include <Trade\Trade.mqh>
#include <Controls\Dialog.mqh>
#include <Controls\Label.mqh>
#include <Controls\Edit.mqh>
#include <Controls\Button.mqh>

//--- Input parameters
input double   InpVolume      = 0.1;      // Default Lot (if not calculated)
input color    InpEntryColor  = clrGold;  // Entry Line Color
input color    InpSLColor     = clrRed;   // SL Line Color
input color    InpTPColor     = clrLime;  // TP Line Color

//--- Global variables
string Prefix = "PLE_";
string ObjEntry  = Prefix + "Entry";
string ObjSL     = Prefix + "SL";
string ObjTP     = Prefix + "TP";

//--- UI Panel Class
class CProfitPanel : public CAppDialog
{
private:
   CButton           m_btn_mode;
   CEdit             m_edit_risk;
   CLabel            m_lbl_lots;
   CLabel            m_lbl_risk_val;
   CLabel            m_lbl_reward_val;
   CLabel            m_lbl_rr;
   
   CButton           m_btn_hide;
   CButton           m_btn_trade;
   
   bool              m_lines_visible;
   CTrade            m_trade;
   
public:
                     CProfitPanel(void) { m_lines_visible = true; };
                    ~CProfitPanel(void){};
   virtual bool      Create(const long chart,const string name,const int subwin,const int x1,const int y1,const int x2,const int y2);
   virtual bool      OnEvent(const int id,const long &lparam,const double &dparam,const string &sparam);
   
   void              UpdateValues(double lots, string typeStr, double riskUSD, double rewardUSD, double rr);
   double            GetRiskInput();
   bool              IsPercentageMode();
   void              ToggleMode();
   
   void              ToggleHideLines();
   void              PlaceTrade();
};

bool CProfitPanel::Create(const long chart,const string name,const int subwin,const int x1,const int y1,const int x2,const int y2)
{
   if(!CAppDialog::Create(chart,name,subwin,x1,y1,x2,y2)) return(false);
   
   // Create Controls
   int x_margin = 10;
   int y_curr = 10;
   int row_h = 25;
   int w_full = x2-x1 - 2*x_margin;
   
   // 1. Risk Mode Button
   if(!m_btn_mode.Create(chart, Name()+"BtnMode", subwin, x_margin, y_curr, x_margin+100, y_curr+20)) return(false);
   m_btn_mode.Text("Risk %");
   if(!Add(m_btn_mode)) return(false);
   
   // 2. Risk Edit
   if(!m_edit_risk.Create(chart, Name()+"EditRisk", subwin, x_margin+105, y_curr, x2-x1-x_margin, y_curr+20)) return(false);
   m_edit_risk.Text("0.25");
   m_edit_risk.Color(clrWhite);
   m_edit_risk.ColorBackground(clrBlack);
   m_edit_risk.ColorBorder(clrGray);
   if(!Add(m_edit_risk)) return(false);
   
   y_curr += row_h;
   
   // 3. Lots Result
   if(!m_lbl_lots.Create(chart, Name()+"LblLots", subwin, x_margin, y_curr, w_full, 20)) return(false);
   m_lbl_lots.Text("Lots: ---");
   m_lbl_lots.Color(clrDodgerBlue);
   if(!Add(m_lbl_lots)) return(false);
   
   y_curr += row_h;
   
   // 4. Risk Result
   if(!m_lbl_risk_val.Create(chart, Name()+"LblRisk", subwin, x_margin, y_curr, w_full, 20)) return(false);
   m_lbl_risk_val.Text("Risk: ---");
   m_lbl_risk_val.Color(clrRed);
   if(!Add(m_lbl_risk_val)) return(false);
   
   y_curr += row_h;
   
   // 5. Reward Result
   if(!m_lbl_reward_val.Create(chart, Name()+"LblReward", subwin, x_margin, y_curr, w_full, 20)) return(false);
   m_lbl_reward_val.Text("Reward: ---");
   m_lbl_reward_val.Color(clrDarkGreen);
   if(!Add(m_lbl_reward_val)) return(false);
   
   y_curr += row_h;
   
   // 6. R:R Result
   if(!m_lbl_rr.Create(chart, Name()+"LblRR", subwin, x_margin, y_curr, w_full, 20)) return(false);
   m_lbl_rr.Text("R:R: ---");
   if(!Add(m_lbl_rr)) return(false);
   
   y_curr += row_h + 10; // Extra spacing before buttons
   
   // 7. Buttons (Hide | Trade)
   int btn_w = (w_full - 10) / 2;
   
   if(!m_btn_hide.Create(chart, Name()+"BtnHide", subwin, x_margin, y_curr, x_margin + btn_w, y_curr+30)) return(false);
   m_btn_hide.Text("Hide");
   if(!Add(m_btn_hide)) return(false);
   
   if(!m_btn_trade.Create(chart, Name()+"BtnTrade", subwin, x_margin + btn_w + 10, y_curr, x2-x1-x_margin, y_curr+30)) return(false);
   m_btn_trade.Text("Trade"); // Shortened text to ensure fit
   m_btn_trade.ColorBackground(clrPaleGreen);
   m_btn_trade.Color(clrBlack);
   if(!Add(m_btn_trade)) return(false);
   
   return(true);
}

bool CProfitPanel::OnEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK)
   {
      if(sparam == m_btn_mode.Name())
      {
         ToggleMode();
         return(true);
      }
      if(sparam == m_btn_hide.Name())
      {
         ToggleHideLines();
         return(true);
      }
      if(sparam == m_btn_trade.Name())
      {
         PlaceTrade();
         return(true);
      }
   }
   return(CAppDialog::OnEvent(id, lparam, dparam, sparam));
}

void CProfitPanel::ToggleMode()
{
   if(StringFind(m_btn_mode.Text(), "$") >= 0)
   {
      m_btn_mode.Text("Risk %");
      m_edit_risk.Text("0.25");
   }
   else
   {
      m_btn_mode.Text("Risk $");
      m_edit_risk.Text("0.25");
   }
}

void CProfitPanel::ToggleHideLines()
{
   m_lines_visible = !m_lines_visible;
   long tf = m_lines_visible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS;
   
   ObjectSetInteger(0, ObjEntry, OBJPROP_TIMEFRAMES, tf);
   ObjectSetInteger(0, ObjSL, OBJPROP_TIMEFRAMES, tf);
   ObjectSetInteger(0, ObjTP, OBJPROP_TIMEFRAMES, tf);
   
   m_btn_hide.Text(m_lines_visible ? "Hide" : "Show");
   ChartRedraw(0);
}

void CProfitPanel::PlaceTrade()
{
   double entry = ObjectGetDouble(0, ObjEntry, OBJPROP_PRICE);
   double sl    = ObjectGetDouble(0, ObjSL, OBJPROP_PRICE);
   double tp    = ObjectGetDouble(0, ObjTP, OBJPROP_PRICE);
   
   // Recalculate Lots (Safety)
   double inputVal = GetRiskInput();
   double riskAmountUSD = inputVal;
   if(IsPercentageMode()) riskAmountUSD = AccountInfoDouble(ACCOUNT_BALANCE) * (inputVal / 100.0);
   
   double slDist = MathAbs(entry - sl);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   
   if(slDist < tickSize || tickValue <= 0) 
   {
      Print("Invalid Trade Parameters");
      MessageBox("Invalid Trade Parameters (Tick Value/Size issue)", "Error", MB_ICONERROR);
      return;
   }
   
   double lots = riskAmountUSD / ((slDist / tickSize) * tickValue);
   double volStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   lots = MathFloor(lots / volStep) * volStep;
   
   double minVol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxVol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(lots < minVol) lots = minVol;
   if(lots > maxVol) lots = maxVol;
   
   // Determine Type
   ENUM_ORDER_TYPE orderType;
   double price = entry;
   double currentAsk = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double currentBid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   
   bool isBuy = (sl < entry);
   
   if(isBuy)
   {
      if(price > currentAsk) orderType = ORDER_TYPE_BUY_STOP;
      else if(price < currentAsk) orderType = ORDER_TYPE_BUY_LIMIT;
      else orderType = ORDER_TYPE_BUY; 
   }
   else // Sell
   {
      if(price < currentBid) orderType = ORDER_TYPE_SELL_STOP;
      else if(price > currentBid) orderType = ORDER_TYPE_SELL_LIMIT;
      else orderType = ORDER_TYPE_SELL;
   }
   
   // Execution
   m_trade.SetExpertMagicNumber(123456);
   
   if(!m_trade.OrderOpen(_Symbol, orderType, lots, 0.0, price, sl, tp, ORDER_TIME_GTC, 0, "PLE trade"))
   {
      Print("Trade Failed: ", m_trade.ResultRetcode(), " - ", m_trade.ResultRetcodeDescription());
      MessageBox("Trade Failed: " + m_trade.ResultRetcodeDescription(), "Error", MB_ICONERROR);
   }
   else
   {
      Print("Trade Placed Successfully");
      // Optional: Play sound or visual cue
   }
}

double CProfitPanel::GetRiskInput()
{
   return StringToDouble(m_edit_risk.Text());
}

bool CProfitPanel::IsPercentageMode()
{
   return (StringFind(m_btn_mode.Text(), "%") >= 0);
}

void CProfitPanel::UpdateValues(double lots, string typeStr, double riskUSD, double rewardUSD, double rr)
{
   m_lbl_lots.Text(StringFormat("Lots: %.2f (%s)", lots, typeStr));
   m_lbl_risk_val.Text(StringFormat("Loss: $%.2f", riskUSD));
   m_lbl_reward_val.Text(StringFormat("Profit: $%.2f", rewardUSD));
   m_lbl_rr.Text(StringFormat("R:R Ratio: %.2f", rr));
}

// Global Instance
CProfitPanel ExtDialog;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   CreateLines();
   
   int w = 230; 
   int h = 240;
   
   int x1 = 100;
   int y1 = 40;
   
   if(!ExtDialog.Create(0, "Profit Loss Estimator", 0, x1, y1, x1+w, y1+h))
      return(INIT_FAILED);
   ExtDialog.Run();
   
   UpdateCalculations();
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   ExtDialog.Destroy(reason);
   
   // Always remove lines on Remove, but keep on parameter change
   if(reason == REASON_REMOVE || reason == REASON_CHARTCHANGE)
   {
      ObjectDelete(0, ObjEntry);
      ObjectDelete(0, ObjSL);
      ObjectDelete(0, ObjTP);
   }
  }

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//------------------------------------------------------------------+
void OnTick()
  {
  }

//+------------------------------------------------------------------+
//| ChartEvent function                                              |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
  {
   // Pass events to Dialog
   ExtDialog.OnEvent(id, lparam, dparam, sparam);
   
   // Handle drag or property change of LINES
   if(id == CHARTEVENT_OBJECT_DRAG || id == CHARTEVENT_OBJECT_ENDEDIT || id == CHARTEVENT_CHART_CHANGE)
     {
       // If the Edit box on dialog changed, we must recalculate too
       if(StringFind(sparam, "EditRisk") >= 0)
       {
          UpdateCalculations();
       }
       else
       {
          UpdateCalculations();
       }
     }
  }

//+------------------------------------------------------------------+
//| Create the estimation lines                                      |
//+------------------------------------------------------------------+
void CreateLines()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   
   if(ObjectFind(0, ObjEntry) < 0) 
     {
      ObjectCreate(0, ObjEntry, OBJ_HLINE, 0, 0, bid);
      ObjectSetInteger(0, ObjEntry, OBJPROP_COLOR, InpEntryColor);
      ObjectSetInteger(0, ObjEntry, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, ObjEntry, OBJPROP_SELECTABLE, true);
      ObjectSetInteger(0, ObjEntry, OBJPROP_SELECTED, true);
      ObjectSetString(0, ObjEntry, OBJPROP_TEXT, "ENTRY");
     }

   if(ObjectFind(0, ObjSL) < 0) 
     {
      ObjectCreate(0, ObjSL, OBJ_HLINE, 0, 0, bid - 200 * point);
      ObjectSetInteger(0, ObjSL, OBJPROP_COLOR, InpSLColor);
      ObjectSetInteger(0, ObjSL, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, ObjSL, OBJPROP_STYLE, STYLE_DASH);
      ObjectSetInteger(0, ObjSL, OBJPROP_SELECTABLE, true);
      ObjectSetInteger(0, ObjSL, OBJPROP_SELECTED, true);
      ObjectSetString(0, ObjSL, OBJPROP_TEXT, "SL");
     }

   if(ObjectFind(0, ObjTP) < 0) 
     {
      ObjectCreate(0, ObjTP, OBJ_HLINE, 0, 0, bid + 400 * point);
      ObjectSetInteger(0, ObjTP, OBJPROP_COLOR, InpTPColor);
      ObjectSetInteger(0, ObjTP, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, ObjTP, OBJPROP_STYLE, STYLE_DASH);
      ObjectSetInteger(0, ObjTP, OBJPROP_SELECTABLE, true);
      ObjectSetInteger(0, ObjTP, OBJPROP_SELECTED, true);
      ObjectSetString(0, ObjTP, OBJPROP_TEXT, "TP");
     }
     
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Update Calculations and Text                                     |
//+------------------------------------------------------------------+
void UpdateCalculations()
  {
   double entry = ObjectGetDouble(0, ObjEntry, OBJPROP_PRICE);
   double sl    = ObjectGetDouble(0, ObjSL, OBJPROP_PRICE);
   double tp    = ObjectGetDouble(0, ObjTP, OBJPROP_PRICE);
   
   if(entry <= 0 || sl <= 0 || tp <= 0) return;

   // 1. Determine Direction
   ENUM_ORDER_TYPE type = ORDER_TYPE_BUY;
   string typeStr = "BUY";
   
   if(sl > entry) 
     {
      type = ORDER_TYPE_SELL;
      typeStr = "SELL";
     }
   
   // 2. Get Risk Input from Dialog
   double inputVal = ExtDialog.GetRiskInput();
   bool isPct = ExtDialog.IsPercentageMode();
   
   double riskAmountUSD = 0;
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   
   if(isPct)
      riskAmountUSD = balance * (inputVal / 100.0);
   else
      riskAmountUSD = inputVal;

   // 3. Calculate Lot Size
   double slDist = MathAbs(entry - sl);
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   
   double calculatedLots = 0;
   if(slDist > point && tickSize > 0 && tickValue > 0)
     {
         double slTicks = slDist / tickSize;
         calculatedLots = riskAmountUSD / (slTicks * tickValue);
     }
   
   double volStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double volMin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double volMax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   
   calculatedLots = MathFloor(calculatedLots / volStep) * volStep;
   
   if(calculatedLots < volMin) calculatedLots = volMin;
   if(calculatedLots > volMax) calculatedLots = volMax;

   // 4. Calculate Expected Profit
   double profitUSD = 0;
   if(!OrderCalcProfit(type, _Symbol, calculatedLots, entry, tp, profitUSD))
      profitUSD = 0;
      
   double actualRiskUSD = 0;
   if(!OrderCalcProfit(type, _Symbol, calculatedLots, entry, sl, actualRiskUSD))
      actualRiskUSD = 0;

   // R:R Ratio
   double riskAbs = MathAbs(actualRiskUSD);
   double rewardAbs = MathAbs(profitUSD);
   double rr = (riskAbs > 0.00001) ? rewardAbs / riskAbs : 0.0;

   // 5. Update Dialog
   ExtDialog.UpdateValues(calculatedLots, typeStr, riskAbs, rewardAbs, rr);

   ChartRedraw(0);
  }
//+------------------------------------------------------------------+
