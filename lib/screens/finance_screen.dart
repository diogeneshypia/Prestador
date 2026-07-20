import 'package:flutter/material.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';
import '../utils/app_formatters.dart';
import '../utils/app_responsive.dart';
import '../widgets/common_widgets.dart';

class FinanceScreen extends StatefulWidget {
  const FinanceScreen({super.key, required this.repository});

  final AppRepository repository;

  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends State<FinanceScreen> {
  String _type = '';
  late DateTime _start = DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _end = DateTime(
    DateTime.now().year,
    DateTime.now().month + 1,
    0,
  );

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Financeiro')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_card_outlined),
        label: const Text('Lançamento'),
      ),
      body: FutureBuilder<List<FinancialTransaction>>(
        future: widget.repository.getTransactions(
          start: _start,
          end: _end,
          type: _type.isEmpty ? null : _type,
        ),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final transactions = snapshot.data!;
          final revenue = transactions
              .where((item) => item.type == 'receita')
              .fold(0.0, (sum, item) => sum + item.amount);
          final expenses = transactions
              .where((item) => item.type == 'despesa')
              .fold(0.0, (sum, item) => sum + item.amount);
          final fixed = transactions
              .where((item) => item.type == 'despesa' && item.isFixed)
              .fold(0.0, (sum, item) => sum + item.amount);
          final variable = transactions
              .where((item) => item.type == 'despesa' && !item.isFixed)
              .fold(0.0, (sum, item) => sum + item.amount);
          final averageTicket = revenue == 0
              ? 0.0
              : revenue /
                    transactions
                        .where((item) => item.type == 'receita')
                        .length
                        .clamp(1, 9999);
          return ListView(
            padding: res.screenPadding,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickStart,
                      icon: const Icon(Icons.date_range),
                      label: Text(AppFormatters.date(_start)),
                    ),
                  ),
                  SizedBox(width: res.spacingMd),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickEnd,
                      icon: const Icon(Icons.event),
                      label: Text(AppFormatters.date(_end)),
                    ),
                  ),
                ],
              ),
              SizedBox(height: res.spacingMd),
              Wrap(
                spacing: res.spacingMd,
                children: [
                  ChoiceChip(
                    label: const Text('Tudo'),
                    selected: _type.isEmpty,
                    onSelected: (_) => setState(() => _type = ''),
                  ),
                  ChoiceChip(
                    label: const Text('Receitas'),
                    selected: _type == 'receita',
                    onSelected: (_) => setState(() => _type = 'receita'),
                  ),
                  ChoiceChip(
                    label: const Text('Despesas'),
                    selected: _type == 'despesa',
                    onSelected: (_) => setState(() => _type = 'despesa'),
                  ),
                ],
              ),
              SizedBox(height: res.spacingLg),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth > 700 ? 4 : 2;
                  return GridView.count(
                    crossAxisCount: columns,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: columns == 2 ? 1.05 : 1.5,
                    children: [
                      SummaryCard(
                        title: 'Faturamento bruto',
                        value: AppFormatters.currency(revenue),
                        icon: Icons.trending_up,
                        color: Colors.green,
                      ),
                      SummaryCard(
                        title: 'Lucro líquido',
                        value: AppFormatters.currency(revenue - expenses),
                        icon: Icons.savings_outlined,
                        color: Colors.teal,
                      ),
                      SummaryCard(
                        title: 'Despesas fixas',
                        value: AppFormatters.currency(fixed),
                        icon: Icons.receipt_long_outlined,
                        color: Colors.redAccent,
                      ),
                      SummaryCard(
                        title: 'Ticket médio',
                        value: AppFormatters.currency(averageTicket),
                        icon: Icons.payments_outlined,
                        color: Colors.indigo,
                        subtitle:
                            'Variáveis: ${AppFormatters.currency(variable)}',
                      ),
                    ],
                  );
                },
              ),
              SectionHeader(
                title: 'Lançamentos',
                subtitle: '${transactions.length} registro(s)',
              ),
              if (transactions.isEmpty)
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.account_balance_wallet_outlined),
                    title: Text('Nenhum lançamento no período'),
                  ),
                )
              else
                ...transactions.map(
                  (item) => Padding(
                    padding: EdgeInsets.only(bottom: res.spacingSm),
                    child: _TransactionCard(
                      transaction: item,
                      onEdit: () => _openForm(item),
                      onDelete: () => _delete(item),
                      onMarkPaid: () => _markPaid(item),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _pickStart() async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDate: _start,
    );
    if (date != null) setState(() => _start = date);
  }

  Future<void> _pickEnd() async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDate: _end,
    );
    if (date != null) setState(() => _end = date);
  }

  Future<void> _openForm([FinancialTransaction? transaction]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FinancialFormScreen(
          repository: widget.repository,
          transaction: transaction,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _delete(FinancialTransaction transaction) async {
    if (!await confirmDelete(context, transaction.description)) return;
    await widget.repository.deleteTransaction(transaction.id);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Lançamento excluído.')));
    setState(() {});
  }

  Future<void> _markPaid(FinancialTransaction transaction) async {
    await widget.repository.saveTransaction(
      transaction.copyWith(status: 'paga'),
    );
    if (mounted) setState(() {});
  }
}

class _TransactionCard extends StatelessWidget {
  const _TransactionCard({
    required this.transaction,
    required this.onEdit,
    required this.onDelete,
    required this.onMarkPaid,
  });

  final FinancialTransaction transaction;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onMarkPaid;

  @override
  Widget build(BuildContext context) {
    final isRevenue = transaction.type == 'receita';
    final color = isRevenue ? Colors.green : Colors.redAccent;
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(
            isRevenue ? Icons.arrow_downward : Icons.arrow_upward,
            color: color,
          ),
        ),
        title: Text(transaction.description),
        subtitle: Text(
          '${transaction.category} • ${transaction.status}\n'
          '${AppFormatters.date(transaction.date)}'
          '${transaction.dueDate == null ? '' : ' • vence ${AppFormatters.date(transaction.dueDate!)}'}',
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'edit') onEdit();
            if (value == 'delete') onDelete();
            if (value == 'paid') onMarkPaid();
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              enabled: false,
              child: Text(AppFormatters.currency(transaction.amount)),
            ),
            const PopupMenuItem(
              value: 'edit',
              child: ListTile(leading: Icon(Icons.edit), title: Text('Editar')),
            ),
            if (transaction.status != 'paga')
              const PopupMenuItem(
                value: 'paid',
                child: ListTile(
                  leading: Icon(Icons.task_alt),
                  title: Text('Marcar como paga'),
                ),
              ),
            const PopupMenuItem(
              value: 'delete',
              child: ListTile(
                leading: Icon(Icons.delete),
                title: Text('Excluir'),
              ),
            ),
          ],
        ),
        onTap: onEdit,
      ),
    );
  }
}

class FinancialFormScreen extends StatefulWidget {
  const FinancialFormScreen({
    super.key,
    required this.repository,
    this.transaction,
  });

  final AppRepository repository;
  final FinancialTransaction? transaction;

  @override
  State<FinancialFormScreen> createState() => _FinancialFormScreenState();
}

class _FinancialFormScreenState extends State<FinancialFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _description = TextEditingController(
    text: widget.transaction?.description ?? '',
  );
  late final _category = TextEditingController(
    text: widget.transaction?.category ?? '',
  );
  late final _amount = TextEditingController(
    text:
        widget.transaction?.amount.toStringAsFixed(2).replaceAll('.', ',') ??
        '0',
  );
  late final _notes = TextEditingController(
    text: widget.transaction?.notes ?? '',
  );
  late final String _id = widget.transaction?.id ?? widget.repository.newId();
  late String _type = widget.transaction?.type ?? 'despesa';
  late String _status = widget.transaction?.status ?? 'pendente';
  late bool _recurring = widget.transaction?.recurring ?? false;
  late bool _isFixed = widget.transaction?.isFixed ?? false;
  late String _frequency = widget.transaction?.frequency ?? 'única';
  late DateTime _date = widget.transaction?.date ?? DateTime.now();
  DateTime? _dueDate;

  @override
  void initState() {
    super.initState();
    _dueDate = widget.transaction?.dueDate;
  }

  @override
  void dispose() {
    _description.dispose();
    _category.dispose();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.transaction == null ? 'Novo lançamento' : 'Editar lançamento',
        ),
        actions: [
          IconButton(
            tooltip: 'Salvar',
            onPressed: _save,
            icon: const Icon(Icons.save),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: res.screenPadding,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'despesa',
                  icon: Icon(Icons.arrow_upward),
                  label: Text('Despesa'),
                ),
                ButtonSegment(
                  value: 'receita',
                  icon: Icon(Icons.arrow_downward),
                  label: Text('Receita'),
                ),
              ],
              selected: {_type},
              onSelectionChanged: (value) =>
                  setState(() => _type = value.first),
            ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _description,
              decoration: const InputDecoration(
                labelText: 'Descrição',
                prefixIcon: Icon(Icons.description_outlined),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Informe a descrição.'
                  : null,
            ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _category,
              decoration: const InputDecoration(
                labelText: 'Categoria',
                prefixIcon: Icon(Icons.category_outlined),
              ),
            ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _amount,
              decoration: const InputDecoration(
                labelText: 'Valor',
                prefixIcon: Icon(Icons.payments_outlined),
              ),
              keyboardType: TextInputType.number,
              inputFormatters: AppFormatters.currencyInput,
            ),
            SizedBox(height: res.spacingLg),
            DropdownButtonFormField<String>(
              initialValue: _status,
              decoration: const InputDecoration(
                labelText: 'Status',
                prefixIcon: Icon(Icons.flag_outlined),
              ),
              items: const ['pendente', 'paga', 'atrasada', 'parcial']
                  .map(
                    (status) =>
                        DropdownMenuItem(value: status, child: Text(status)),
                  )
                  .toList(),
              onChanged: (value) =>
                  setState(() => _status = value ?? 'pendente'),
            ),
            SizedBox(height: res.spacingLg),
            Row(
              children: [
                Expanded(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.calendar_today),
                    title: const Text('Data'),
                    subtitle: Text(AppFormatters.date(_date)),
                    onTap: () => _pickDate(false),
                  ),
                ),
                Expanded(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_busy),
                    title: const Text('Vencimento'),
                    subtitle: Text(
                      _dueDate == null
                          ? 'Sem vencimento'
                          : AppFormatters.date(_dueDate!),
                    ),
                    onTap: () => _pickDate(true),
                  ),
                ),
              ],
            ),
            SwitchListTile(
              value: _isFixed,
              onChanged: (value) => setState(() => _isFixed = value),
              title: const Text('Despesa fixa'),
              secondary: const Icon(Icons.repeat),
            ),
            SwitchListTile(
              value: _recurring,
              onChanged: (value) => setState(() => _recurring = value),
              title: const Text('Recorrente'),
              secondary: const Icon(Icons.sync),
            ),
            if (_recurring)
              DropdownButtonFormField<String>(
                initialValue: _frequency,
                decoration: const InputDecoration(
                  labelText: 'Frequência',
                  prefixIcon: Icon(Icons.update),
                ),
                items: const ['mensal', 'semanal', 'anual', 'única']
                    .map(
                      (value) =>
                          DropdownMenuItem(value: value, child: Text(value)),
                    )
                    .toList(),
                onChanged: (value) =>
                    setState(() => _frequency = value ?? 'mensal'),
              ),
            SizedBox(height: res.spacingLg),
            TextFormField(
              controller: _notes,
              decoration: const InputDecoration(
                labelText: 'Observações',
                prefixIcon: Icon(Icons.notes_outlined),
              ),
              minLines: 3,
              maxLines: 5,
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(res.spacingXl),
          child: FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Salvar lançamento'),
          ),
        ),
      ),
    );
  }

  Future<void> _pickDate(bool dueDate) async {
    final selected = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDate: dueDate ? (_dueDate ?? _date) : _date,
    );
    if (selected == null) return;
    setState(() {
      if (dueDate) {
        _dueDate = selected;
      } else {
        _date = selected;
      }
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.repository.saveTransaction(
      FinancialTransaction(
        id: _id,
        type: _type,
        description: _description.text.trim(),
        category: _category.text.trim().isEmpty
            ? 'Outros'
            : _category.text.trim(),
        amount: AppFormatters.parseCurrency(_amount.text),
        date: _date,
        dueDate: _dueDate,
        status: _status,
        recurring: _recurring,
        frequency: _recurring ? _frequency : 'única',
        notes: _notes.text.trim(),
        attachmentPath: widget.transaction?.attachmentPath,
        workOrderId: widget.transaction?.workOrderId,
        materialId: widget.transaction?.materialId,
        isFixed: _isFixed,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Lançamento salvo.')));
    Navigator.pop(context);
  }
}
