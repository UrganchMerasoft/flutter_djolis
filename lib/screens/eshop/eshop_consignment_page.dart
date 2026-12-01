import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../api/consignment_api.dart';
import '../../core/api_exception.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../core/parsing.dart';
import '../../models/consignment.dart';
import 'eshop_theme.dart';

/// Konsignatsiya yetkazmalari ro'yxati (§23).
///
/// Ikki rejim: **kutilmoqda** (do'konimga kelayotgan va tasdig'imni
/// kutayotganlari) va **hammasi** (tarix, shu jumladan kompaniya qaytarib
/// olganlari).
///
/// ## Ekranda pul yo'q
///
/// Yetkazmada narx ham, summa ham yo'q (§23): tovar sotilmaguncha
/// kompaniyanikiligicha qoladi va tasdiqlash qarz hosil qilmaydi. Shuning
/// uchun bu yerda faqat **miqdor** chiziladi va hech narsa summaga
/// qo'shilmaydi.
class EshopConsignmentPage extends StatefulWidget {
  const EshopConsignmentPage({
    super.key,
    this.api,
    this.config = const ConsignmentConfig(enabled: true),
    this.onChanged,
  });

  /// Testda almashtiriladi.
  final ConsignmentApi? api;

  /// Bo'limni ochgan joy allaqachon o'qigan sozlama.
  final ConsignmentConfig config;

  /// Tasdiqlangandan keyin: dashboard belgisini yangilash uchun.
  final VoidCallback? onChanged;

  @override
  State<EshopConsignmentPage> createState() => _EshopConsignmentPageState();
}

class _EshopConsignmentPageState extends State<EshopConsignmentPage> {
  static const int _pageSize = 20;

  ConsignmentApi? _api;
  bool _openOnly = true;
  bool _loading = true;
  bool _hasMore = true;
  bool _loadingMore = false;
  ApiException? _error;
  List<ConsignmentTransfer> _items = const [];

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    var api = widget.api;
    if (api == null) {
      // `await` dan oldin o'qiladi: async orasida `context` ga tegilmaydi.
      final settings = context.read<MySettings>();
      final eshop = await Eshop.instance(
        languageCode: () => settings.locale.languageCode,
      );
      api = ConsignmentApi(eshop.client);
    }
    if (!mounted) return;
    setState(() => _api = api);
    await _load();
  }

  Future<void> _load() async {
    final api = _api;
    if (api == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final batch = await api.transfers(openOnly: _openOnly, size: _pageSize);
      if (!mounted) return;
      setState(() {
        _items = batch;
        _hasMore = batch.length == _pageSize;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = ApiException.serverFault('consignment: $e');
      });
    }
  }

  Future<void> _more() async {
    final api = _api;
    if (api == null || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final batch = await api.transfers(
        openOnly: _openOnly,
        page: _items.length ~/ _pageSize,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...batch];
        _hasMore = batch.length == _pageSize;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      // Keyingi sahifaning xatosi ro'yxatni olib tashlamaydi: mijoz
      // allaqachon ko'rgan qatorlar joyida qolsin.
      setState(() {
        _loadingMore = false;
        _hasMore = false;
      });
    }
  }

  void _switchScope(bool openOnly) {
    if (_openOnly == openOnly) return;
    setState(() {
      _openOnly = openOnly;
      _items = const [];
      _hasMore = true;
    });
    _load();
  }

  Future<void> _open(ConsignmentTransfer row) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EshopConsignmentDetailPage(
          transferId: row.id,
          api: widget.api,
          config: widget.config,
        ),
      ),
    );
    // Detalda tasdiqlangan bo'lishi mumkin — ro'yxat va belgi yangilansin.
    if (!mounted) return;
    widget.onChanged?.call();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return EshopScaffold(
      appBar: eshopAppBar(context, title: tr(context, 'cons_title')),
      body: SafeArea(
        child: Column(
          children: [
            _scopeBar(),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _scopeBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: _scopeChip(
              key: const Key('cons-scope-open'),
              label: tr(context, 'cons_tab_open'),
              selected: _openOnly,
              onTap: () => _switchScope(true),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _scopeChip(
              key: const Key('cons-scope-all'),
              label: tr(context, 'cons_tab_all'),
              selected: !_openOnly,
              onTap: () => _switchScope(false),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scopeChip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final primary = Theme.of(context).primaryColor;
    return GlassCard(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 12),
      borderRadius: 20,
      tint: selected ? primary.withValues(alpha: 0.12) : null,
      onTap: onTap,
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? primary : Colors.black87,
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) return const EshopLoader();

    final error = _error;
    if (error != null) {
      return _Notice(
        icon: Icons.cloud_off_outlined,
        title: tr(context, 'cons_load_failed'),
        message: error.message,
        onRetry: _load,
      );
    }

    if (_items.isEmpty) {
      return _Notice(
        icon: Icons.inventory_2_outlined,
        title: tr(context, 'cons_title'),
        message: tr(
          context,
          _openOnly ? 'cons_empty_open' : 'cons_empty_all',
        ),
        onRetry: _load,
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: _items.length + (_hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _items.length) {
            _more();
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            );
          }
          return _row(_items[index]);
        },
      ),
    );
  }

  Widget _row(ConsignmentTransfer t) {
    final muted = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: Colors.grey.shade800);
    return GlassCard(
      key: Key('cons-row-${t.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      borderRadius: 20,
      onTap: () => _open(t),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t.transferNumber ?? '#${t.id}',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              _statusChip(t),
            ],
          ),
          if (t.storeName != null) ...[
            const SizedBox(height: 6),
            Text(t.storeName!, style: Theme.of(context).textTheme.bodyMedium),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              if (t.transferDate != null) ...[
                Icon(Icons.event_outlined, size: 14, color: Colors.grey.shade700),
                const SizedBox(width: 4),
                Text(_day.format(t.transferDate!), style: muted),
                const SizedBox(width: 12),
              ],
              if (t.lineCount != null) ...[
                Icon(Icons.list_alt_outlined, size: 14, color: Colors.grey.shade700),
                const SizedBox(width: 4),
                Text(
                  trp(context, 'cons_lines', {'count': '${t.lineCount}'}),
                  style: muted,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusChip(ConsignmentTransfer t) {
    final awaiting = t.isAwaiting && !t.isPickup;
    final color = awaiting
        ? Colors.orange.shade800
        : (t.isReceived ? Colors.green.shade700 : Colors.grey.shade700);
    final label = t.isPickup && !t.isReceived
        ? tr(context, 'cons_direction_out')
        : (awaiting
            ? tr(context, 'cons_awaiting')
            : _statusLabel(context, t.status));
    return Container(
      key: Key('cons-status-${t.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// Bitta yetkazma: qatorlar va «qabul qildim» tasdig'i (§23).
class EshopConsignmentDetailPage extends StatefulWidget {
  const EshopConsignmentDetailPage({
    super.key,
    required this.transferId,
    this.api,
    this.config = const ConsignmentConfig(enabled: true),
  });

  final int transferId;
  final ConsignmentApi? api;
  final ConsignmentConfig config;

  @override
  State<EshopConsignmentDetailPage> createState() =>
      _EshopConsignmentDetailPageState();
}

class _EshopConsignmentDetailPageState
    extends State<EshopConsignmentDetailPage> {
  ConsignmentApi? _api;
  bool _loading = true;
  bool _confirming = false;
  ApiException? _error;
  String? _failure;
  ConsignmentTransferDetail? _detail;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    var api = widget.api;
    if (api == null) {
      final settings = context.read<MySettings>();
      final eshop = await Eshop.instance(
        languageCode: () => settings.locale.languageCode,
      );
      api = ConsignmentApi(eshop.client);
    }
    if (!mounted) return;
    setState(() => _api = api);
    await _load();
  }

  Future<void> _load() async {
    final api = _api;
    if (api == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await api.transfer(widget.transferId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = ApiException.serverFault('consignment detail: $e');
      });
    }
  }

  /// Tasdiqlash: sana va ixtiyoriy izoh so'raladi.
  Future<void> _confirm() async {
    final detail = _detail;
    final api = _api;
    if (detail == null || api == null || _confirming) return;

    final result = await showModalBottomSheet<_ConfirmInput>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ConfirmSheet(head: detail.head),
    );
    if (result == null || !mounted) return;

    setState(() {
      _confirming = true;
      _failure = null;
    });
    try {
      final updated = await api.confirm(
        widget.transferId,
        receiveDate: result.date,
        note: result.note,
      );
      if (!mounted) return;
      setState(() {
        _detail = updated;
        _confirming = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _confirming = false;
        _failure = _confirmError(e);
      });
      // Holat o'zgargan bo'lishi mumkin (omborxona qabul qilgan, bekor
      // qilingan): haqiqatni serverdan qayta o'qiymiz.
      if (e.status == 404 || e.businessRule == 'TRANSFER_NOT_CONFIRMABLE') {
        await _load();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _confirming = false;
        _failure = tr(context, 'cons_confirm_failed');
      });
    }
  }

  /// Serverning `businessRule` i bo'yicha matn; boshqasida server matni.
  String _confirmError(ApiException e) => switch (e.businessRule) {
        'TRANSFER_NOT_CONFIRMABLE' => tr(context, 'cons_not_confirmable'),
        'RECEIVE_DATE_INVALID' => tr(context, 'cons_date_invalid'),
        _ => e.status == 404 ? tr(context, 'cons_not_found') : e.message,
      };

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    return EshopScaffold(
      appBar: eshopAppBar(context, title: tr(context, 'cons_detail_title')),
      body: SafeArea(
        child: _loading
            ? const EshopLoader()
            : (_error != null
                ? _Notice(
                    icon: Icons.cloud_off_outlined,
                    title: tr(context, 'cons_load_failed'),
                    message: _error!.message,
                    onRetry: _load,
                  )
                : (detail == null
                    ? const SizedBox.shrink()
                    : _content(detail))),
      ),
      bottomNavigationBar:
          detail != null && detail.head.canConfirm ? _confirmBar() : null,
    );
  }

  Widget _confirmBar() => EshopBottomBar(
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            key: const Key('cons-confirm'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).primaryColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
            ),
            onPressed: _confirming ? null : _confirm,
            child: _confirming
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    tr(context, 'cons_confirm'),
                    style: const TextStyle(color: Colors.white),
                  ),
          ),
        ),
      );

  Widget _content(ConsignmentTransferDetail detail) {
    final head = detail.head;
    final muted = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: Colors.grey.shade800);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        GlassCard(
          stretch: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                head.transferNumber ?? '#${head.id}',
                key: const Key('cons-detail-number'),
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (head.storeName != null)
                _line(Icons.store_outlined, head.storeName!),
              if (head.storeAddress != null)
                _line(Icons.place_outlined, head.storeAddress!),
              if (head.transferDate != null)
                _line(Icons.local_shipping_outlined,
                    _day.format(head.transferDate!)),
              if (head.driverName != null)
                _line(Icons.person_outline,
                    trp(context, 'cons_driver', {'name': head.driverName!})),
              if (head.vehicle != null)
                _line(Icons.directions_car_outlined,
                    trp(context, 'cons_vehicle', {'plate': head.vehicle!})),
              if (head.customerConfirmedAt != null)
                _line(
                  Icons.verified_outlined,
                  trp(context, 'cons_confirmed_at', {
                    'date': _day.format(head.customerConfirmedAt!),
                  }),
                ),
              if (widget.config.isRequired && head.canConfirm) ...[
                const SizedBox(height: 8),
                Text(
                  tr(context, 'cons_required_hint'),
                  key: const Key('cons-required-hint'),
                  style: muted?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
        if (detail.notes != null) ...[
          const SizedBox(height: 12),
          _noteCard(tr(context, 'cons_company_note'), detail.notes!),
        ],
        if (detail.customerConfirmNote != null) ...[
          const SizedBox(height: 12),
          _noteCard(
            tr(context, 'cons_my_note'),
            detail.customerConfirmNote!,
          ),
        ],
        if (_failure != null) ...[
          const SizedBox(height: 12),
          GlassCard(
            stretch: true,
            tint: Colors.red.withValues(alpha: 0.08),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline, color: Colors.red.shade700, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _failure!,
                    key: const Key('cons-failure'),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        GlassCard(
          stretch: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassCardTitle(
                title: tr(context, 'cons_lines_title'),
                icon: Icons.inventory_2_outlined,
              ),
              const SizedBox(height: 8),
              for (final line in detail.lines) _lineRow(line),
              if (detail.lines.isEmpty)
                Text(tr(context, 'cons_no_lines'), style: muted),
            ],
          ),
        ),
      ],
    );
  }

  Widget _noteCard(String title, String body) => GlassCard(
        stretch: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassCardTitle(title: title, icon: Icons.sticky_note_2_outlined),
            const SizedBox(height: 6),
            Text(body, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      );

  Widget _line(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 15, color: Colors.grey.shade700),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
            ),
          ],
        ),
      );

  /// Tovar qatori: chapda nom va kod, o'ngda **miqdor** — narx yo'q.
  Widget _lineRow(ConsignmentLine line) {
    final muted = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: Colors.grey.shade800);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.productName,
                    style: Theme.of(context).textTheme.bodyMedium),
                if (line.productCode != null || line.batchNo != null)
                  Text(
                    [
                      if (line.productCode != null) line.productCode!,
                      if (line.batchNo != null) line.batchNo!,
                    ].join(' · '),
                    style: muted,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            line.uomName == null
                ? _qty.format(line.qty)
                : '${_qty.format(line.qty)} ${line.uomName}',
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Tasdiqlash oynasining natijasi.
class _ConfirmInput {
  const _ConfirmInput(this.date, this.note);

  final DateTime? date;
  final String? note;
}

/// Sana + izoh. Sana **`transferDate` … bugun** oralig'idan tanlanadi:
/// undan tashqarisi serverda `409 RECEIVE_DATE_INVALID` bo'lardi.
class _ConfirmSheet extends StatefulWidget {
  const _ConfirmSheet({required this.head});

  final ConsignmentTransfer head;

  @override
  State<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends State<_ConfirmSheet> {
  final TextEditingController _note = TextEditingController();
  late DateTime _date = _today;

  /// Bugun — Toshkent devor-soati bo'yicha, qurilma zonasi bo'yicha emas.
  static DateTime get _today {
    final now = nowTashkent();
    return DateTime(now.year, now.month, now.day);
  }

  /// Quyi chegara: jo'natilgan kun. Kelmasa — bir yil orqaga, server baribir
  /// o'zi tekshiradi.
  DateTime get _first {
    final from = widget.head.transferDate;
    if (from == null) return _today.subtract(const Duration(days: 365));
    final d = DateTime(from.year, from.month, from.day);
    return d.isAfter(_today) ? _today : d;
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _first,
      lastDate: _today,
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, 'cons_confirm_title'),
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Text(tr(context, 'cons_confirm_date'),
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            key: const Key('cons-pick-date'),
            onPressed: _pick,
            icon: const Icon(Icons.event_outlined),
            label: Text(_day.format(_date)),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('cons-note'),
            controller: _note,
            maxLength: 500,
            maxLines: 2,
            decoration: eshopInputDecoration(
              context,
              labelText: tr(context, 'cons_confirm_note'),
              hintText: tr(context, 'cons_confirm_note_hint'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton(
              key: const Key('cons-confirm-send'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).primaryColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
              ),
              onPressed: () => Navigator.of(context).pop(
                _ConfirmInput(_date, _note.text),
              ),
              child: Text(
                tr(context, 'cons_confirm_send'),
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bo'sh / xato holati uchun umumiy blok.
class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.message,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String message;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: GlassCard(
          stretch: true,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: Colors.grey.shade700),
              const SizedBox(height: 12),
              Text(
                title,
                key: const Key('cons-notice-title'),
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey.shade800,
                    ),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                TextButton(
                  key: const Key('cons-retry'),
                  onPressed: () => onRetry!(),
                  child: Text(tr(context, 'gl_retry')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _statusLabel(BuildContext context, String status) => switch (status) {
      'APPROVED' => tr(context, 'cons_status_approved'),
      'DISPATCHED' => tr(context, 'cons_status_dispatched'),
      'ARRIVED' => tr(context, 'cons_status_arrived'),
      'RECEIVED' => tr(context, 'cons_status_received'),
      'CANCELED' => tr(context, 'cons_status_canceled'),
      'REJECTED' => tr(context, 'cons_status_rejected'),
      // Noma'lum status o'zgarishsiz ko'rsatiladi: server yangisini
      // qo'shsa ekran yiqilmaydi.
      _ => status,
    };

final DateFormat _day = DateFormat('dd.MM.yyyy');

/// Miqdor: butun bo'lsa kasrsiz. **Pul emas** — valyuta kodi qo'shilmaydi.
final NumberFormat _qtyWhole = NumberFormat.decimalPattern('ru');
final NumberFormat _qtyFraction = NumberFormat('#,##0.##', 'ru');
final _QtyFormat _qty = _QtyFormat();

class _QtyFormat {
  String format(double value) => value == value.roundToDouble()
      ? _qtyWhole.format(value)
      : _qtyFraction.format(value);
}
