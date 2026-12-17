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
        for line in ('#include "ChuSniper/JournalConnector.mqh"', '   JournalInit();',
                     '   JournalShutdown();', '   JournalTimer();', '   JournalCapture(trans);'):
            self.assertEqual(ea.count(line + '\n'), 1)
            ea = ea.replace(line + '\n', '')
        ea = ea.replace('#property version "0.190"', '#property version "0.180"')
        self.assertEqual(git_blob(ea), 'd7b84ce43ebce6a7b09b10cdabd02aaf377488eb')
        orders = (MODULES / 'Orders.mqh').read_text()
        for line in ('   JournalAcceptedEntry(request,result);', '      JournalAcceptedEntry(request,result,ticket);'):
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
