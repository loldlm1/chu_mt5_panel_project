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
        # Only the panel layer bookkeeping is new at the event boundaries.
        layer_changes = [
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
        stop = '   if(!panelTimerActive)return;\n   EventKillTimer();panelTimerActive=false;'
        self.assertEqual(ea.count(start), 1)
        self.assertEqual(ea.count(stop), 1)
        self.assertLess(ea.index(start), ea.index('ApplyPandoraChartStyle('))
        cleanup = '   GuardianClientShutdown();\n   JournalShutdown();'
        self.assertEqual(ea.count(cleanup), 1)
        ea = ea.replace(cleanup, '   JournalShutdown();')
        ea = ea.replace(start, '').replace(stop, '   EventKillTimer();')
        ea = ea.replace('   GuardianClientInit();\n', '   GuardianClientInit();\n   EventSetMillisecondTimer(250);\n')
        for hook in ('#include "ChuSniper/GuardianOrders.mqh"\n', '   GuardianClientInit();\n', '   GuardianKnownConnectorFailure();\n   GuardianRecoverOnTimer(now);\n   GuardianFlushDeferredAudit();\n   GuardianObserveExternal(now);\n   GuardianPublishConsumption(now);\n   if(GuardianRefresh(now)) return;\n   if(GuardianFlushAudit(now)) return;\n', '   JournalTimer();\n   GuardianKnownConnectorFailure();\n'):
            self.assertIn(hook,ea)
            ea=ea.replace(hook,'   JournalTimer();\n' if hook.startswith('   JournalTimer') else '',1)
        for line in ('#include "ChuSniper/JournalConnector.mqh"', '   JournalInit();',
                     '   JournalShutdown();', '   JournalTimer();', '   JournalCapture(trans);'):
            self.assertEqual(ea.count(line + '\n'), 1)
            ea = ea.replace(line + '\n', '')
        ea = ea.replace('#property version "0.202"', '#property version "0.180"')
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
        # Normalize only the reviewed 0.20.2 edits. Keep the original trade
        # path digest so this still catches new sends or reordered checks.
        # Pin the two post-send partial response additions independently,
        # then compare the remaining path with the original digest below.
        for start, end, digest in (
            ('// A partial conversion', 'void AdjustBrokerPendingOrder(',
             '38bf5273956c47ed4144f289f43567120119448a'),
            ('   if(placed && result.retcode==TRADE_RETCODE_DONE_PARTIAL)', '   if(placed && (result.retcode',
             '1b8d6836cd97ed8b4a7e29748fda7bc7ebd2c11c'),
        ):
            first = orders.index(start)
            last = orders.index(end, first)
            self.assertEqual(git_blob(orders[first:last]), digest)
            orders = orders[:first] + orders[last:]
        panel_hooks = [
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
        for line in ('   if(!guard.protectedMode) JournalAcceptedEntry(request,result);', '      if(!replacementGuard.protectedMode) JournalAcceptedEntry(request,result,ticket);'):
            self.assertEqual(orders.count(line + '\n'), 1)
            orders = orders.replace(line + '\n', '')
        self.assertEqual(git_blob(orders), '50c06b33523683befa458ca4bcab29060019ccfb')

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
        for key in ('unknown', 'confirmed', 'event_ack', 'snapshot_ack'):
            literal = json.dumps(json.dumps(fixture[key], separators=(',', ':')))
            self.assertIn(literal, native)
        self.assertIn(fixture['ticket'], native)
        self.assertIn(fixture['commission'], native)


if __name__ == '__main__':
    unittest.main()
