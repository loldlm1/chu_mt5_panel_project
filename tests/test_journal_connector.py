"""Source-level safeguards, not an MQL5 compiler or terminal simulation."""
from pathlib import Path
import unittest
import hashlib
import json

ROOT = Path(__file__).resolve().parents[1]
EA = ROOT / 'Experts/Chu_Sniper_Manager.mq5'
MODULES = ROOT / 'Experts/ChuSniper'


class ConnectorSourceTests(unittest.TestCase):
    def test_connector_is_opt_in_and_hooks_are_isolated(self):
        source = EA.read_text()
        self.assertIn('#include "ChuSniper/JournalConnector.mqh"', source)
        connector = (MODULES / 'JournalConnector.mqh').read_text()
        self.assertIn('input bool JournalEnabled=false;', (MODULES / 'JournalFacts.mqh').read_text())
        timer = source.split('void OnTimer()', 1)[1].split('void OnChartEvent', 1)[0]
        self.assertLess(timer.index('UpdateTrailingStops();'), timer.index('JournalTimer();'))
        self.assertLess(timer.index('SavePanelState();'), timer.index('JournalTimer();'))
        callback = source.split('void OnTradeTransaction', 1)[1]
        self.assertIn('JournalCapture(trans);', callback)
        capture = connector.split('void JournalCapture(', 1)[1].split('\n}', 1)[0]
        for forbidden in ('WebRequest', 'FileOpen', 'HistorySelect', 'OrderSend', 'Sleep('):
            self.assertNotIn(forbidden, capture)

    def test_position_and_request_callbacks_only_invalidate_live_inventory(self):
        connector = (MODULES / 'JournalConnector.mqh').read_text()
        capture = connector.split('void JournalCapture(', 1)[1].split('\n}', 1)[0]
        live_only = 'if(trans.type==TRADE_TRANSACTION_REQUEST || trans.type==TRADE_TRANSACTION_POSITION) return;'
        self.assertLess(capture.index('journalEpoch++;'), capture.index(live_only))
        self.assertLess(capture.index(live_only), capture.index('journalHistoryInvalidated=true;'))
        self.assertLess(capture.index('journalHistoryInvalidated=true;'), capture.index('if(trans.deal==0'))
        history = connector.split('bool JournalHistoryStep(', 1)[1].split('\n}', 1)[0]
        self.assertNotIn('journalEpoch', history)
        self.assertIn('phase>=2 && journalHistoryInvalidated', history)
        live = connector.split('bool JournalLiveCurrent(', 1)[1].split('\n}', 1)[0]
        self.assertIn('journalLiveEpoch==journalEpoch', live)

    def test_connector_modules_do_not_trade(self):
        modules = list(MODULES.glob('Journal*.mqh'))
        self.assertGreaterEqual(len(modules), 3)
        for module in modules:
            source = module.read_text()
            for forbidden in ('OrderSend(', 'OrderSendAsync(', 'trade.Buy(', 'trade.Sell(',
                              'PositionClose(', 'PositionModify(', 'OrderDelete('):
                self.assertNotIn(forbidden, source, module.name)

    def test_persistent_bounded_queue_and_ack_before_removal(self):
        storage = (MODULES / 'JournalStorage.mqh').read_text()
        self.assertIn('64*1024*1024', storage)
        self.assertIn('FileFlush(', storage)
        self.assertIn('FileMove(', storage)
        connector = (MODULES / 'JournalConnector.mqh').read_text()
        send = connector.split('bool JournalSendQueued(', 1)[1].split('\n}', 1)[0]
        self.assertLess(send.index('JournalAckMatches('), send.index('JournalRemovePacket('))
        self.assertIn('JournalReserveVersion(', storage)

    def test_existing_trade_paths_are_byte_identical_except_hooks(self):
        def git_blob(text):
            value = text.encode('utf-8')
            return hashlib.sha1(f'blob {len(value)}\0'.encode() + value).hexdigest()
        ea = EA.read_text()
        # Both projections now require known costs. Restore the original
        # explicit TP argument for the historical trade-path comparison.
        seed = 'double level=CalculateBreakEvenPrice(rows,direction);'
        self.assertEqual(ea.count(seed), 2)
        tp_start = ea.index('   if(k=="tp")')
        self.assertEqual(ea[tp_start:].count(seed), 1)
        ea = ea[:tp_start] + ea[tp_start:].replace(seed, 'double level=CalculateBreakEvenPrice(rows,direction,true);')
        for tag in ('BE', 'TP'):
            activation = (
                '         bool complete=false;\n'
                '         int direction=ResolveBEActivationSide(tradeSide,complete);\n'
                '         PositionRow rows[];\n'
                '         int count=direction==0?0:CollectManagedPositionsForSide(rows,direction);\n'
                f'         if(!complete || count<0)csmPanelStatus="{tag}: alcance sin verificar";\n'
                '         else if(count>0)'
            )
            self.assertEqual(ea.count(activation), 1)
            ea = ea.replace(activation,
                            '         int direction=ResolveBEActivationSide(tradeSide);\n'
                            '         PositionRow rows[];\n'
                            '         if(direction!=0 && CollectManagedPositionsForSide(rows,direction)>0)')
        # Normalize reviewed panel changes at the event boundaries.
        layer_changes = [
            ('if(PanelHit(k,(int)lp,(int)dp)) ApplyPreviewedBE();',
             'if(PanelHit(k,(int)lp,(int)dp) && ManagementApplyEnabled(false)) ApplyBreakEvenStops();'),
            ('   for(int i=0;i<ArraySize(trailingPositions);i++)trailingPositions[i].retryAfter=0;',
             '   ArrayResize(trailingRetryAfter,0);'),
            ('ArrayResize(trailingPositions,0);',
             'ArrayResize(trailingPositionTickets,0);ArrayResize(favorablePrices,0);ArrayResize(trailingRetryAfter,0);'),
            ('if(!TradePermissionsAllowed())\n'
             '      {closeConfirmationDeadline=0;csmPanelStatus="Trading no permitido: requiere hedging y permisos";}',
             'if(!TradePermissionsAllowed()) csmPanelStatus="Trading no permitido: requiere hedging y permisos";'),
            ('      else CloseManagedPositions(true);',
             '      else if(closeConfirmationDeadline>GetTickCount64()){closeConfirmationDeadline=0;CloseManagedPositions(true);}\n'
             '      else closeConfirmationDeadline=GetTickCount64()+4000;'),
            ('SetPanelInputText("points",DoubleToString(stopDistancePoints,16),true);',
             'SetPanelInputText("points",DoubleToString(stopDistancePoints,16));'),
            ('SetPanelInputText(k,PanelInputRaw(k),true);', 'SetPanelInputText(k,PanelInputRaw(k));'),
            ('   historyArrowCount=0;\n', ''),
            ('''   // A Manager drag owns the pointer. Lift the existing controls only,
   // without rebuilding the draft or interrupting the drag.
   if(historyArrowCount<0 && (chartLineDragging || panelGesture!=0))
   {
      RefreshPanelLayer();
      ChartRedraw();
   }
''', ''),
            ('if(id==CHARTEVENT_CHART_CHANGE){historyArrowCount=-1;panelDirty=true;return;}',
             'if(id==CHARTEVENT_CHART_CHANGE){panelDirty=true;return;}'),
            ('   {\n      InvalidatePositionFeeCache();\n      historyArrowCount=-1;\n   }\n',
             '      InvalidatePositionFeeCache();\n'),
        ]
        for updated, previous in layer_changes:
            self.assertEqual(ea.count(updated), 1)
            ea = ea.replace(updated, previous)
        start = '   if(!StartPanelTimer())return INIT_FAILED;\n'
        qa_guard = '#ifdef CHU_JOURNAL_QA\n   if(!SupportedTradingAccount())return INIT_FAILED;\n#endif\n'
        self.assertIn(qa_guard + start, ea)
        ea = ea.replace(qa_guard, '')
        stop = '   if(!panelTimerActive)return;\n   EventKillTimer();panelTimerActive=false;'
        self.assertEqual(ea.count(start), 1)
        self.assertEqual(ea.count(stop), 1)
        self.assertLess(ea.index(start), ea.index('ApplyPandoraChartStyle('))
        cleanup = '   GuardianClientShutdown();\n   JournalShutdown();'
        self.assertEqual(ea.count(cleanup), 1)
        ea = ea.replace(cleanup, '   JournalShutdown();')
        ea = ea.replace('   ChuInitializeLicense(JournalEnabled);', '   ChuInitializeLicense();')
        ea = ea.replace('   if(!JournalSyncReady(now)){GuardianKnownConnectorFailure();return;}\n', '')
        ea = ea.replace(start, '').replace(stop, '   EventKillTimer();')
        ea = ea.replace('   GuardianClientInit();\n', '   GuardianClientInit();\n   EventSetMillisecondTimer(250);\n')
        for hook in ('#include "ChuSniper/GuardianOrders.mqh"\n', '   GuardianClientInit();\n', '   GuardianKnownConnectorFailure();\n   GuardianRecoverOnTimer(now);\n   GuardianFlushDeferredAudit();\n   GuardianObserveExternal(now);\n   GuardianPublishConsumption(now);\n   if(GuardianRefresh(now)) return;\n   if(GuardianFlushAudit(now)) return;\n', '   JournalTimer();\n   GuardianKnownConnectorFailure();\n'):
            self.assertIn(hook,ea)
            ea=ea.replace(hook,'   JournalTimer();\n' if hook.startswith('   JournalTimer') else '',1)
        for line in ('#include "ChuSniper/JournalConnector.mqh"', '   JournalInit();',
                     '   JournalShutdown();', '   JournalTimer();', '   JournalCapture(trans);'):
            self.assertEqual(ea.count(line + '\n'), 1)
            ea = ea.replace(line + '\n', '')
        ea = ea.replace('#property version "0.210"', '#property version "0.180"')
        previous = '      string previousStatus=csmPanelStatus;\n'
        repaint = 'RenderAfterPanelEdit(previousStatus);return;'
        self.assertEqual(ea.count(previous), 1)
        self.assertEqual(ea.count(repaint), 3)
        ea = ea.replace(previous, '').replace(repaint, 'RenderPanel();return;')
        for tag, tp in [('BE', 'false'), ('TP', 'true')]:
            hint = f'csmPanelStatus=PendingProjectionStatus({tp});'
            self.assertEqual(ea.count(hint), 1)
            ea = ea.replace(hint, f'csmPanelStatus="{tag} "+{tag}SideCaption()+" proyectado: pendiente de aplicar";')
        self.assertEqual(git_blob(ea), 'd7b84ce43ebce6a7b09b10cdabd02aaf377488eb')
        orders = (MODULES / 'Orders.mqh').read_text()
        self.assertEqual(orders.count('OrderSend('), 3)
        self.assertEqual(orders.count('trade.OrderDelete('), 1)
        self.assertEqual(orders.count('JournalAcceptedEntry('), 2)
        initial = orders.split('bool SendProtectedEntry(', 1)[1].split('void SubmitQuickMarket(', 1)[0]
        self.assertLess(initial.index('GuardianReadyToSend(request,guard)'), initial.index('EntryScopeCurrent(request,guard,individual)'))
        self.assertLess(initial.index('EntryScopeCurrent(request,guard,individual)'), initial.index('OrderSend(request,result)'))
        edit = orders.split('void AdjustBrokerPendingOrder(', 1)[1]
        for sequence in (
            ('OrderCheck(modify,check)', 'GuardianReadyToSend(guardianCandidate,guard)',
             'ConfirmPreparedPending(ticket,original,guard)', 'OrderSend(modify,result)'),
            ('OrderCheck(request,check)', 'GuardianReadyToSend(request,replacementGuard,ticket)',
             'ConfirmPreparedPending(ticket,original,replacementGuard)', 'trade.OrderDelete(ticket)',
             'GuardianReplacementCancelled(ticket,volume)', 'GuardianReadyToSend(request,replacementGuard,ticket,true)',
             'EntryScopeCurrent(request,replacementGuard,false)', 'OrderSend(request,result)',
             'GuardianFinish(replacementGuard,placed,result)',
             'VerifyEntryProtection(request,result,observed,partial,brokerStart,ticket)',
             'JournalAcceptedEntry(request,observed,ticket)'),
        ):
            offsets = [edit.index(call) for call in sequence]
            self.assertEqual(offsets, sorted(offsets))
        orders = self._normalize_checked_reads(orders, git_blob)
        # Normalize only the reviewed 0.20.2 edits. Keep the original trade
        # path digest so this still catches new sends or reordered checks.
        # Pin only the changed post-send verification and reporting blocks.
        # Restore their original text before checking the trade path digest.
        for start, end, digest, previous in (
            ('// Judge each matched leg on its own.', 'bool IndividualEntryAllowed(',
             'd1a6fb03d5476725f16b047ddcc3b619a31648e4', '''int VerifyEntryProtection(const MqlTradeRequest &request,const MqlTradeResult &result)
{
   if(result.deal>0 && HistoryDealSelect(result.deal))
   {
      ulong identifier=(ulong)HistoryDealGetInteger(result.deal,DEAL_POSITION_ID);
      if(identifier>0)
         for(int i=0;i<PositionsTotal();i++)
         {
            if(!PositionGetTicket(i) || (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=identifier ||
               PositionGetString(POSITION_SYMBOL)!=_Symbol || PositionGetInteger(POSITION_MAGIC)!=(long)Magic) continue;
            return ProtectionMatch(PositionGetDouble(POSITION_SL),PositionGetDouble(POSITION_TP),request);
         }
      return 0;
   }
   if(PendingEntryType(request.type) && result.order>0 && OrderSelect(result.order) &&
      OrderGetString(ORDER_SYMBOL)==_Symbol && OrderGetInteger(ORDER_MAGIC)==(long)Magic)
      return ProtectionMatch(OrderGetDouble(ORDER_SL),OrderGetDouble(ORDER_TP),request);
   return 0;
}
'''),
            ('   bool accepted=sent && EntryAccepted(', '   if(!accepted)',
             'b050e3d0d9502185ccd8ec3a99679be4c1dcac97', '''   bool accepted=sent && (result.retcode==TRADE_RETCODE_DONE || result.retcode==TRADE_RETCODE_DONE_PARTIAL ||
                          result.retcode==TRADE_RETCODE_PLACED);
'''),
            ('   MqlTradeResult observed={};bool partial=false;', '   else if(protection==-2)',
             '6c44589741d485c71937d142302441cae0d17048', '''   int protection=VerifyEntryProtection(request,result);
   if(protection==-1) csmPanelStatus="ALERTA: broker sin SL/TP; revisa posicion!";
'''),
            ('   else csmPanelStatus=caption+(', '   if(adjusted && protection>=0',
             '9dc724c857b07d7c3e82b0d9aa82b34e3633a0a2', '''   else csmPanelStatus=caption+(result.retcode==TRADE_RETCODE_PLACED?": pendiente protegida":
                                  result.retcode==TRADE_RETCODE_DONE_PARTIAL?": parcial protegida":": protegida")+
       " | Riesgo est. "+PanelNumberText(loss);
'''),
            ('      if(changed && (result.retcode', '      else csmPanelStatus=BrokerFailureStatus("cambio",result);',
             'b4210369dc77634044dcd47fd8ffcf07f1114100', '''      if(changed && (result.retcode==TRADE_RETCODE_DONE || result.retcode==TRADE_RETCODE_NO_CHANGES))
      {
         bool verified=IsManagedPendingOrder(ticket) &&
            (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE)==newType &&
            !PriceChanged(OrderGetDouble(ORDER_PRICE_OPEN),price,b) &&
            ProtectionMatch(OrderGetDouble(ORDER_SL),OrderGetDouble(ORDER_TP),modify)==1;
         csmPanelStatus=verified?StringFormat("Pendiente #%I64u modificada",ticket):
            "Pendiente aceptada: niveles no verificados; revisar";
      }
'''),
            ('   if(placed && EntryAccepted(', '         protection<0?"ALERTA: reemplazo',
             '5b91efe0601283cf3a8422a9924c3ab942010b8e', '''   if(placed && (result.retcode==TRADE_RETCODE_PLACED || result.retcode==TRADE_RETCODE_DONE))
   {
      ForgetPriceLevel(key);
      int protection=VerifyEntryProtection(request,result);
      if(!replacementGuard.protectedMode) JournalAcceptedEntry(request,result,ticket);
      csmPanelStatus=protection==1?StringFormat("Pendiente #%I64u sustituida por #%I64u",ticket,result.order):
'''),
        ):
            first = orders.index(start)
            last = orders.index(end, first)
            self.assertEqual(git_blob(orders[first:last]), digest)
            orders = orders[:first] + previous + orders[last:]
        # Verify the exact final inventory checks before restoring the
        # original entry signatures and guard for the historical digest.
        for start, end, expected, original in (
            ('bool IndividualEntryAllowed(', '   MqlTradeCheckResult check={};', '2da803b6b6b292e4d042bcfc9f2c04e3eb3ff64f',
             'bool SendProtectedEntry(MqlTradeRequest &request,const string caption,const double loss,const bool adjusted)\n{\n'),
            ('   if(!EntryScopeCurrent(request,guard,individual))', '   long brokerStart=guard.', 'c68d4fb1ac07449f7197c095363868fe4636d90c', ''),
            ('   if(!EntryScopeCurrent(request,replacementGuard,false))', '   long brokerStart=replacementGuard.', '696fc77189e123ba7ca1f9ceba33e26208fa23b5', ''),
            ('   if(!groupMode && !IndividualEntryAllowed(tradeSide))', '   MqlTradeRequest request={};', 'af2f3e9590bff8bd9a776fc6b5bd88e383cb9f8e',
             '   PositionRow rows[];\n   if(CollectManagedPositions(rows)>0 && !groupMode){csmPanelStatus="Activa Grupo para agregar entradas";return;}\n'),
        ):
            first = orders.index(start)
            last = orders.index(end, first)
            self.assertEqual(git_blob(orders[first:last]), expected)
            orders = orders[:first] + original + orders[last:]
        # Both earlier license checks now use the same warning as final scope.
        warning = 'StringFormat("ALERTA: #%I64u eliminada; licencia no valida; nueva NO creada",ticket)'
        declaration = f'   const string licenseFailure={warning};\n'
        self.assertEqual(orders.count(declaration), 1)
        orders = orders.replace(declaration, '')
        self.assertEqual(orders.count('licenseFailure'), 2)
        orders = orders.replace('licenseFailure', warning)
        manual = 'SendProtectedEntry(request,OrderTypeCaption(type),loss,false,!groupMode)'
        self.assertEqual(orders.count(manual), 1)
        orders = orders.replace(manual, 'SendProtectedEntry(request,OrderTypeCaption(type),loss,false)')
        # Protected receipts must use the durable sample. Classic mode
        # still samples the quote immediately before each send.
        for result, guard in (('sent', 'guard'), ('placed', 'replacementGuard')):
            send = f'   bool {result}=OrderSend(request,result);'
            sampled = f'   long brokerStart={guard}.protectedMode?(long){guard}.reservation.brokerStart:(long)TimeCurrent();\n' + send
            self.assertEqual(orders.count(sampled), 1)
            orders = orders.replace(sampled, send)
        panel_hooks = [
            ('   }\n'
             '   // Report the raw reply. A returned ticket is not a verified association.\n'
             '   PrintFormat("CSM: %s original=%I64u order=%I64u deal=%I64u",csmPanelStatus,ticket,result.order,result.deal);',
             '      Print("Chu Sniper Manager: ",csmPanelStatus);\n   }'),
            ('      BrokerEntryOrder before={};\n'
             '      ReadEntryOrder(ticket,true,modify.symbol,modify.magic,newType,before);\n', ''),
            ('      modify.type_filling=ORDER_FILLING_RETURN;\n', ''),
            ('SameBrokerVolume(lot,desired)', 'MathAbs(lot-desired)<1e-8'),
            ('SameBrokerVolume(lot,budget)', 'MathAbs(lot-budget)<1e-8'),
            ('   // The quote or the license may have changed since the last full repaint.\n'
             '   if(PanelInputText("send")!="Confirmar "+OrderTypeCaption(type))\n'
             '   {csmPanelStatus="Revisa la orden | confirma de nuevo";return;}\n', ''),
            ('ParseNonnegativePanelDecimal(PanelInputRaw("riskval"),desired)',
             'ReadPanelDecimal("riskval",desired)'),
            ('BrokerFailureStatus(caption,result)',
             'StringFormat("%s: %u %s; revisa broker",caption,result.retcode,result.comment)'),
            ('BrokerFailureStatus("cambio",result)', '"No se pudo modificar: "+result.comment'),
            ('MqlTradeResult deletion={};trade.Result(deletion);\n'
             '      csmPanelStatus=BrokerFailureStatus("cancelacion",deletion)',
             'csmPanelStatus="Pendiente original no eliminada: "+trade.ResultRetcodeDescription()'),
            ('// Cancellation succeeded. Never retry an unconfirmed replacement.\n'
             '      csmPanelStatus=BrokerFailureStatus("reemplazo",result,ticket)',
             '// Never auto-retry: cancellation succeeded, replacement did not.\n'
             '      csmPanelStatus=StringFormat("ALERTA: #%I64u eliminada; nueva orden NO creada (%u): %s",\n'
             '                                   ticket,result.retcode,result.comment)'),
        ]
        for updated, previous in panel_hooks:
            self.assertEqual(orders.count(updated), 1)
            orders = orders.replace(updated, previous)
        guardian_hooks = [
            ('   GuardianAttempt guard;\n   if(!GuardianBegin(request,guard)) return false;\n', ''),
            ('   GuardianTagRequest(request,guard);\n   if(!GuardianReadyToSend(request,guard)) return false;\n', ''),
            ('   GuardianFinish(guard,sent,result);\n', ''),
            ('      MqlTradeRequest guardianCandidate=modify;guardianCandidate.type=newType;guardianCandidate.volume=volume;\n      bool guardianNeeded=!GuardianPendingReduces(_Symbol,buy,volume,oldPrice,oldStop,price,stop);\n      GuardianAttempt guard;\n      if(guardianNeeded && (!GuardianBegin(guardianCandidate,guard,ticket) || !GuardianReadyToSend(guardianCandidate,guard))) return;\n', ''),
            ('      if(!guardianNeeded && !ChuRequireEntryLicense()) return;\n', ''),
            ('      if(guardianNeeded) GuardianFinish(guard,changed,result);\n', ''),
            ('   GuardianAttempt replacementGuard;\n   if(!GuardianBegin(request,replacementGuard,ticket) || !GuardianReadyToSend(request,replacementGuard,ticket)) return;\n', ''),
            ('      GuardianCancelUnsent(replacementGuard);\n', ''),
            ('''   if(!GuardianReplacementCancelled(ticket,volume))
   {GuardianCancelUnsent(replacementGuard);csmPanelStatus="ALERTA: cancelacion no reconciliada; nueva NO creada";return;}
   GuardianTagRequest(request,replacementGuard);
   if(!GuardianReadyToSend(request,replacementGuard,ticket,true))
   {
      csmPanelStatus=chuLicenseStatus==CHU_LICENSE_VALID?"ALERTA: pendiente eliminada; Guardian bloqueo reemplazo":
         StringFormat("ALERTA: #%I64u eliminada; licencia no valida; nueva NO creada",ticket);
      Print("Chu Sniper Manager: ",csmPanelStatus);
      return;
   }
''', ''),
            ('   GuardianFinish(replacementGuard,placed,result);\n', ''),
        ]
        for hook,replacement in guardian_hooks:
            self.assertIn(hook,orders)
            orders=orders.replace(hook,replacement)
        for line in ('   if(!guard.protectedMode) JournalAcceptedEntry(request,observed);', '      if(!replacementGuard.protectedMode) JournalAcceptedEntry(request,result,ticket);'):
            self.assertEqual(orders.count(line + '\n'), 1)
            orders = orders.replace(line + '\n', '')
        self.assertEqual(git_blob(orders), '50c06b33523683befa458ca4bcab29060019ccfb')

    def _normalize_checked_reads(self, orders, git_blob):
        # Keep the original trade-path digest independent of the approved
        # broker-read changes. Check the exact new blocks before restoring
        # their predecessors for that comparison.
        for start, end, digest, previous in (
            ('int ProtectionMatch(', '// Judge each matched',
             'c951cfc37671da858895b9785a012c75643bad5a', '''int ProtectionMatch(const double sl,const double tp,const MqlTradeRequest &request)
{
   if((request.sl>0 && sl<=0) || (request.tp>0 && tp<=0)) return -1;
   if(!MathIsValidNumber(sl) || !MathIsValidNumber(tp) || sl<0 || tp<0 ||
      (request.sl==0 && sl!=0) || (request.tp==0 && tp!=0)) return -2;
   BrokerRules b;
   if(!ReadBrokerRules(b)) return 0;
   if(PriceChanged(sl,request.sl,b) || PriceChanged(tp,request.tp,b)) return -2;
   return 1;
}
'''),
            ('// A pending edit preserves', 'void AdjustBrokerPendingOrder(',
             '7098fecaf03ef1846ef2d32c05e0b7abd7030d54', ''),
            ('   PendingSource original;', '   MqlTick quote;BrokerRules b;',
             '060a80aaa24955d92c8d577178114ab0c1d1a839', '''   if(ticket==0 || !IsManagedPendingOrder(ticket))
   {
      csmPanelStatus="Pendiente ya no disponible o fuera del alcance";
      return;
   }
   ENUM_ORDER_TYPE oldType=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
   bool buy=(oldType==ORDER_TYPE_BUY_STOP || oldType==ORDER_TYPE_BUY_LIMIT);
   double oldPrice=OrderGetDouble(ORDER_PRICE_OPEN);
   double volume=OrderGetDouble(ORDER_VOLUME_CURRENT);
   double oldStop=OrderGetDouble(ORDER_SL),oldTarget=OrderGetDouble(ORDER_TP);
   if(MathAbs(oldPrice-expectedEntry)>_Point/2 || MathAbs(oldStop-expectedSL)>_Point/2 ||
      MathAbs(oldTarget-expectedTP)>_Point/2)
   {
      csmPanelStatus="Pendiente cambio en broker; vuelve a arrastrar";
      return;
   }
   ENUM_ORDER_TYPE_TIME timeType=(ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME);
   datetime expiration=(datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
   string comment=OrderGetString(ORDER_COMMENT);
'''),
            ('      if(!PendingUnchanged(ticket,original))\n', '      {csmPanelStatus="Pendiente cambio en broker";return;}',
             'cc9955c7b4b1f867eb09b28511d24c0fb2d7cb1d', '''      if(!IsManagedPendingOrder(ticket) || PriceChanged(OrderGetDouble(ORDER_PRICE_OPEN),oldPrice,b) ||
         PriceChanged(OrderGetDouble(ORDER_SL),oldStop,b) || PriceChanged(OrderGetDouble(ORDER_TP),oldTarget,b) ||
         (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE)!=oldType ||
         MathAbs(OrderGetDouble(ORDER_VOLUME_CURRENT)-volume)>1e-8 ||
         (ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME)!=timeType ||
         (datetime)OrderGetInteger(ORDER_TIME_EXPIRATION)!=expiration)
'''),
            ('   if(!PendingUnchanged(ticket,original))\n   {', '   {\n      csmPanelStatus="Pendiente cambio en broker: reintenta manualmente";',
             '835a447fce0f4a1acd856486233132a7c2e817af', '''   if(!IsManagedPendingOrder(ticket) ||
      (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE)!=oldType ||
      MathAbs(OrderGetDouble(ORDER_PRICE_OPEN)-oldPrice)>_Point/2 ||
      MathAbs(OrderGetDouble(ORDER_VOLUME_CURRENT)-volume)>1e-8 ||
      MathAbs(OrderGetDouble(ORDER_SL)-oldStop)>_Point/2 ||
      MathAbs(OrderGetDouble(ORDER_TP)-oldTarget)>_Point/2 ||
      (ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME)!=timeType ||
      (datetime)OrderGetInteger(ORDER_TIME_EXPIRATION)!=expiration)
'''),
        ):
            first = orders.index(start)
            last = orders.index(end, first)
            self.assertEqual(git_blob(orders[first:last]), digest)
            orders = orders[:first] + previous + orders[last:]
        for updated, previous in (
            ('   ResetLastError();\n   if(OrderGetString(ORDER_SYMBOL)', '   if(OrderGetString(ORDER_SYMBOL)'),
            ('return GetLastError()==0 && (type==ORDER_TYPE_BUY_STOP', 'return type==ORDER_TYPE_BUY_STOP'),
            ('type==ORDER_TYPE_SELL_LIMIT);', 'type==ORDER_TYPE_SELL_LIMIT;'),
            ('      double entry=OrderGetDouble(ORDER_PRICE_OPEN);\n'
             '      if(GetLastError()!=0 || !MathIsValidNumber(entry) || entry<=0)continue;\n', ''),
            ('DrawPriceLevel(key,entry,buy?', 'DrawPriceLevel(key,OrderGetDouble(ORDER_PRICE_OPEN),buy?'),
            ('      if(!ReadEntryOrder(ticket,true,modify.symbol,modify.magic,newType,before))\n'
             '      {csmPanelStatus="Pendiente cambio en broker";return;}',
             '      ReadEntryOrder(ticket,true,modify.symbol,modify.magic,newType,before);'),
            ('      if(guardianNeeded && !ConfirmPreparedPending(ticket,original,guard))return;\n', ''),
            ('   if(!ConfirmPreparedPending(ticket,original,replacementGuard))return;\n', ''),
        ):
            self.assertEqual(orders.count(updated), 1)
            orders = orders.replace(updated, previous)
        return orders

    def test_recovery_and_version_guards(self):
        storage = (MODULES / 'JournalStorage.mqh').read_text()
        connector = (MODULES / 'JournalConnector.mqh').read_text()
        facts = (MODULES / 'JournalFacts.mqh').read_text()
        wire = (MODULES / 'JournalWire.mqh').read_text()
        self.assertIn('sequence>(ulong)journalVersion', storage)
        self.assertIn('q-*.packet.tmp', storage)
        self.assertIn('if(ArraySize(journalQueueFiles)>0) return false;', connector)
        self.assertIn('journalLostHint=true', connector)
        self.assertIn('JournalSaveHints()', connector)
        self.assertIn('JournalWritePositionInventory(unionIds)', connector)
        self.assertIn('POSITION_IDENTIFIER', facts)
        self.assertIn('DEAL_POSITION_ID', facts)
        self.assertIn('ms>=(long)from*1000 && ms<(long)to*1000', wire)
        self.assertIn('requestHeaders,1000,payload', wire)

    def test_shared_wire_fixture_matches_native_test_literals(self):
        fixture = json.loads((ROOT / 'tests/fixtures/mt5_wire_v1.json').read_text())
        native = (ROOT / 'Scripts/Chu_Journal_Wire_Tests.mq5').read_text()
        for key in ('unknown', 'confirmed', 'event_ack', 'snapshot_ack', 'activation', 'identity', 'heartbeat_ack', 'guardian_session'):
            literal = json.dumps(json.dumps(fixture[key], separators=(',', ':')))
            self.assertIn(literal, native)
        for label in fixture['terminal_labels'].values():
            self.assertIn(json.dumps(label), native)
        panel = (ROOT / 'Scripts/Chu_Panel_Status_Tests.mq5').read_text()
        for key in ('expired_license', 'revoked_license', 'revoked_device', 'archived_account', 'invalid_history_start'):
            self.assertIn(json.dumps(json.dumps(fixture[key], separators=(',', ':'))), panel)
        self.assertIn(fixture['ticket'], native)
        self.assertIn(fixture['commission'], native)


if __name__ == '__main__':
    unittest.main()
