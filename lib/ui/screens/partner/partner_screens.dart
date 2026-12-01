import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../domain/commission/commission.dart';
import '../../../domain/currency/currency.dart';
import '../../../domain/entities/entities.dart';
import '../../../domain/entities/intents.dart';
import '../../../domain/entitlements/entitlement.dart';
import '../../../repositories/interfaces/app_repository.dart';
import '../../../services/logging/redacted_logger.dart';
import '../../../state/controllers/app_controller.dart';
import '../../../state/view_models/metrics.dart';
import '../../widgets/common.dart';

class PartnerDashboardScreen extends StatelessWidget {
  const PartnerDashboardScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final business =
        findById(state.businesses, state.activeBusinessId) ??
        state.businesses.first;
    final metrics = computePartnerMetrics(state, business.id);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        Text(
          'Partner workspace',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 4),
        Text(
          'Operating as ${business.name}. Switching context is a demo action, not authorization.',
          style: const TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: business.id,
          decoration: const InputDecoration(labelText: 'Active business'),
          items: state.businesses
              .where((b) => b.status == 'APPROVED')
              .map((b) => DropdownMenuItem(value: b.id, child: Text(b.name)))
              .toList(),
          onChanged: (value) {
            if (value != null) controller.switchBusiness(value);
          },
        ),
        const SizedBox(height: 14),
        _metricRows([
          MetricCard(
            label: 'Transactions',
            value: '${metrics.transactionCount}',
          ),
          MetricCard(
            label: 'Gross volume',
            value: formatMoney(
              metrics.grossVolume,
              CurrencyConfig.of(business.currencyCode),
            ),
            accent: true,
          ),
          MetricCard(
            label: 'Mode 2 accrued',
            value: formatMoney(
              metrics.mode2Accrued,
              CurrencyConfig.of(business.currencyCode),
            ),
          ),
          MetricCard(
            label: 'Mode 2 invoiced / owed',
            value: formatMoney(
              metrics.mode2Invoiced,
              CurrencyConfig.of(business.currencyCode),
            ),
          ),
          MetricCard(
            label: 'Mode 1 settled net',
            value: formatMoney(
              metrics.mode1SettledMerchantNet,
              CurrencyConfig.of(business.currencyCode),
            ),
          ),
          MetricCard(
            label: 'Mode 1 pending',
            value: formatMoney(
              metrics.mode1PendingAllocations,
              CurrencyConfig.of(business.currencyCode),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        SectionCard(
          title: 'Lifecycle visibility',
          subtitle: 'Payment, allocation, assessment and invoice states are independent.',
          children: [
            InfoRow(
              'Mode 1 / Mode 2 payments',
              '${metrics.mode1Count} / ${metrics.mode2Count}',
            ),
            InfoRow(
              'Open merchant credits',
              formatMoney(
                openCreditBalance(
                  state,
                  businessId: business.id,
                  currencyCode: business.currencyCode,
                ),
                CurrencyConfig.of(business.currencyCode),
              ),
            ),
            const InfoRow(
              'Verification',
              'Provider-verified ≠ merchant-confirmed',
            ),
          ],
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

class VerifyMemberScreen extends StatefulWidget {
  const VerifyMemberScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<VerifyMemberScreen> createState() => _VerifyMemberScreenState();
}

class _VerifyMemberScreenState extends State<VerifyMemberScreen> {
  String? _selectedMemberId;
  String _tokenInput = '';
  QrVerificationResult? _qrResult;

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    final memberId = _selectedMemberId ?? state.activeMemberId;
    final member = findById(state.members, memberId) ?? state.members.first;
    final membership = state.memberships.firstWhere(
      (m) => m.memberId == member.id,
    );
    final card = state.membershipCards.firstWhere(
      (c) => c.memberId == member.id,
    );
    final token = state.qrTokens.firstWhere(
      (t) => t.cardId == card.id && t.status == 'ACTIVE',
      orElse: () => state.qrTokens.firstWhere((t) => t.cardId == card.id),
    );
    final entitlement = evaluateEntitlement(
      memberExists: true,
      memberStatus: member.status,
      membershipStatus: membership.status,
      validFrom: membership.validFrom,
      validUntil: membership.validUntil,
      cardStatus: card.status,
      tokenStatus: token.status,
      requirePosVerification: true,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        Text('Verify member', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: member.id,
          decoration: const InputDecoration(labelText: 'Member'),
          items: state.members
              .map(
                (m) => DropdownMenuItem(
                  value: m.id,
                  child: Text('${m.name} · ${m.memberNumber}'),
                ),
              )
              .toList(),
          onChanged: (v) => setState(() => _selectedMemberId = v),
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Demo QR token ID',
            hintText: 'vq_...',
          ),
          onChanged: (v) => _tokenInput = v,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () async {
            try {
              final result = await widget.controller.verifyQrToken(
                _tokenInput.trim(),
              );
              setState(() => _qrResult = result);
            } catch (_) {}
          },
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Verify token (no redemption)'),
        ),
        if (_qrResult != null) ...[
          const SizedBox(height: 10),
          SectionCard(
            title: 'QR verification result',
            children: [
              InfoRow('Token valid', _qrResult!.tokenValid ? 'Yes' : 'No'),
              InfoRow(
                'Identified member',
                _qrResult!.identityVerified
                    ? '${_qrResult!.memberName} · ${_qrResult!.memberNumber}'
                    : 'Withheld',
              ),
              InfoRow(
                'Perk eligible',
                _qrResult!.offersEligible ? 'Yes' : 'No',
              ),
              if (_qrResult!.reasons.isNotEmpty)
                Text(
                  _qrResult!.reasons.join('\n'),
                  style: const TextStyle(color: AppTheme.danger, fontSize: 11),
                ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        SectionCard(
          title: 'Independent checks',
          children: [
            InfoRow(
              'Identity',
              entitlement.identityVerified ? 'Verified' : 'Not found',
            ),
            InfoRow(
              'QR token',
              entitlement.qrValid ? 'ACTIVE (demo token)' : 'Not active',
            ),
            InfoRow(
              'Membership',
              entitlement.membershipActive ? 'ACTIVE' : membership.status,
            ),
            InfoRow('Card', entitlement.cardActive ? 'ACTIVE' : card.status),
            InfoRow('Perk eligible', entitlement.offersEligible ? 'Yes' : 'No'),
            if (entitlement.reasons.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.danger.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  entitlement.reasons.join('\n'),
                  style: const TextStyle(color: AppTheme.danger, fontSize: 12),
                ),
              ),
          ],
        ),
        const DemoNotice(compact: true),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => QuickChargeScreen(
                controller: widget.controller,
                preselectedMemberId: member.id,
              ),
            ),
          ),
          icon: const Icon(Icons.point_of_sale),
          label: const Text('Continue with a normal (non-perk) sale'),
        ),
      ],
    );
  }
}

class QuickChargeScreen extends StatefulWidget {
  const QuickChargeScreen({
    super.key,
    required this.controller,
    this.preselectedMemberId,
  });
  final AppController controller;
  final String? preselectedMemberId;

  @override
  State<QuickChargeScreen> createState() => _QuickChargeScreenState();
}

class _QuickChargeScreenState extends State<QuickChargeScreen> {
  final _amount = TextEditingController(text: '100000');
  final _description = TextEditingController();
  String _mode = 'MODE_2_DIRECT';
  bool _perk = false;
  String? _intentKey;

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    final business =
        findById(state.businesses, state.activeBusinessId) ??
        state.businesses.first;
    final rate =
        business.customCommissionRateBps ?? state.config.globalDefaultRateBps;
    final effectiveMember =
        _selectedMember ?? widget.preselectedMemberId ?? state.activeMemberId;
    return Scaffold(
      appBar: AppBar(title: const Text('Quick Charge')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const DemoNotice(compact: true),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Amount (VND minor units)',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: effectiveMember,
            decoration: const InputDecoration(labelText: 'Member (optional)'),
            items: [
              const DropdownMenuItem(value: '', child: Text('Guest / none')),
              ...state.members.map(
                (m) => DropdownMenuItem(
                  value: m.id,
                  child: Text('${m.name} · ${m.memberNumber}'),
                ),
              ),
            ],
            onChanged: (v) => setState(() => _selectedMember = v),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Mode 1 · Split'),
                selected: _mode == 'MODE_1_SPLIT',
                onSelected: (_) => setState(() {
                  _mode = 'MODE_1_SPLIT';
                  _intentKey = null;
                }),
              ),
              ChoiceChip(
                label: const Text('Mode 2 · Direct'),
                selected: _mode == 'MODE_2_DIRECT',
                onSelected: (_) => setState(() {
                  _mode = 'MODE_2_DIRECT';
                  _intentKey = null;
                }),
              ),
            ],
          ),
          const SizedBox(height: 12),
          CheckboxListTile(
            value: _perk,
            onChanged: (v) => setState(() => _perk = v ?? false),
            title: const Text('Apply eligible Quick Charge perk'),
            subtitle: const Text('Requires Plus tier and explicit selection'),
          ),
          SectionCard(
            title: 'Snapshotted breakdown',
            children: [
              InfoRow('Resolved rate', formatRate(rate)),
              InfoRow(
                'Commission',
                formatMoney(
                  (BigInt.parse(
                            _amount.text.trim().isEmpty
                                ? '0'
                                : _amount.text.trim(),
                          ) *
                          BigInt.parse(rate) ~/
                          BigInt.from(10000))
                      .toString(),
                  CurrencyConfig.of(business.currencyCode),
                ),
              ),
              InfoRow(
                'Fee bearer',
                business.partnerFeeBearerPolicy ??
                    state.config.globalFeeBearerPolicy,
              ),
            ],
          ),
          FilledButton(
            onPressed: () async {
              try {
                _intentKey ??= createIdempotencyKey('qc');
                final TransactionResult result;
                if (_mode == 'MODE_2_DIRECT') {
                  result = await widget.controller.submitMerchantAttestedSale(
                    MerchantAttestedSaleIntent(
                      idempotencyKey: _intentKey!,
                      businessId: business.id,
                      memberId: effectiveMember.isEmpty
                          ? null
                          : effectiveMember,
                      amountMinor: _amount.text.trim().isEmpty
                          ? '0'
                          : _amount.text.trim(),
                      reference: _description.text.trim().isEmpty
                          ? 'Quick Charge (ad-hoc)'
                          : _description.text.trim(),
                    ),
                  );
                } else {
                  final item = state.catalogItems.firstWhere(
                    (i) => i.businessId == business.id,
                    orElse: () => state.catalogItems.first,
                  );
                  result = await widget.controller.submitCatalogCheckout(
                    CatalogCheckoutIntent(
                      idempotencyKey: _intentKey!,
                      businessId: business.id,
                      memberId: effectiveMember.isEmpty
                          ? null
                          : effectiveMember,
                      lines: [
                        CatalogLineIntent(catalogItemId: item.id, quantity: 1),
                      ],
                    ),
                  );
                }
                _intentKey ??= 'qc-${result.order?.id ?? ''}';
                if (context.mounted) {
                  _showReceipt(context, result.order, result.payment);
                }
              } catch (_) {
                // The controller has already published a typed message that the
                // shell renders. Record the rejection as a closed-allowlist
                // event so it is never silent and no free-form text is logged.
                RedactedLogger.info(
                  DemoLogEvent.clientActionRejected,
                  LogFields()
                      .operation('DEMO_CAPTURE')
                      .outcome('REJECTED')
                      .currency(business.currencyCode),
                );
              }
            },
            child: const Text('Capture simulated payment'),
          ),
          const SizedBox(height: 6),
          const Text(
            'Demo-only action: records a local simulated capture. No payment '
            'provider is contacted and no money moves.',
            style: TextStyle(color: AppTheme.muted, fontSize: 11),
          ),
        ],
      ),
    );
  }

  String? _selectedMember;

  void _showReceipt(BuildContext context, Order? order, Payment? payment) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.panel,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SIMULATED RECEIPT',
              style: TextStyle(
                color: AppTheme.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              order?.displayId ?? '—',
              style: const TextStyle(color: Colors.white, fontSize: 20),
            ),
            InfoRow(
              'Payable',
              formatMoney(
                order?.customerPayableMinor ?? '0',
                CurrencyConfig.of(
                  order?.currencyCode ?? CurrencyConfig.vnd.code,
                ),
              ),
            ),
            InfoRow('Mode', payment?.paymentMode.replaceAll('_', ' ') ?? '—'),
            InfoRow(
              'Verification',
              payment?.verificationLevel.replaceAll('_', ' ') ?? '—',
            ),
            InfoRow(
              'Capture provenance',
              payment?.captureSource.name.replaceAll('_', ' ') ?? '—',
            ),
            const SizedBox(height: 10),
            const Text(
              'Success means the demo record was created. No money moved and no provider settlement occurred.',
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }
}

class PartnerTransactionsScreen extends StatefulWidget {
  const PartnerTransactionsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<PartnerTransactionsScreen> createState() =>
      _PartnerTransactionsScreenState();
}

class _PartnerTransactionsScreenState extends State<PartnerTransactionsScreen> {
  String _modeFilter = 'ALL';
  String _statusFilter = 'ALL';

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    final orders = state.orders
        .where((o) => o.businessId == state.activeBusinessId)
        .toList()
        .reversed
        .where((o) {
          final payment = state.payments.cast<Payment?>().firstWhere(
            (p) => p?.orderId == o.id,
            orElse: () => null,
          );
          if (_modeFilter != 'ALL' && payment?.paymentMode != _modeFilter) {
            return false;
          }
          if (_statusFilter != 'ALL' && o.orderStatus != _statusFilter) {
            return false;
          }
          return true;
        })
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        Text('Transactions', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _modeFilter,
                decoration: const InputDecoration(labelText: 'Mode'),
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('All')),
                  DropdownMenuItem(
                    value: 'MODE_1_SPLIT',
                    child: Text('Mode 1'),
                  ),
                  DropdownMenuItem(
                    value: 'MODE_2_DIRECT',
                    child: Text('Mode 2'),
                  ),
                ],
                onChanged: (v) => setState(() => _modeFilter = v ?? 'ALL'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _statusFilter,
                decoration: const InputDecoration(labelText: 'Status'),
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('All')),
                  DropdownMenuItem(value: 'PAID', child: Text('PAID')),
                  DropdownMenuItem(
                    value: 'PARTIALLY_REFUNDED',
                    child: Text('PARTIALLY REFUNDED'),
                  ),
                  DropdownMenuItem(value: 'REFUNDED', child: Text('REFUNDED')),
                  DropdownMenuItem(value: 'DISPUTED', child: Text('DISPUTED')),
                ],
                onChanged: (v) => setState(() => _statusFilter = v ?? 'ALL'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (orders.isEmpty)
          const EmptyState('No matching transactions for this partner.')
        else
          ...orders.map((o) {
            final payment = state.payments.cast<Payment?>().firstWhere(
              (p) => p?.orderId == o.id,
              orElse: () => null,
            );
            final assessment = state.commissionAssessments
                .cast<CommissionAssessment?>()
                .firstWhere((a) => a?.orderId == o.id, orElse: () => null);
            final invoice = assessment?.invoiceId == null
                ? null
                : findById(state.merchantInvoices, assessment!.invoiceId!);
            final allocations = state.paymentAllocations
                .where((a) => a.paymentId == payment?.id)
                .toList();
            final canAdvance =
                payment?.paymentMode == 'MODE_1_SPLIT' &&
                allocations.isNotEmpty &&
                allocations.any((a) => a.allocationStatus != 'SETTLED');
            return Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(14),
                title: Text(
                  '${o.displayId} · ${formatMoney(o.customerPayableMinor, CurrencyConfig.of(o.currencyCode))}',
                  style: const TextStyle(color: Colors.white),
                ),
                subtitle: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    StatusChip(o.orderStatus),
                    if (payment != null) StatusChip(payment.paymentMode),
                    if (payment != null) StatusChip(payment.verificationLevel),
                    if (assessment != null)
                      StatusChip(assessment.commissionStatus),
                    if (invoice != null) StatusChip(invoice.invoiceStatus),
                  ],
                ),
                trailing: SizedBox(
                  width: 130,
                  child: canAdvance
                      ? OutlinedButton.icon(
                          onPressed: () => widget.controller
                              .advanceMode1Lifecycle(payment!.id),
                          icon: const Icon(Icons.play_arrow, size: 16),
                          label: const Text('Advance demo'),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            );
          }),
      ],
    );
  }
}
