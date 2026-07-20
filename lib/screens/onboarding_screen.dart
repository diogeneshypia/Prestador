import 'package:flutter/material.dart';

import '../utils/app_constants.dart';
import '../utils/app_responsive.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onFinish});

  final Future<void> Function() onFinish;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _index = 0;

  final _slides = const [
    _OnboardingSlide(
      icon: Icons.handshake_outlined,
      title: 'Bem-vindo ao ${AppConstants.appName}',
      text:
          'Controle seus clientes, serviços, ordens e financeiro em um só lugar.',
    ),
    _OnboardingSlide(
      icon: Icons.draw_outlined,
      title: 'Ordens de Serviço com assinatura',
      text:
          'Crie OS, colete assinatura na tela e compartilhe PDF pelo WhatsApp, Gmail ou outros apps.',
    ),
    _OnboardingSlide(
      icon: Icons.inventory_2_outlined,
      title: 'Estoque e custos automáticos',
      text: 'Controle materiais, baixe insumos usados e acompanhe lucro real.',
    ),
    _OnboardingSlide(
      icon: Icons.event_available_outlined,
      title: 'Agenda e financeiro',
      text: 'Organize visitas, orçamentos, receitas, despesas e relatórios.',
    ),
    _OnboardingSlide(
      icon: Icons.cloud_upload_outlined,
      title: 'Backup e restauração',
      text:
          'Proteja seus dados com backup na nuvem e restaure quando precisar.',
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _index == _slides.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: widget.onFinish,
                child: const Text('Pular'),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _slides.length,
                onPageChanged: (value) => setState(() => _index = value),
                itemBuilder: (context, index) =>
                    _SlideCard(slide: _slides[index]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      _slides.length,
                      (index) => AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: _index == index ? 28 : 8,
                        height: 8,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: _index == index
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: isLast ? widget.onFinish : _next,
                      icon: Icon(
                        isLast ? Icons.rocket_launch : Icons.arrow_forward,
                      ),
                      label: Text(isLast ? 'Começar agora' : 'Próximo'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _next() {
    _controller.nextPage(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOut,
    );
  }
}

class _SlideCard extends StatelessWidget {
  const _SlideCard({required this.slide});

  final _OnboardingSlide slide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final res = AppResponsive(context);
    final iconSize = res.scale(104);
    return Padding(
      padding: EdgeInsets.all(res.scale(24)),
      child: Card(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(res.scale(28)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: iconSize,
                height: iconSize,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(res.scale(24)),
                ),
                child: Icon(slide.icon, size: iconSize * 0.55, color: scheme.primary),
              ),
              SizedBox(height: res.scale(28)),
              Text(
                slide.title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: res.spacingLg),
              Text(
                slide.text,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.icon,
    required this.title,
    required this.text,
  });

  final IconData icon;
  final String title;
  final String text;
}
