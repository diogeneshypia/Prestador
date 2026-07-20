import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:signature/signature.dart';

import '../utils/app_responsive.dart';

class SignatureScreen extends StatefulWidget {
  const SignatureScreen({super.key, required this.filePrefix});

  final String filePrefix;

  @override
  State<SignatureScreen> createState() => _SignatureScreenState();
}

class _SignatureScreenState extends State<SignatureScreen> {
  late final SignatureController _controller = SignatureController(
    penStrokeWidth: 3,
    penColor: Colors.black,
    exportBackgroundColor: Colors.white,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final res = AppResponsive(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Assinatura presencial')),
      body: Padding(
        padding: EdgeInsets.all(res.spacingXl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Assine no quadro abaixo',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: res.spacingLg),
            Expanded(
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: Signature(
                  controller: _controller,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            SizedBox(height: res.spacingLg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _controller.clear,
                    icon: const Icon(Icons.cleaning_services_outlined),
                    label: const Text('Limpar'),
                  ),
                ),
                SizedBox(width: res.spacingLg),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.save),
                    label: const Text('Salvar'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_controller.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Assine antes de salvar.')));
      return;
    }
    final bytes = await _controller.toPngBytes(height: 360, width: 900);
    if (bytes == null) return;
    final directory = await getApplicationDocumentsDirectory();
    final signatures = Directory(p.join(directory.path, 'signatures'));
    await signatures.create(recursive: true);
    final file = File(
      p.join(
        signatures.path,
        '${widget.filePrefix}_${DateTime.now().millisecondsSinceEpoch}.png',
      ),
    );
    await file.writeAsBytes(bytes);
    if (!mounted) return;
    Navigator.pop(context, file.path);
  }
}
