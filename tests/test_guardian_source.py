"""Static source/fixture guards, not native execution evidence."""
from pathlib import Path
import json
import unittest

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / 'Experts/ChuSniper'


class GuardianSourceTests(unittest.TestCase):
    def test_pure_evaluator_has_all_rules_and_fails_closed(self):
        source = (MOD / 'GuardianRules.mqh').read_text()
        for name in ('idea_risk', 'account_risk', 'daily_loss', 'total_loss', 'ideas', 'stops',
                     'lotage', 'idea_lots', 'symbol', 'window', 'review', 'funding'):
            self.assertIn('"' + name + '"', source)
        self.assertIn('if(!reliable) return "unknown";', source)
        self.assertIn('if(!stopValid) return "stop";', source)
        self.assertIn('facts[f].actual.Compare(limit)>=0', source)
        self.assertIn('facts[f].projected.Compare(limit)>0', source)
        self.assertNotIn('OrderSend(', source)
        self.assertNotIn('WebRequest(', source)

    def test_native_fixtures_match_shared_contract(self):
        data = json.loads((ROOT / 'tests/fixtures/guardian_v1.json').read_text())
        native = (ROOT / 'Scripts/Chu_Guardian_Rules_Tests.mq5').read_text()
        for case in data:
            self.assertIn(json.dumps(json.dumps(case['rules'], separators=(',', ':'))), native)
            self.assertIn('"' + case['expected'] + '"', native)
        self.assertGreaterEqual(len(data), 10)

    def test_lease_uses_monotonic_and_wall_expiration(self):
        source = (MOD / 'GuardianLease.mqh').read_text()
        self.assertIn('ttl>900', source)
        self.assertIn('tick<issuedTick', source)
        self.assertIn('tick-issuedTick>=ttl*1000', source)
        self.assertIn('wall<issuedWall', source)
        self.assertIn('wall-issuedWall>=ttl', source)
        self.assertIn('expires-issued>900', source)
        self.assertIn('MathAbs((double)requestWall-(double)issued)>5.0',source)
        self.assertIn('JournalIdentity()', source)
        self.assertIn('JournalHash(', source)
        self.assertNotIn('OrderSend(', source)

    def test_client_reserves_sequence_and_refreshes_only_outside_lock(self):
        source = (MOD / 'GuardianClient.mqh').read_text()
        refresh = source.split('bool GuardianRefresh(', 1)[1].split('\n}', 1)[0]
        self.assertLess(refresh.index('GuardianNextSequence('), refresh.index('JournalHttp('))
        self.assertLess(refresh.index('FileClose(lock);\n   string body'), refresh.index('JournalHttp('))
        self.assertIn('if(status!=200){FileClose(lock);return true;}', refresh)
        load = source.split('int GuardianLoad(', 1)[1]
        self.assertIn('if(!JournalEnabled)return mode=="classic"?0:-1;', load)
        self.assertIn('JournalPolicyCurrent(lease.device,lease.sequence)', load)
        self.assertIn('JournalPolicyMatches(reply,journalDevice,journalSession)', refresh)
        self.assertIn('GuardianParseLease(', load)
        self.assertNotIn('JournalHttp(', load)
        self.assertNotIn('OrderSend(', source)

    def test_protected_cache_binds_current_device_and_audit_health(self):
        source=(MOD / 'GuardianClient.mqh').read_text()
        load=source.split('int GuardianLoad(',1)[1]
        self.assertIn('GuardianCurrentDevice(currentDevice)',load)
        self.assertIn('currentDevice!=device',load)
        self.assertIn('audit-error',load)

    def test_inventory_and_history_use_whole_account_and_unknown_guards(self):
        source = (MOD / 'GuardianFacts.mqh').read_text()
        inventory = source.split('bool GuardianInventory(', 1)[1].split('\n}', 1)[0]
        self.assertIn('PositionsTotal()', inventory)
        self.assertIn('OrdersTotal()', inventory)
        self.assertNotIn('_Symbol', inventory)
        self.assertNotIn('Magic', inventory)
        self.assertIn('OrderCalcProfit(', source)
        self.assertIn('HistorySelect(', source)
        self.assertIn('JournalBrokerOffsetMinutes', source)
        self.assertIn('if(idea=="")h.groupsKnown=false;', source)
        self.assertIn('if(h.cashMoves)continue;', source)
        self.assertIn('GuardianReviewed(', source)
        self.assertIn('cache!=hash', source)

    def test_every_entry_and_risk_increasing_modification_uses_gate(self):
        orders = (MOD / 'Orders.mqh').read_text()
        for name, end in [('SendProtectedEntry', 'SubmitQuickMarket'), ('AdjustBrokerPendingOrder', None)]:
            body = orders.split('bool '+name+'(' if name=='SendProtectedEntry' else 'void '+name+'(',1)[1]
            if end: body=body.split('void '+end+'(',1)[0]
            for call in body.split('OrderSend(')[1:]:
                self.assertIn('GuardianFinish(',call)
            self.assertIn('GuardianBegin(',body)
            self.assertIn('GuardianReadyToSend(',body)
        replace=orders.split('// Stop -> Limit',1)[1]
        self.assertLess(replace.index('GuardianBegin('),replace.index('trade.OrderDelete('))
        self.assertLess(replace.index('GuardianReplacementCancelled('),replace.index('OrderSend('))
        mgmt=(MOD / 'TradeManagement.mqh').read_text()
        sl=mgmt.split('int ApplyResolvedStop(',1)[1].split('\n}',1)[0]
        self.assertIn('GuardianStopReduces(',sl)
        self.assertIn('GuardianBegin(',sl)
        self.assertIn('GuardianFinish(',sl)
        close=mgmt.split('void CloseManagedPositions(',1)[1].split('\n}',1)[0]
        self.assertNotIn('GuardianBegin(',close)

    def test_reservation_persists_before_send_and_uncertainty_is_retained(self):
        source=(MOD / 'GuardianOrders.mqh').read_text()
        begin=source.split('bool GuardianBegin(',1)[1].split('\n}',1)[0]
        self.assertIn('GuardianRecoverReservation(',begin)
        self.assertIn('GuardianSaveReservation(a.reservation)',begin)
        self.assertIn('GuardianReservationEvent(a.reservation,"reserved","allowed")',begin)
        self.assertIn('GuardianLeaseFresh(',begin)
        finish=source.split('void GuardianFinish(',1)[1].split('\n}',1)[0]
        self.assertIn('GuardianDefiniteReject(',finish)
        self.assertIn('a.reservation.state="uncertain"',finish)
        self.assertNotIn('FileDelete(',finish)
        self.assertNotIn('OrderSend(',source)
        self.assertNotIn('JournalHttp(',source)

    def test_reconciliation_proves_filled_volume_before_mapping(self):
        source=(MOD / 'GuardianOrders.mqh').read_text()
        entry=source.split('bool GuardianEntryObserved(',1)[1].split('bool GuardianRecoverReservation',1)[0]
        self.assertIn('HistorySelect(',entry)
        self.assertIn('DEAL_ORDER',entry)
        side=source.split('bool BrokerEntrySide(',1)[1].split('\n}',1)[0]
        self.assertIn('HistoryDealGetInteger(deal,DEAL_TYPE,type)',side)
        self.assertIn('HistoryDealGetInteger(deal,DEAL_ENTRY,kind)',side)
        self.assertIn('kind==DEAL_ENTRY_IN',side)
        self.assertLess(entry.index('BrokerEntrySide(t,'),entry.index('JournalIdeaPut('))
        self.assertLess(entry.index('SameBrokerVolume(filled+remaining,initial)'),entry.index('JournalIdeaPut('))
        self.assertIn('GuardianPositionObserved(',entry)

    def test_uncertain_reference_recovery_and_pending_stop_reduction(self):
        source=(MOD / 'GuardianOrders.mqh').read_text()
        recovery=source.split('bool GuardianRecoverReservation(',1)[1].split('void GuardianRelease(',1)[0]
        self.assertIn('r.state=="uncertain"',recovery)
        self.assertIn('(r.resultOrder==0 || r.state=="uncertain") && r.resultDeal==0',recovery)
        self.assertIn('savedOrder!=r.resultOrder',recovery)
        reduction=source.split('bool GuardianPendingReduces(',1)[1].split('void GuardianFinish(',1)[0]
        self.assertIn('if(oldSL==0)return true;',reduction)

    def test_final_send_rechecks_license_and_tighter_stop_can_reconcile(self):
        source=(MOD / 'GuardianOrders.mqh').read_text()
        final=source.split('bool GuardianReadyToSend(',1)[1].split('bool GuardianPendingReduces(',1)[0]
        self.assertIn('ChuRequireEntryLicense()',final)
        position=source.split('bool GuardianPositionObserved(',1)[1].split('bool GuardianEntryObserved(',1)[0]
        self.assertIn('GuardianStopAtLeastAsProtective(',position)
        self.assertIn('POSITION_MAGIC',position)

    def test_expiry_during_preparation_cannot_authorize_submission(self):
        source = (MOD / 'GuardianOrders.mqh').read_text()
        ready = source.split('bool GuardianReadyToSend(', 1)[1].split('\n}', 1)[0]
        classic = ready.split('if(!a.protectedMode)', 1)[1].split('}', 1)[0]
        self.assertLess(classic.index('bool access=GuardianAccessCurrent(false,a.linked);'),
                        classic.index('return ChuRequireEntryLicense() && access;'))
        submission = source.split('bool GuardianSubmissionCurrent(', 1)[1].split('\n}', 1)[0]
        self.assertLess(submission.index('bool access=GuardianAccessCurrent(true);'), submission.index('TimeGMT()'))
        self.assertIn('!ChuRequireEntryLicenseAt(now) || !access', submission)
        self.assertLess(ready.index('GuardianMarkSending('), ready.rindex('GuardianSubmissionCurrent('))
        orders = (MOD / 'Orders.mqh').read_text()
        for send in ('OrderSend(request,result)', 'OrderSend(modify,result)', 'trade.OrderDelete(ticket)'):
            for before in orders.split(send)[:-1]:
                last_check = before.rsplit('GuardianReadyToSend(', 1)[-1]
                self.assertNotIn('GuardianTagRequest(', last_check)
        modify = orders.split('bool guardianNeeded=!GuardianPendingReduces(', 1)[1].split('OrderSend(modify', 1)[0]
        self.assertIn('ChuRequireEntryLicense()', modify)

    def test_numeric_block_retains_limit_and_observed_evidence(self):
        rules=(MOD / 'GuardianRules.mqh').read_text()
        self.assertIn('GuardianEvaluateDetailed(',rules)
        self.assertIn('observedLimit=limit.Wire();observedValue=facts[f].projected.Wire();',rules)
        source=(MOD / 'GuardianOrders.mqh').read_text()
        self.assertIn('GuardianEvaluateDetailed(',source)
        self.assertIn('risk,limit,observed)',source)

    def test_external_observation_does_not_send_orders(self):
        audit=(MOD / 'GuardianAudit.mqh').read_text()
        self.assertIn('POSITION_REASON_CLIENT',audit)
        self.assertIn('ORDER_REASON_CLIENT',audit)
        self.assertIn('"violation","stop"',audit)
        self.assertIn('"discrepancy","external"',audit)
        self.assertNotIn('OrderSend(',audit)
        self.assertNotIn('PositionClose(',audit)
        self.assertIn('GuardianObserveExternal(now);',(ROOT/'Experts/Chu_Sniper_Manager.mq5').read_text())

    def test_external_history_catches_closed_manual_trades(self):
        audit=(MOD / 'GuardianAudit.mqh').read_text()
        history=audit.split('bool GuardianObserveHistory(',1)[1].split('void GuardianObserveExternal(',1)[0]
        self.assertIn('HistorySelect(',history)
        self.assertIn('DEAL_REASON_CLIENT',history)
        self.assertIn('external-cursor',history)
        self.assertIn('if(budget<=0)return true;',history)
        self.assertLess(history.index('GuardianObserveOnce('),history.index('GuardianWriteRecord(path'))

    def test_transient_observation_failure_retries_without_permanent_error(self):
        audit=(MOD / 'GuardianAudit.mqh').read_text()
        observer=audit.split('void GuardianObserveExternal(',1)[1].split('bool GuardianFlushAudit(',1)[0]
        self.assertIn('external observation incomplete; retrying',observer)
        self.assertNotIn('"audit-error"',observer)
        self.assertIn('GuardianObservationStorageFailure(',audit)

    def test_timer_only_network_and_outbox_ack_before_delete(self):
        source=(ROOT/'Experts/Chu_Sniper_Manager.mq5').read_text()
        self.assertIn('GuardianClientInit();',source)
        timer=source.split('void OnTimer()',1)[1].split('void OnChartEvent',1)[0]
        self.assertLess(timer.index('UpdateTrailingStops();'),timer.index('GuardianRefresh('))
        self.assertIn('GuardianFlushAudit(',timer)
        callback=source.split('void OnTradeTransaction',1)[1]
        self.assertNotIn('GuardianRefresh(',callback)
        audit=(MOD/'GuardianAudit.mqh').read_text()
        self.assertLess(audit.index('JournalField(reply,"ack")'),audit.index('FileDelete(path)'))


    def test_reference_free_recovery_uses_unique_broker_tag_not_similarity(self):
        source=(MOD / 'GuardianOrders.mqh').read_text()
        self.assertIn('GuardianFindTaggedOrder(',source)
        self.assertIn('ORDER_COMMENT',source)
        self.assertIn('HistoryOrderGetString',source)
        self.assertIn('a.reservation.state="prepared"',source)
        self.assertIn('a.reservation.state="uncertain"',source)
        self.assertIn('GuardianMarkSending(',source)
        orders=(MOD / 'Orders.mqh').read_text()
        self.assertLess(orders.index('GuardianTagRequest(request,guard)'),orders.index('OrderSend(request,result)'))
        tag=source.split('bool GuardianFindTaggedOrder(',1)[1].split('bool GuardianRecoverReservation(',1)[0]
        self.assertIn('if(candidate==0)return false;',tag)
        self.assertIn('candidate!=0 && candidate!=t',tag)
        self.assertNotIn('GuardianFinalizeReservation(',tag)
        self.assertIn('if(r.positionIdentifier>0)observed=GuardianPositionObserved(r.positionIdentifier,r,none) && none.Complete();',source)

    def test_observations_and_storage_faults_have_auditable_contract(self):
        source=(MOD / 'GuardianOrders.mqh').read_text()
        audit=(MOD / 'GuardianAudit.mqh').read_text()
        self.assertIn('GuardianPublishConsumption(',source)
        self.assertIn('GuardianFlushDeferredAudit(',audit)
        self.assertIn('lease_sequence',audit)
        self.assertIn('GUARDIAN_DEFERRED_LIMIT',audit)
        self.assertIn('guardianDeferred[i].occurred',audit)
        self.assertIn('GuardianObserveEntryRules(',audit)
        self.assertIn('utc<lease.issuedServer || utc>=lease.expiresServer',audit)
        self.assertIn('if(budget<=0 || unresolved)return true;',audit)
        self.assertIn('"observation"',source)
        self.assertIn('"violation"',source)


if __name__ == '__main__':
    unittest.main()
