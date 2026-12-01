import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../domain/currency/currency.dart';
import '../../../state/controllers/app_controller.dart';
import '../../../state/view_models/metrics.dart';
import '../../widgets/common.dart';

class AdminOverviewScreen extends StatelessWidget {
  const AdminOverviewScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final m = computeAdminMetrics(controller.state);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        Text(
          'Void Admin · inspection',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 4),
        const Text(
          'Lightweight demo inspection only. Production administration remains a separate web portal.',
          style: TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        _metricRows([
          MetricCard(
            label: 'Commission accrued',
            value: formatMoney(m.commissionAccrued),
          ),
          MetricCard(
            label: 'Commission received',
            value: formatMoney(m.commissionReceived),
            accent: true,
          ),
          MetricCard(
            label: 'Commission reversed',
            value: formatMoney(m.commissionReversed),
          ),
          MetricCard(
            label: 'Awaiting split',
            value: formatMoney(m.commissionAwaitingSplit),
          ),
          MetricCard(label: 'Gross volume', value: formatMoney(m.gmv)),
          MetricCard(
            label: 'Gross receivables',
            value: formatMoney(m.grossReceivablesMinor),
            accent: true,
          ),
          MetricCard(
            label: 'Open merchant credits',
            value: formatMoney(m.openMerchantCreditsMinor),
          ),
          MetricCard(
            label: 'Net exposure',
            value: formatMoney(m.netReceivableExposureMinor),
          ),
          MetricCard(
            label: 'Residual credit liability',
            value: formatMoney(m.residualCreditLiabilityMinor),
          ),
          MetricCard(
            label: 'Reconciliation queue',
            value: '${m.reconciliationCount}',
          ),
        ]),
        const SizedBox(height: 10),
        const DemoNotice(compact: true),
      ],
    );
  }
}

class AdminFinancialsScreen extends StatelessWidget {
  const AdminFinancialsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final allocations = state.paymentAllocations
        .where((a) => a.allocationStatus == 'RECONCILIATION_REQUIRED')
        .toList();
    final refunds = state.refunds.reversed.toList();
    final journals = state.ledgerJournals.reversed.take(12).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        Text(
          'Financial monitoring',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 14),
        SectionCard(
          title: 'Reconciliation queue',
          children: allocations.isEmpty
              ? const [EmptyState('No allocations require reconciliation.')]
              : allocations
                    .map(
                      (a) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${a.beneficiaryType} · ${a.paymentId}',
                          style: const TextStyle(color: Colors.white),
                        ),
                        subtitle: Text(
                          'expected ${formatMoney(a.expectedAmountMinor)} · actual ${formatMoney(a.actualAmountMinor)}',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 11,
                          ),
                        ),
                        trailing: SizedBox(
                          width: 80,
                          child: FilledButton.tonal(
                            onPressed: () => controller.reconcileAllocation(
                              a.id,
                              a.expectedAmountMinor,
                            ),
                            child: const Text('Resolve'),
                          ),
                        ),
                      ),
                    )
                    .toList(),
        ),
        SectionCard(
          title: 'Refunds',
          children: refunds.isEmpty
              ? const [EmptyState('No refunds recorded.')]
              : refunds
                    .map(
                      (r) => InfoRow(
                        '${r.id} · ${formatMoney(r.cashRefundMinor)} cash',
                        '${formatMoney(r.totalCommissionReversedMinor)} commission reversed',
                      ),
                    )
                    .toList(),
        ),
        SectionCard(
          title: 'Simulated journals',
          subtitle: 'Every journal is balanced and marked SIMULATED_DEMO_ONLY.',
          children: journals
              .map(
                (j) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        j.memo,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                      ...j.postings.map(
                        (p) => Text(
                          '${p.side} ${p.account} ${formatMoney(p.amountMinor)}',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

class AdminCommissionsScreen extends StatefulWidget {
  const AdminCommissionsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<AdminCommissionsScreen> createState() => _AdminCommissionsScreenState();
}

class _AdminCommissionsScreenState extends State<AdminCommissionsScreen> {
  String? _businessId;
  final Set<String> _selected = <String>{};

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    final businessId = _businessId ?? state.activeBusinessId;
    final invoiceable = state.commissionAssessments.where((a) {
      final payment = findById(state.payments, a.paymentId);
      return a.businessId == businessId &&
          a.invoiceId == null &&
          payment?.paymentMode == 'MODE_2_DIRECT' &&
          ['ACCRUED', 'PARTIALLY_REVERSED'].contains(a.commissionStatus);
    }).toList();
    final invoices = state.merchantInvoices
        .where((i) => i.businessId == businessId)
        .toList()
        .reversed
        .toList();
    final credits = state.merchantCreditNotes
        .where((n) => n.businessId == businessId)
        .toList()
        .reversed
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        Text(
          'Commission & invoices',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: businessId,
          decoration: const InputDecoration(labelText: 'Business'),
          items: state.businesses
              .where((b) => b.status == 'APPROVED')
              .map((b) => DropdownMenuItem(value: b.id, child: Text(b.name)))
              .toList(),
          onChanged: (v) => setState(() {
            _businessId = v;
            _selected.clear();
          }),
        ),
        const SizedBox(height: 12),
        if (openCreditBalance(state, businessId: businessId) != '0')
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.mint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Merchant credit available: ${formatMoney(openCreditBalance(state, businessId: businessId))}. Applied automatically to the next same-business invoice.',
              style: const TextStyle(color: AppTheme.mint, fontSize: 12),
            ),
          ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Invoiceable assessments',
          subtitle: 'Remaining net commission is billed, never original gross.',
          children: invoiceable.isEmpty
              ? const [
                  EmptyState('No invoiceable assessments for this business.'),
                ]
              : invoiceable
                    .map(
                      (a) => CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _selected.contains(a.id),
                        onChanged: (v) => setState(() {
                          if (v ?? false) {
                            _selected.add(a.id);
                          } else {
                            _selected.remove(a.id);
                          }
                        }),
                        title: Text(
                          '${a.id} · ${a.commissionStatus.replaceAll('_', ' ')}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                        subtitle: Text(
                          'Remaining ${formatMoney(assessmentSummary(state, a)['remaining']!)}',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    )
                    .toList(),
        ),
        FilledButton.icon(
          onPressed: _selected.isEmpty
              ? null
              : () async {
                  await widget.controller.generateInvoice(
                    businessId,
                    _selected.toList(),
                  );
                  if (mounted) setState(_selected.clear);
                },
          icon: const Icon(Icons.receipt_long),
          label: const Text('Issue simulated invoice'),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Invoices',
          children: invoices.isEmpty
              ? const [EmptyState('No invoices yet.')]
              : invoices
                    .map(
                      (i) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${i.invoiceNumber} · billed ${formatMoney(i.totalCommissionMinor)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                        subtitle: Text(
                          'Adjustments ${formatMoney(i.adjustmentsMinor)} · credits ${formatMoney(i.creditAppliedMinor)} · due ${formatMoney(i.amountDueMinor)}',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 11,
                          ),
                        ),
                        trailing: SizedBox(
                          width: 130,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              StatusChip(i.invoiceStatus),
                              if ([
                                'ISSUED',
                                'ADJUSTED',
                              ].contains(i.invoiceStatus))
                                IconButton(
                                  onPressed: () =>
                                      widget.controller.markInvoicePaid(i.id),
                                  icon: const Icon(
                                    Icons.payment,
                                    color: AppTheme.mint,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    )
                    .toList(),
        ),
        SectionCard(
          title: 'Merchant credit notes',
          children: credits.isEmpty
              ? const [EmptyState('No merchant credit notes.')]
              : credits
                    .map(
                      (n) => InfoRow(
                        '${n.id} · ${formatMoney(n.amountMinor)}',
                        '${n.status} · remaining ${formatMoney(n.remainingAmountMinor)}',
                      ),
                    )
                    .toList(),
        ),
      ],
    );
  }
}

Widget _metricRows(List<Widget> cards) => Column(
  children: [
    for (var i = 0; i < cards.length; i += 2)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            Expanded(child: cards[i]),
            const SizedBox(width: 10),
            Expanded(child: cards[i + 1]),
          ],
        ),
      ),
  ],
);
