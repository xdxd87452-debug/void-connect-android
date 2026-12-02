import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../domain/commission/commission.dart';
import '../../../domain/currency/currency.dart';
import '../../../domain/entities/entities.dart';
import '../../../domain/entities/intents.dart';
import '../../../repositories/interfaces/app_repository.dart';
import '../../../services/logging/redacted_logger.dart';
import '../../../state/controllers/app_controller.dart';
import '../../../state/view_models/metrics.dart';
import '../../widgets/common.dart';

class MemberHomeScreen extends StatelessWidget {
  const MemberHomeScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final member =
        findById(state.members, state.activeMemberId) ?? state.members.first;
    final membership = state.memberships.firstWhere(
      (m) => m.memberId == member.id,
    );
    final featured = state.businesses
        .where((b) => b.status == 'APPROVED')
        .take(3)
        .toList();
    final recent = state.orders.reversed.take(3).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        Text(
          'Welcome back, ${member.name.split(' ').first}',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 4),
        Text(
          '${member.memberNumber} · ${membership.status.replaceAll('_', ' ')} · ${membership.validUntil}',
          style: const TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Featured partners',
          subtitle: 'Approved TVBN businesses only',
          children: featured
              .map(
                (b) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.storefront, color: AppTheme.accent),
                  title: Text(
                    b.name,
                    style: const TextStyle(color: Colors.white),
                  ),
                  subtitle: Text(
                    b.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => BusinessDetailScreen(
                        controller: controller,
                        business: b,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        SectionCard(
          title: 'Recent activity',
          children: recent.isEmpty
              ? const [
                  EmptyState('No transactions yet. Explore partners to begin.'),
                ]
              : recent
                    .map(
                      (o) => InfoRow(
                        '${o.displayId} · ${o.orderStatus.replaceAll('_', ' ')}',
                        formatMoney(
                          o.customerPayableMinor,
                          CurrencyConfig.of(o.currencyCode),
                        ),
                      ),
                    )
                    .toList(),
        ),
      ],
    );
  }
}

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  String _query = '';
  String? _categoryId;

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    final results = state.businesses.where((b) {
      if (b.status != 'APPROVED') return false;
      if (_categoryId != null && b.businessCategoryId != _categoryId) {
        return false;
      }
      return _query.isEmpty ||
          b.name.toLowerCase().contains(_query.toLowerCase()) ||
          b.description.toLowerCase().contains(_query.toLowerCase());
    }).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search, color: AppTheme.muted),
            hintText: 'Search approved partners',
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _chip('All', null),
              ...state.businessCategories.map((c) => _chip(c.name, c.id)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (results.isEmpty)
          const EmptyState(
            'No approved partners match this filter. Try another search.',
          )
        else
          ...results.map(
            (b) => Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(14),
                leading: const CircleAvatar(
                  backgroundColor: AppTheme.panelSoft,
                  child: Icon(
                    Icons.local_cafe_outlined,
                    color: AppTheme.accent,
                  ),
                ),
                title: Text(
                  b.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '${findById(state.businessCategories, b.businessCategoryId)?.name ?? 'Partner'} · ${b.locations.first}',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => BusinessDetailScreen(
                      controller: widget.controller,
                      business: b,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _chip(String label, String? id) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: _categoryId == id,
      onSelected: (_) => setState(() => _categoryId = id),
      selectedColor: AppTheme.accent,
      labelStyle: TextStyle(
        color: _categoryId == id ? AppTheme.ink : Colors.white,
      ),
    ),
  );
}

class BusinessDetailScreen extends StatelessWidget {
  const BusinessDetailScreen({
    super.key,
    required this.controller,
    required this.business,
  });
  final AppController controller;
  final Business business;

  @override
  Widget build(BuildContext context) {
    final items = controller.state.catalogItems
        .where((i) => i.businessId == business.id)
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(business.name)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            business.description,
            style: const TextStyle(color: AppTheme.muted),
          ),
          const SizedBox(height: 8),
          Text(
            business.locations.join(' · '),
            style: const TextStyle(color: AppTheme.accent, fontSize: 12),
          ),
          const SizedBox(height: 18),
          SectionCard(
            title: 'Catalog',
            children: items
                .map(
                  (item) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      item.name,
                      style: const TextStyle(color: Colors.white),
                    ),
                    subtitle: Text(
                      '${item.itemKind} · ${formatMoney(item.priceMinor, CurrencyConfig.of(item.currencyCode))}',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                      ),
                    ),
                    trailing: SizedBox(
                      width: 72,
                      child: FilledButton.tonal(
                        onPressed: () async {
                          await controller.addToCart(item.id);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Added to cart')),
                            );
                          }
                        },
                        child: const Text('Add'),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CheckoutScreen(controller: controller),
              ),
            ),
            icon: const Icon(Icons.shopping_cart),
            label: const Text('Review cart & checkout'),
          ),
        ],
      ),
    );
  }
}

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  String _mode = 'MODE_1_SPLIT';
  String? _intentKey;

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    final cart = state.cart;
    final quote = cart.isEmpty ? null : quoteCartForDisplay(state, cart);
    // A cart is single-currency by construction (quoteCart rejects mixed
    // currencies), so the first entry names the currency for every quote figure.
    final quoteCurrency = cart.isEmpty
        ? CurrencyConfig.vnd
        : CurrencyConfig.of(cart.first.currencyCode);
    return Scaffold(
      appBar: AppBar(title: const Text('Cart & checkout')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const DemoNotice(compact: true),
          if (cart.isEmpty)
            const EmptyState(
              'Your cart is empty. Add an item from an approved partner.',
            )
          else ...[
            SectionCard(
              title: 'Items',
              children: cart
                  .map(
                    (c) => InfoRow(
                      '${c.itemNameSnapshot} × ${c.quantity}',
                      formatMoney(
                        c.unitPriceMinor,
                        CurrencyConfig.of(c.currencyCode),
                      ),
                    ),
                  )
                  .toList(),
            ),
            SectionCard(
              title: 'Quote (simulated)',
              children: [
                InfoRow(
                  'Subtotal',
                  formatMoney(quote!['subtotal']!, quoteCurrency),
                ),
                InfoRow(
                  'Commission base',
                  formatMoney(quote['base']!, quoteCurrency),
                ),
                InfoRow(
                  'Void commission',
                  formatMoney(quote['commission']!, quoteCurrency),
                ),
                InfoRow(
                  'Merchant net',
                  formatMoney(quote['net']!, quoteCurrency),
                ),
                InfoRow(
                  'Customer payable',
                  formatMoney(quote['payable']!, quoteCurrency),
                ),
              ],
            ),
            const Text('Payment mode', style: TextStyle(color: AppTheme.muted)),
            const SizedBox(height: 8),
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
            FilledButton(
              onPressed: () async {
                try {
                  _intentKey ??= createIdempotencyKey('checkout');
                  final TransactionResult result;
                  if (_mode == 'MODE_1_SPLIT') {
                    result = await widget.controller.submitCatalogCheckout(
                      CatalogCheckoutIntent(
                        idempotencyKey: _intentKey!,
                        businessId: cart.first.businessId,
                        memberId: state.activeMemberId,
                        lines: cart
                            .map(
                              (c) => CatalogLineIntent(
                                catalogItemId: c.catalogItemId,
                                quantity: int.tryParse(c.quantity) ?? 1,
                              ),
                            )
                            .toList(),
                      ),
                    );
                  } else {
                    result = await widget.controller.submitMerchantAttestedSale(
                      MerchantAttestedSaleIntent(
                        idempotencyKey: _intentKey!,
                        businessId: cart.first.businessId,
                        memberId: state.activeMemberId,
                        amountMinor: quote['payable']!,
                        reference: 'Cart checkout — merchant confirmed',
                      ),
                    );
                  }
                  if (context.mounted) {
                    _showReceipt(
                      context,
                      result.order,
                      payment: result.payment,
                    );
                  }
                } catch (_) {
                  // The controller has already published a typed message that
                  // the shell renders. The rejection is also recorded here as a
                  // closed-allowlist event, so a failure is never silent and no
                  // free-form exception text is logged.
                  RedactedLogger.info(
                    DemoLogEvent.clientActionRejected,
                    LogFields()
                        .operation('DEMO_CAPTURE')
                        .outcome('REJECTED')
                        .currency(cart.first.currencyCode),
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
        ],
      ),
    );
  }

  void _showReceipt(BuildContext context, Order? order, {Payment? payment}) {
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
            const SizedBox(height: 12),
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
            InfoRow('Status', order?.orderStatus ?? '—'),
            InfoRow(
              'Capture provenance',
              payment == null
                  ? '—'
                  : '${payment.captureSource.name} · ${payment.verificationLevel}',
            ),
            const SizedBox(height: 10),
            const Text(
              'No real money was transferred.',
              style: TextStyle(color: AppTheme.muted, fontSize: 12),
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

String _resolvedRate(AppState state, String businessId, String? catalogItemId) {
  final business = findById(state.businesses, businessId);
  final item = findById(state.catalogItems, catalogItemId ?? '');
  final category = findById(
    state.commissionCategories,
    item?.commissionCategoryId ?? '',
  );
  if (business?.customCommissionRateBps != null) {
    return business!.customCommissionRateBps!;
  }
  if (category?.defaultCommissionRateBps != null) {
    return category!.defaultCommissionRateBps!;
  }
  return state.config.globalDefaultRateBps;
}

Map<String, String> quoteCartForDisplay(AppState state, List<CartEntry> cart) {
  final resolved = cart
      .map(
        (c) => QuoteLineInput(
          catalogItemId: c.catalogItemId,
          itemNameSnapshot: c.itemNameSnapshot,
          quantity: c.quantity,
          unitPriceMinor: c.unitPriceMinor,
          lineDiscountMinor: c.lineDiscountMinor,
          rateBpsSnapshot: _resolvedRate(state, c.businessId, c.catalogItemId),
          rateSourceSnapshot: 'CATEGORY_RATE',
        ),
      )
      .toList();
  final quote = quoteCart(resolved);
  return {
    'subtotal': quote.subtotalMinor,
    'base': quote.commissionBaseMinor,
    'commission': quote.commissionMinor,
    'net': quote.merchantNetMinor,
    'payable': quote.customerPayableMinor,
  };
}

class MembershipScreen extends StatelessWidget {
  const MembershipScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final member =
        findById(state.members, state.activeMemberId) ?? state.members.first;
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
    final entitlement = _entitlementFor(state, member.id);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        Text(
          'Digital membership',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 14),
        Card(
          color: AppTheme.panelSoft,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${member.name} · ${member.memberNumber}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  card.cardNumber,
                  style: const TextStyle(
                    color: AppTheme.accent,
                    fontSize: 22,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    StatusChip(membership.status),
                    const SizedBox(width: 8),
                    StatusChip(card.status, title: 'card ${card.status}'),
                    const SizedBox(width: 8),
                    StatusChip(token.status, title: 'QR ${token.status}'),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'QR token',
          subtitle: 'DEMO QR — NOT A LIVE CREDENTIAL',
          children: [
            InfoRow('Token', token.tokenId),
            InfoRow(
              'Validity',
              '${membership.validFrom} → ${membership.validUntil}',
            ),
            if (entitlement.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.danger.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  entitlement.join('\n'),
                  style: const TextStyle(color: AppTheme.danger, fontSize: 12),
                ),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: card.status == 'ACTIVE'
                        ? () => controller.regenerateQr(card.id)
                        : null,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Regenerate'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: card.status == 'ACTIVE'
                        ? () => controller.revokeCard(card.id)
                        : () => controller.reactivateCard(card.id),
                    icon: const Icon(Icons.block),
                    label: Text(
                      card.status == 'ACTIVE' ? 'Revoke' : 'Reactivate',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        SectionCard(
          title: 'Jordan Lee scenario · VC-000130',
          subtitle: 'Expired membership, active card, active QR — lifecycles are independent.',
          children: const [
            InfoRow('Identity', 'Can be verified by QR'),
            InfoRow('Membership', 'EXPIRED → no perk eligibility'),
            InfoRow('Normal sale', 'Permitted; perk redemption denied'),
          ],
        ),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => OnboardingScreen(controller: controller),
            ),
          ),
          icon: const Icon(Icons.person_add),
          label: const Text('Register new demo member'),
        ),
      ],
    );
  }
}

List<String> _entitlementFor(AppState state, String memberId) {
  final membership = state.memberships.firstWhere(
    (m) => m.memberId == memberId,
  );
  final member = findById(state.members, memberId)!;
  final reasons = <String>[];
  if (member.status != 'ACTIVE') reasons.add('member not active');
  if (membership.status != 'ACTIVE') reasons.add('membership not active');
  final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  if (today.compareTo(membership.validFrom) < 0 ||
      today.compareTo(membership.validUntil) > 0) {
    reasons.add('membership not valid on current date');
  }
  return reasons;
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Register demo member')),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          const DemoNotice(compact: true),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _email,
            decoration: const InputDecoration(labelText: 'Email (optional)'),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () async {
              await widget.controller.onboardMember(_name.text, _email.text);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Create Core member'),
          ),
        ],
      ),
    ),
  );
}

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final orders = state.orders.reversed.toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        Text('Activity', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 6),
        const Text(
          'Order, payment, verification and refund statuses are independent.',
          style: TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        if (orders.isEmpty)
          const EmptyState('No activity yet.')
        else
          ...orders.map((o) {
            final payment = state.payments.cast<Payment?>().firstWhere(
              (p) => p?.orderId == o.id,
              orElse: () => null,
            );
            return Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(14),
                title: Text(
                  '${o.displayId} · ${formatMoney(o.customerPayableMinor, CurrencyConfig.of(o.currencyCode))}',
                  style: const TextStyle(color: Colors.white),
                ),
                subtitle: Wrap(
                  spacing: 6,
                  children: [
                    StatusChip(o.orderStatus),
                    if (payment != null) StatusChip(payment.paymentStatus),
                    if (payment != null) StatusChip(payment.verificationLevel),
                  ],
                ),
                trailing: const Icon(
                  Icons.receipt_long,
                  color: AppTheme.accent,
                ),
                onTap: () => _receipt(context, o, payment),
              ),
            );
          }),
      ],
    );
  }

  void _receipt(BuildContext context, Order order, Payment? payment) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.panel,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Receipt ${order.displayId}',
              style: const TextStyle(color: Colors.white, fontSize: 18),
            ),
            InfoRow(
              'Payable',
              formatMoney(
                order.customerPayableMinor,
                CurrencyConfig.of(order.currencyCode),
              ),
            ),
            InfoRow(
              'Commission base',
              formatMoney(
                order.commissionBaseMinor,
                CurrencyConfig.of(order.currencyCode),
              ),
            ),
            InfoRow('Payment mode', payment?.paymentMode ?? 'none'),
            InfoRow('Verification', payment?.verificationLevel ?? 'none'),
            InfoRow('Refunded', payment?.cumulativeRefundedMinor ?? '0'),
            const SizedBox(height: 12),
            const Text(DemoBoundaryText.receipt),
          ],
        ),
      ),
    );
  }
}

class DemoBoundaryText {
  static const String receipt =
      'Receipts are read-only demo records. No real payment occurred.';
}

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      children: [
        Text('Profile', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 14),
        SectionCard(
          title: 'Active demo persona',
          children: state.members
              .map(
                (m) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: m.id == state.activeMemberId
                        ? AppTheme.accent
                        : AppTheme.panelSoft,
                    child: Text(
                      m.name[0],
                      style: TextStyle(
                        color: m.id == state.activeMemberId
                            ? AppTheme.ink
                            : Colors.white,
                      ),
                    ),
                  ),
                  title: Text(
                    '${m.name} · ${m.memberNumber}',
                    style: const TextStyle(color: Colors.white),
                  ),
                  subtitle: Text(
                    m.id == 'mem-jordan'
                        ? 'Expired membership scenario'
                        : findById(state.membershipTiers, m.tierId)?.name ?? '',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                  ),
                  onTap: () => controller.switchMember(m.id),
                ),
              )
              .toList(),
        ),
        SectionCard(
          title: 'Demo boundaries',
          children: const [
            InfoRow('Role switcher', 'Navigation aid only, not authorization'),
            InfoRow('QR', 'Placeholder token, not a live credential'),
            InfoRow('Payments', 'Simulated; no real money moves'),
            InfoRow('Ledger', 'SIMULATED_DEMO_ONLY journals'),
          ],
        ),
        OutlinedButton.icon(
          onPressed: () => controller.resetDemo(),
          icon: const Icon(Icons.restore),
          label: const Text('Reset demo data'),
        ),
      ],
    );
  }
}
