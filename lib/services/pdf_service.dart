import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/app_models.dart';
import '../utils/app_constants.dart';
import '../utils/app_formatters.dart';

class PdfService {
  final _date = DateFormat('dd/MM/yyyy', 'pt_BR');

  Future<File> generateWorkOrderPdf({
    required WorkOrder order,
    required CompanySettings settings,
    required List<Attachment> attachments,
  }) async {
    final document = pw.Document();
    final isFreePlan = settings.plan == 'free';
    final logo = await _loadImage(settings.logoPath);
    final signature = await _loadImage(order.signaturePath);
    final providerSignature = settings.useDefaultSignature
        ? await _loadImage(settings.defaultSignaturePath)
        : null;

    document.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          margin: const pw.EdgeInsets.all(28),
          theme: pw.ThemeData.withFont(),
        ),
        footer: (context) => _footer(isFreePlan: isFreePlan),
        build: (context) => [
          _header(settings, order, logo),
          pw.SizedBox(height: 16),
          _sectionTitle('Dados do cliente'),
          _keyValues([
            ['Cliente', order.customerName],
            ['Empresa/solicitante', order.companyRequester ?? '-'],
            ['Telefone', order.phone ?? '-'],
            ['WhatsApp', order.whatsapp ?? '-'],
            ['Endereço', order.serviceAddress ?? '-'],
            ['CEP', order.zipCode ?? '-'],
            ['Localização', order.mapLink ?? '-'],
          ]),
          pw.SizedBox(height: 12),
          _sectionTitle('Solicitação'),
          pw.Text(order.problemDescription),
          pw.SizedBox(height: 12),
          if (order.services.isNotEmpty) ...[
            _sectionTitle('Serviços'),
            pw.TableHelper.fromTextArray(
              headers: const ['Serviço', 'Descrição', 'Valor'],
              data: order.services
                  .map(
                    (item) => [
                      item.name,
                      item.description,
                      AppFormatters.currency(item.price),
                    ],
                  )
                  .toList(),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
              cellAlignment: pw.Alignment.centerLeft,
              cellAlignments: {2: pw.Alignment.centerRight},
            ),
            pw.SizedBox(height: 12),
          ],
          if (order.materials.isNotEmpty) ...[
            _sectionTitle('Materiais usados'),
            pw.TableHelper.fromTextArray(
              headers: const ['Material', 'Qtd.', 'Unit.', 'Total'],
              data: order.materials
                  .map(
                    (item) => [
                      item.materialName,
                      item.quantity.toStringAsFixed(2),
                      AppFormatters.currency(item.unitCost),
                      AppFormatters.currency(item.total),
                    ],
                  )
                  .toList(),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
              cellAlignment: pw.Alignment.centerLeft,
              cellAlignments: {
                1: pw.Alignment.centerRight,
                2: pw.Alignment.centerRight,
                3: pw.Alignment.centerRight,
              },
            ),
            pw.SizedBox(height: 12),
          ],
          _sectionTitle('Resumo financeiro'),
          _totals(order),
          pw.SizedBox(height: 12),
          _sectionTitle('Pagamento e condições'),
          _keyValues([
            ['Forma de pagamento', order.paymentMethod ?? '-'],
            ['Status do pagamento', order.paymentStatus],
            [
              'Entrada/pagamento parcial',
              AppFormatters.currency(order.partialPaid),
            ],
            ['Saldo restante', AppFormatters.currency(order.balanceDue)],
            [
              'Parcelas',
              order.installments <= 1 ? 'À vista' : '${order.installments}x',
            ],
            ['Garantia', '${order.warrantyDays} dias'],
            ['Validade do orçamento', '${order.quoteValidityDays} dias'],
          ]),
          if ((order.customerNotes ?? '').isNotEmpty) ...[
            pw.SizedBox(height: 12),
            _sectionTitle('Observações para o cliente'),
            pw.Text(order.customerNotes!),
          ],
          pw.SizedBox(height: 12),
          _sectionTitle('Termo de aceite'),
          pw.Text(
            settings.legalNotes?.isNotEmpty == true
                ? settings.legalNotes!
                : 'Declaro ciência e aceite dos serviços e valores descritos nesta ordem de serviço.',
          ),
          pw.SizedBox(height: 24),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: _signatureBox(
                  title: 'Assinatura do cliente',
                  image: signature,
                ),
              ),
              pw.SizedBox(width: 24),
              pw.Expanded(
                child: _signatureBox(
                  title: 'Assinatura do prestador',
                  image: providerSignature,
                ),
              ),
            ],
          ),
          if (order.signedDocumentPath?.isNotEmpty == true ||
              attachments.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            _sectionTitle('Anexos'),
            pw.Bullet(
              text: order.signedDocumentPath?.isNotEmpty == true
                  ? 'Documento assinado: ${p.basename(order.signedDocumentPath!)}'
                  : 'Documento assinado: não anexado',
            ),
            ...attachments.map((item) => pw.Bullet(text: item.fileName)),
          ],
          if (isFreePlan) ...[
            pw.SizedBox(height: 12),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(8),
              color: PdfColors.grey100,
              child: pw.Text(
                AppConstants.generatedBy,
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(
                  fontSize: 9,
                  color: PdfColors.grey700,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    final file = await _outputFile('os_${order.displayNumber}.pdf');
    await file.writeAsBytes(await document.save());
    return file;
  }

  Future<File> generateFinancialReport({
    required DateTime start,
    required DateTime end,
    required List<FinancialTransaction> transactions,
    required DashboardStats stats,
  }) async {
    final document = pw.Document();
    final revenue = transactions
        .where((item) => item.type == 'receita')
        .fold(0.0, (sum, item) => sum + item.amount);
    final expenses = transactions
        .where((item) => item.type == 'despesa')
        .fold(0.0, (sum, item) => sum + item.amount);

    document.addPage(
      pw.MultiPage(
        pageTheme: const pw.PageTheme(margin: pw.EdgeInsets.all(28)),
        footer: (context) => _footer(isFreePlan: false),
        build: (context) => [
          pw.Text(
            'Relatório financeiro - ${AppConstants.appName}',
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text('Período: ${_date.format(start)} a ${_date.format(end)}'),
          pw.SizedBox(height: 16),
          _keyValues([
            ['Faturamento bruto', AppFormatters.currency(revenue)],
            ['Despesas', AppFormatters.currency(expenses)],
            [
              'Lucro líquido estimado',
              AppFormatters.currency(revenue - expenses),
            ],
            [
              'Margem',
              revenue == 0
                  ? '0%'
                  : '${(((revenue - expenses) / revenue) * 100).toStringAsFixed(1)}%',
            ],
            ['OS abertas', stats.openOrders.toString()],
            ['OS concluídas', stats.completedOrders.toString()],
          ]),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: const ['Data', 'Tipo', 'Categoria', 'Descrição', 'Valor'],
            data: transactions
                .map(
                  (item) => [
                    _date.format(item.date),
                    item.type,
                    item.category,
                    item.description,
                    AppFormatters.currency(item.amount),
                  ],
                )
                .toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {4: pw.Alignment.centerRight},
          ),
        ],
      ),
    );

    final file = await _outputFile(
      'relatorio_financeiro_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf',
    );
    await file.writeAsBytes(await document.save());
    return file;
  }

  Future<void> shareFile(File file, {String? text}) async {
    await Share.shareXFiles([XFile(file.path)], text: text);
  }

  Future<void> printPdf(File file) async {
    await Printing.layoutPdf(onLayout: (_) => file.readAsBytes());
  }

  pw.Widget _header(
    CompanySettings settings,
    WorkOrder order,
    pw.MemoryImage? logo,
  ) {
    final companyName = settings.name.trim().isEmpty
        ? AppConstants.appName
        : settings.name.trim();
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        if (logo != null)
          pw.Container(
            width: 64,
            height: 64,
            margin: const pw.EdgeInsets.only(right: 12),
            child: pw.Image(logo, fit: pw.BoxFit.contain),
          ),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                companyName,
                style: pw.TextStyle(
                  fontSize: 20,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              if ((settings.document ?? '').isNotEmpty)
                pw.Text(settings.document!),
              if ((settings.phone ?? '').isNotEmpty)
                pw.Text('Telefone: ${settings.phone}'),
              if ((settings.whatsapp ?? '').isNotEmpty)
                pw.Text('WhatsApp: ${settings.whatsapp}'),
              if ((settings.email ?? '').isNotEmpty) pw.Text(settings.email!),
              if ((settings.address ?? '').isNotEmpty)
                pw.Text(settings.address!),
              if ((settings.zipCode ?? '').isNotEmpty)
                pw.Text('CEP: ${settings.zipCode}'),
              if ((settings.mapLink ?? '').isNotEmpty)
                pw.Text('Localização: ${settings.mapLink}'),
            ],
          ),
        ),
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.grey600),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                'Ordem de Serviço',
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              pw.Text(order.displayNumber),
              pw.Text('Status: ${order.status}'),
              pw.Text('Abertura: ${_date.format(order.openedAt)}'),
              if (order.completedAt != null)
                pw.Text('Conclusão: ${_date.format(order.completedAt!)}'),
            ],
          ),
        ),
      ],
    );
  }

  pw.Widget _footer({required bool isFreePlan}) {
    return pw.Container(
      alignment: pw.Alignment.center,
      padding: const pw.EdgeInsets.only(top: 8),
      child: pw.Text(
        isFreePlan ? AppConstants.generatedBy : AppConstants.appName,
        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
      ),
    );
  }

  pw.Widget _sectionTitle(String text) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
      margin: const pw.EdgeInsets.only(bottom: 6),
      color: PdfColors.grey200,
      child: pw.Text(text, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
    );
  }

  pw.Widget _keyValues(List<List<String>> rows) {
    return pw.Table(
      columnWidths: const {
        0: pw.FixedColumnWidth(120),
        1: pw.FlexColumnWidth(),
      },
      children: rows
          .map(
            (row) => pw.TableRow(
              children: [
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Text(
                    row.first,
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                  ),
                ),
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Text(row.last),
                ),
              ],
            ),
          )
          .toList(),
    );
  }

  pw.Widget _totals(WorkOrder order) {
    return pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Container(
        width: 260,
        child: _keyValues([
          ['Serviços', AppFormatters.currency(order.servicesValue)],
          ['Mão de obra', AppFormatters.currency(order.laborValue)],
          ['Materiais', AppFormatters.currency(order.materialsValue)],
          ['Desconto', AppFormatters.currency(order.discount)],
          ['Acréscimo', AppFormatters.currency(order.surcharge)],
          ['Total', AppFormatters.currency(order.total)],
        ]),
      ),
    );
  }

  pw.Widget _signatureBox({required String title, pw.MemoryImage? image}) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Container(
          height: 72,
          padding: const pw.EdgeInsets.all(6),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.grey600),
          ),
          child: image == null
              ? pw.SizedBox()
              : pw.Image(image, fit: pw.BoxFit.contain),
        ),
        pw.SizedBox(height: 4),
        pw.Text(title, textAlign: pw.TextAlign.center),
      ],
    );
  }

  Future<pw.MemoryImage?> _loadImage(String? path) async {
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    return pw.MemoryImage(await file.readAsBytes());
  }

  Future<File> _outputFile(String fileName) async {
    final directory = await getApplicationDocumentsDirectory();
    final pdfDirectory = Directory(p.join(directory.path, 'pdfs'));
    await pdfDirectory.create(recursive: true);
    return File(p.join(pdfDirectory.path, fileName.replaceAll('/', '-')));
  }
}
